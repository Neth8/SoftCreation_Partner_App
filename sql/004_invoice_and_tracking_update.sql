-- ====================================================================
-- ORDEXA, SPGS & PARTNER PORTAL: INVOICE DETAILS & TRACKING UPDATE
-- Workspace: softcreation_main
-- Run in Supabase SQL Editor (Project: qyxgamverzdmhtvezbft)
-- ====================================================================

-- 1. Add invoice columns to public.ordexa_orders
ALTER TABLE IF EXISTS public.ordexa_orders
  ADD COLUMN IF NOT EXISTS invoice_no TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS invoiced_company TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS invoiced_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS invoiced_by TEXT NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS idx_ordexa_orders_invoice_no
  ON public.ordexa_orders(invoice_no);

-- 2. Add invoice columns to public.ordexa_order_couriers
ALTER TABLE IF EXISTS public.ordexa_order_couriers
  ADD COLUMN IF NOT EXISTS invoice_no TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS invoiced_company TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS invoiced_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS invoiced_by TEXT NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS idx_ordexa_order_couriers_invoice_no
  ON public.ordexa_order_couriers(invoice_no);

-- 3. Stored function: ordexa_spgs_set_invoice_details
DROP FUNCTION IF EXISTS public.ordexa_spgs_set_invoice_details(text,text,text,text,text,text);
DROP FUNCTION IF EXISTS public.ordexa_spgs_set_invoice_details(text,text,text,text,text);
DROP FUNCTION IF EXISTS public.ordexa_spgs_set_invoice_details(text,text,text,text);

CREATE OR REPLACE FUNCTION public.ordexa_spgs_set_invoice_details(
  p_session_token text,
  p_sales_order_id text,
  p_sales_order_no text DEFAULT '',
  p_invoice_no text DEFAULT '',
  p_invoiced_company text DEFAULT 'Softcreation (Pvt) Ltd',
  p_user_name text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_user_id uuid;
  v_user_display text := coalesce(p_user_name, 'Staff');
  v_clean_invoice text := trim(coalesce(p_invoice_no, ''));
  v_clean_company text := trim(coalesce(p_invoiced_company, 'Softcreation (Pvt) Ltd'));
  v_spgs_id uuid;
  v_spgs_payload jsonb;
  v_now_str text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
BEGIN
  -- 1. Validation: Invoice number is mandatory
  IF v_clean_invoice = '' THEN
    RAISE EXCEPTION 'Invoice number is required. Users cannot save without an invoice number.';
  END IF;

  -- 2. Validate session token if provided
  IF p_session_token IS NOT NULL AND trim(p_session_token) <> '' THEN
    SELECT user_id INTO v_user_id
    FROM public.ordexa_user_sessions
    WHERE session_token = p_session_token
      AND is_active = true
      AND (expires_at IS NULL OR expires_at > now())
    LIMIT 1;

    IF v_user_id IS NOT NULL THEN
      SELECT coalesce(display_name, username, v_user_display) INTO v_user_display
      FROM public.ordexa_users
      WHERE id = v_user_id;
    END IF;
  END IF;

  -- 3. Normalize company
  IF v_clean_company NOT IN ('Softcreation (Pvt) Ltd', 'Translanka Nexus (Pvt) Ltd') THEN
    IF v_clean_company ILIKE '%translanka%' THEN
      v_clean_company := 'Translanka Nexus (Pvt) Ltd';
    ELSE
      v_clean_company := 'Softcreation (Pvt) Ltd';
    END IF;
  END IF;

  -- 4. Upsert into ordexa_order_couriers
  INSERT INTO public.ordexa_order_couriers (
    sales_order_id,
    sales_order_no,
    invoice_no,
    invoiced_company,
    invoiced_at,
    invoiced_by,
    updated_at
  )
  VALUES (
    p_sales_order_id,
    coalesce(p_sales_order_no, ''),
    v_clean_invoice,
    v_clean_company,
    now(),
    v_user_display,
    now()
  )
  ON CONFLICT (sales_order_id)
  DO UPDATE SET
    sales_order_no = coalesce(EXCLUDED.sales_order_no, public.ordexa_order_couriers.sales_order_no),
    invoice_no = EXCLUDED.invoice_no,
    invoiced_company = EXCLUDED.invoiced_company,
    invoiced_at = EXCLUDED.invoiced_at,
    invoiced_by = EXCLUDED.invoiced_by,
    updated_at = now();

  -- 5. Update ordexa_orders directly if row exists
  BEGIN
    UPDATE public.ordexa_orders
    SET
      invoice_no = v_clean_invoice,
      invoiced_company = v_clean_company,
      invoiced_at = now(),
      invoiced_by = v_user_display,
      updated_at = now()
    WHERE id::text = p_sales_order_id OR order_no = p_sales_order_no;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- 6. Update spgs_sales_orders payload for SPGS Desktop & Partner App sync
  BEGIN
    SELECT id, payload INTO v_spgs_id, v_spgs_payload
    FROM public.spgs_sales_orders
    WHERE id::text = p_sales_order_id OR so_no = p_sales_order_no
    LIMIT 1;

    IF v_spgs_id IS NOT NULL THEN
      v_spgs_payload := coalesce(v_spgs_payload, '{}'::jsonb);
      v_spgs_payload := jsonb_set(v_spgs_payload, '{invoiceNo}', to_jsonb(v_clean_invoice));
      v_spgs_payload := jsonb_set(v_spgs_payload, '{invoice_no}', to_jsonb(v_clean_invoice));
      v_spgs_payload := jsonb_set(v_spgs_payload, '{invoicedCompany}', to_jsonb(v_clean_company));
      v_spgs_payload := jsonb_set(v_spgs_payload, '{invoiced_company}', to_jsonb(v_clean_company));
      v_spgs_payload := jsonb_set(v_spgs_payload, '{invoicedAt}', to_jsonb(v_now_str));
      v_spgs_payload := jsonb_set(v_spgs_payload, '{invoicedBy}', to_jsonb(v_user_display));
      v_spgs_payload := jsonb_set(v_spgs_payload, '{updatedAt}', to_jsonb(v_now_str));

      UPDATE public.spgs_sales_orders
      SET payload = v_spgs_payload, updated_at = now()
      WHERE id = v_spgs_id;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  RETURN jsonb_build_object(
    'ok', true,
    'success', true,
    'invoice_no', v_clean_invoice,
    'invoiced_company', v_clean_company,
    'invoiced_at', v_now_str,
    'invoiced_by', v_user_display
  );
END;
$$;

-- 4. Stored function: ordexa_spgs_get_invoice_details
DROP FUNCTION IF EXISTS public.ordexa_spgs_get_invoice_details(text,text);

CREATE OR REPLACE FUNCTION public.ordexa_spgs_get_invoice_details(
  p_sales_order_id text,
  p_sales_order_no text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_inv text := '';
  v_comp text := '';
  v_at timestamptz;
  v_by text := '';
BEGIN
  -- Try ordexa_order_couriers first
  SELECT invoice_no, invoiced_company, invoiced_at, invoiced_by
  INTO v_inv, v_comp, v_at, v_by
  FROM public.ordexa_order_couriers
  WHERE sales_order_id = p_sales_order_id OR (sales_order_no = p_sales_order_no AND p_sales_order_no <> '')
  LIMIT 1;

  -- Try ordexa_orders if empty
  IF coalesce(v_inv, '') = '' THEN
    BEGIN
      SELECT invoice_no, invoiced_company, invoiced_at, invoiced_by
      INTO v_inv, v_comp, v_at, v_by
      FROM public.ordexa_orders
      WHERE id::text = p_sales_order_id OR order_no = p_sales_order_no
      LIMIT 1;
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  -- Try spgs_sales_orders payload if still empty
  IF coalesce(v_inv, '') = '' THEN
    BEGIN
      SELECT
        coalesce(payload->>'invoiceNo', payload->>'invoice_no', ''),
        coalesce(payload->>'invoicedCompany', payload->>'invoiced_company', ''),
        (payload->>'invoicedAt')::timestamptz,
        coalesce(payload->>'invoicedBy', '')
      INTO v_inv, v_comp, v_at, v_by
      FROM public.spgs_sales_orders
      WHERE id::text = p_sales_order_id OR so_no = p_sales_order_no
      LIMIT 1;
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  RETURN jsonb_build_object(
    'invoice_no', coalesce(v_inv, ''),
    'invoiced_company', coalesce(v_comp, ''),
    'invoiced_at', v_at,
    'invoiced_by', coalesce(v_by, '')
  );
END;
$$;

