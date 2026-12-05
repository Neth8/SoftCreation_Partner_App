-- ====================================================================
-- ORDEXA & SPGS: CANCELLED ORDERS SYNC & METADATA ENRICHMENT
-- Workspace: softcreation_main
-- Run in Supabase SQL Editor (Project: qyxgamverzdmhtvezbft)
-- ====================================================================

-- 1. Ensure columns exist on softcreation_sales_orders
ALTER TABLE IF EXISTS public.softcreation_sales_orders
  ADD COLUMN IF NOT EXISTS order_status TEXT DEFAULT 'New',
  ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS cancellation_reason TEXT,
  ADD COLUMN IF NOT EXISTS cancelled_by TEXT;

CREATE INDEX IF NOT EXISTS idx_softcreation_sales_orders_status
  ON public.softcreation_sales_orders(order_status);

CREATE INDEX IF NOT EXISTS idx_softcreation_sales_orders_cancelled_at
  ON public.softcreation_sales_orders(cancelled_at);

-- 2. Enhanced ordexa_spgs_read_orders returning full cancellation & courier details
CREATE OR REPLACE FUNCTION public.ordexa_spgs_read_orders(
  p_session_token text,
  p_offset integer DEFAULT 0,
  p_limit integer DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_result jsonb;
BEGIN
  -- Authenticate active staff session
  IF NOT EXISTS (
    SELECT 1 FROM public.ordexa_user_sessions s
    JOIN public.ordexa_users u ON u.id = s.user_id
    WHERE s.session_token = p_session_token
      AND s.is_active IS TRUE
      AND s.logout_at IS NULL
      AND (s.expires_at IS NULL OR s.expires_at > now())
      AND u.is_active IS TRUE AND u.can_login IS TRUE
  ) THEN
    RAISE EXCEPTION 'Invalid or expired Ordexa staff session' USING ERRCODE='28000';
  END IF;

  IF p_offset < 0 OR p_limit NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Invalid paging arguments' USING ERRCODE='22023';
  END IF;

  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.order_date DESC NULLS LAST, x.id DESC), '[]'::jsonb)
  INTO v_result FROM (
    SELECT
      so.id,
      so.source_so_id,
      so.sales_order_no,
      so.parent_customer_name,
      so.parent_customer_phone,
      so.order_date,
      so.required_date,
      so.order_total,
      so.notes,
      coalesce(so.order_status, sp.erp_status, sp.payload->>'status', 'New') AS order_status,
      coalesce(so.cancelled_at, (sp.payload->>'cancelledAt')::timestamptz) AS cancelled_at,
      coalesce(so.cancellation_reason, sp.payload->>'cancellationReason') AS cancellation_reason,
      coalesce(so.cancelled_by, sp.payload->>'cancelledBy') AS cancelled_by,
      CASE
        WHEN coalesce(so.order_status, '') ILIKE '%cancel%'
          OR coalesce(sp.erp_status, '') ILIKE '%cancel%'
          OR coalesce(sp.payload->>'status', '') ILIKE '%cancel%'
          OR so.cancelled_at IS NOT NULL
          OR sp.payload->>'cancelledAt' IS NOT NULL
        THEN true
        ELSE false
      END AS is_cancelled,
      coalesce(c.invoice_no, sp.payload->>'invoiceNo', '') AS invoice_no,
      coalesce(c.invoiced_company, sp.payload->>'invoicedCompany', '') AS invoiced_company,
      c.invoiced_at,
      c.invoiced_by,
      coalesce(c.courier_charge, (sp.payload->>'courierCharge')::numeric, 0) AS courier_charge,
      coalesce(c.courier_name, sp.payload->>'courierName', '') AS courier_name,
      coalesce(c.tracking_no, sp.payload->>'courierTrackingNo', sp.payload->>'trackingNo', '') AS courier_tracking_no,
      sp.payload AS payload
    FROM public.softcreation_sales_orders so
    LEFT JOIN public.spgs_sales_orders sp
      ON (sp.id::text = so.source_so_id OR sp.so_no = so.sales_order_no)
    LEFT JOIN public.ordexa_order_couriers c
      ON (c.sales_order_id = so.id::text OR c.sales_order_no = so.sales_order_no)
    ORDER BY so.order_date DESC NULLS LAST, so.id DESC
    LIMIT p_limit OFFSET p_offset
  ) x;

  RETURN v_result;
END $$;

REVOKE ALL ON FUNCTION public.ordexa_spgs_read_orders(text, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ordexa_spgs_read_orders(text, integer, integer) TO anon, authenticated;

-- 3. Enhanced ordexa_spgs_order_progress with instant cancellation detection
CREATE OR REPLACE FUNCTION public.ordexa_spgs_order_progress(
  p_session_token text,
  p_sales_order_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_ordered numeric;
  v_sent numeric;
  v_is_cancelled boolean := false;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.ordexa_user_sessions s
    JOIN public.ordexa_users u ON u.id = s.user_id
    WHERE s.session_token = p_session_token
      AND s.is_active IS TRUE
      AND s.logout_at IS NULL
      AND (s.expires_at IS NULL OR s.expires_at > now())
      AND u.is_active IS TRUE AND u.can_login IS TRUE
  ) THEN
    RAISE EXCEPTION 'Invalid or expired staff session' USING ERRCODE='28000';
  END IF;

  -- Detect cancellation from softcreation_sales_orders or linked spgs_sales_orders
  SELECT (
    coalesce(so.order_status, '') ILIKE '%cancel%'
    OR so.cancelled_at IS NOT NULL
    OR coalesce(sp.erp_status, '') ILIKE '%cancel%'
    OR coalesce(sp.payload->>'status', '') ILIKE '%cancel%'
    OR sp.payload->>'cancelledAt' IS NOT NULL
  ) INTO v_is_cancelled
  FROM public.softcreation_sales_orders so
  LEFT JOIN public.spgs_sales_orders sp
    ON (sp.id::text = so.source_so_id OR sp.so_no = so.sales_order_no)
  WHERE so.id = p_sales_order_id;

  IF v_is_cancelled IS TRUE THEN
    RETURN jsonb_build_object(
      'ordered', 0,
      'sent', 0,
      'remaining', 0,
      'status', 'Cancelled',
      'is_cancelled', true
    );
  END IF;

  SELECT coalesce(sum(l.qty), 0), coalesce(sum(coalesce(t.sent, 0)), 0)
  INTO v_ordered, v_sent
  FROM public.softcreation_sales_order_deliveries d
  JOIN public.softcreation_sales_order_delivery_lines l ON l.delivery_id = d.id
  LEFT JOIN (
    SELECT delivery_line_id, sum(qty) AS sent
    FROM public.spgs_dispatch_lines
    GROUP BY delivery_line_id
  ) t ON t.delivery_line_id = l.id
  WHERE d.sales_order_id = p_sales_order_id;

  RETURN jsonb_build_object(
    'ordered', v_ordered,
    'sent', v_sent,
    'remaining', greatest(v_ordered - v_sent, 0),
    'status', CASE
      WHEN v_ordered = 0 THEN 'Empty'
      WHEN v_sent = 0 THEN 'New'
      WHEN v_sent >= v_ordered THEN 'Fully Sent'
      ELSE 'Partially Sent'
    END,
    'is_cancelled', false
  );
END $$;

REVOKE ALL ON FUNCTION public.ordexa_spgs_order_progress(text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ordexa_spgs_order_progress(text, uuid) TO anon, authenticated;

COMMIT;

