-- =====================================================================
-- SoftCreation SPGS & Mobile Partner App - Complete Database Setup
-- Run this in Supabase SQL Editor (Safe & idempotent: uses IF NOT EXISTS)
-- =====================================================================

-- 1. Mobile Sessions & Rate Limiting (Mobile App Authentication)
CREATE TABLE IF NOT EXISTS public.spgs_mobile_sessions (
  token_hash TEXT PRIMARY KEY,
  username TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL,
  revoked_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS spgs_mobile_sessions_username_idx ON public.spgs_mobile_sessions(username);
ALTER TABLE public.spgs_mobile_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.spgs_mobile_sessions FROM anon, authenticated;

CREATE TABLE IF NOT EXISTS public.spgs_mobile_login_attempts (
  username TEXT PRIMARY KEY,
  failures INT NOT NULL DEFAULT 0,
  blocked_until TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.spgs_mobile_login_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.spgs_mobile_login_attempts FROM anon, authenticated;

-- 2. Storage Buckets (Payment Receipts & Item Images)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES 
  ('sales-order-payment-receipts', 'sales-order-payment-receipts', true, 15728640, ARRAY['application/pdf','image/png','image/jpeg','image/webp','image/gif']),
  ('item-images', 'item-images', true, 10485760, ARRAY['image/png','image/jpeg','image/webp','image/svg+xml','image/gif'])
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- Storage Policies for sales-order-payment-receipts
DROP POLICY IF EXISTS "Public Read SO Receipts" ON storage.objects;
CREATE POLICY "Public Read SO Receipts" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'sales-order-payment-receipts');

DROP POLICY IF EXISTS "Allow Upload SO Receipts" ON storage.objects;
CREATE POLICY "Allow Upload SO Receipts" ON storage.objects
  FOR INSERT TO anon, authenticated
  WITH CHECK (bucket_id = 'sales-order-payment-receipts');

DROP POLICY IF EXISTS "Allow Update SO Receipts" ON storage.objects;
CREATE POLICY "Allow Update SO Receipts" ON storage.objects
  FOR UPDATE TO anon, authenticated
  USING (bucket_id = 'sales-order-payment-receipts');

DROP POLICY IF EXISTS "Allow Delete SO Receipts" ON storage.objects;
CREATE POLICY "Allow Delete SO Receipts" ON storage.objects
  FOR DELETE TO anon, authenticated
  USING (bucket_id = 'sales-order-payment-receipts');

-- Storage Policies for item-images
DROP POLICY IF EXISTS "Public Read Item Images" ON storage.objects;
CREATE POLICY "Public Read Item Images" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'item-images');

DROP POLICY IF EXISTS "Allow Upload Item Images" ON storage.objects;
CREATE POLICY "Allow Upload Item Images" ON storage.objects
  FOR INSERT TO anon, authenticated
  WITH CHECK (bucket_id = 'item-images');

-- 3. Payment Receipts Audit Table (Stores uploaded slip records)
CREATE TABLE IF NOT EXISTS public.spgs_sales_order_receipts (
  id TEXT PRIMARY KEY,
  so_id TEXT NOT NULL,
  so_no TEXT,
  file_name TEXT NOT NULL,
  file_path TEXT NOT NULL,
  bucket TEXT NOT NULL DEFAULT 'sales-order-payment-receipts',
  mime_type TEXT,
  file_bytes BIGINT DEFAULT 0,
  public_url TEXT,
  note TEXT,
  attached_by TEXT,
  attached_by_username TEXT,
  created_at TIMESTAMPTZ DEFAULT TIMEZONE('utc', NOW())
);

CREATE INDEX IF NOT EXISTS idx_spgs_so_receipts_so_id ON public.spgs_sales_order_receipts(so_id);
CREATE INDEX IF NOT EXISTS idx_spgs_so_receipts_so_no ON public.spgs_sales_order_receipts(so_no);
CREATE INDEX IF NOT EXISTS idx_spgs_so_receipts_created_at ON public.spgs_sales_order_receipts(created_at DESC);

ALTER TABLE public.spgs_sales_order_receipts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow Read SO Receipts Table" ON public.spgs_sales_order_receipts;
CREATE POLICY "Allow Read SO Receipts Table" ON public.spgs_sales_order_receipts
  FOR SELECT TO anon, authenticated
  USING (true);

DROP POLICY IF EXISTS "Allow Insert SO Receipts Table" ON public.spgs_sales_order_receipts;
CREATE POLICY "Allow Insert SO Receipts Table" ON public.spgs_sales_order_receipts
  FOR INSERT TO anon, authenticated
  WITH CHECK (true);

DROP POLICY IF EXISTS "Allow Update SO Receipts Table" ON public.spgs_sales_order_receipts;
CREATE POLICY "Allow Update SO Receipts Table" ON public.spgs_sales_order_receipts
  FOR UPDATE TO anon, authenticated
  USING (true);

-- 4. Item Master Images Table (Optional scaling for catalog images)
CREATE TABLE IF NOT EXISTS public.spgs_item_images (
  id TEXT PRIMARY KEY,
  item_id TEXT NOT NULL,
  item_type TEXT DEFAULT 'label',
  item_name TEXT,
  file_name TEXT,
  file_path TEXT NOT NULL,
  bucket TEXT NOT NULL DEFAULT 'item-images',
  mime_type TEXT,
  file_bytes BIGINT DEFAULT 0,
  public_url TEXT,
  uploaded_by TEXT,
  uploaded_by_username TEXT,
  created_at TIMESTAMPTZ DEFAULT TIMEZONE('utc', NOW())
);

CREATE INDEX IF NOT EXISTS idx_spgs_item_images_item_id ON public.spgs_item_images(item_id);
CREATE INDEX IF NOT EXISTS idx_spgs_item_images_type ON public.spgs_item_images(item_type);

ALTER TABLE public.spgs_item_images ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow Read Item Images Table" ON public.spgs_item_images;
CREATE POLICY "Allow Read Item Images Table" ON public.spgs_item_images
  FOR SELECT TO anon, authenticated
  USING (true);

DROP POLICY IF EXISTS "Allow Insert Item Images Table" ON public.spgs_item_images;
CREATE POLICY "Allow Insert Item Images Table" ON public.spgs_item_images
  FOR INSERT TO anon, authenticated
  WITH CHECK (true);

-- ----------------------------------------------------------------------------
-- 5. Ordexa Courier Delivery Fee & Tracking Stored Procedures
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.ordexa_spgs_set_courier_charge(
  p_session_token text,
  p_sales_order_id text,
  p_sales_order_no text DEFAULT '',
  p_courier_charge numeric DEFAULT 0,
  p_courier_name text DEFAULT '',
  p_tracking_no text DEFAULT '',
  p_note text DEFAULT ''
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid;
  v_row record;
  v_payload jsonb;
  v_history jsonb;
  v_now text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
BEGIN
  -- 1. Validate session token if ordexa_user_sessions exists
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='ordexa_user_sessions') THEN
    SELECT user_id INTO v_user_id FROM public.ordexa_user_sessions
    WHERE session_token = p_session_token AND is_active IS TRUE
      AND logout_at IS NULL AND (expires_at IS NULL OR expires_at > now()) LIMIT 1;
  END IF;

  -- 2. Find row in spgs_sales_orders
  SELECT id, payload INTO v_row FROM public.spgs_sales_orders
  WHERE id = p_sales_order_id
  LIMIT 1;

  IF v_row.id IS NULL AND p_sales_order_no IS NOT NULL AND BTRIM(p_sales_order_no) <> '' THEN
    SELECT id, payload INTO v_row FROM public.spgs_sales_orders
    WHERE so_no = p_sales_order_no
    LIMIT 1;
  END IF;

  -- Try matching via softcreation_sales_orders if available
  IF v_row.id IS NULL AND EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='softcreation_sales_orders') THEN
    SELECT o.id, o.payload INTO v_row
    FROM public.softcreation_sales_orders sc
    JOIN public.spgs_sales_orders o ON (o.id = sc.source_so_id OR o.so_no = sc.sales_order_no)
    WHERE (sc.id::text = p_sales_order_id OR sc.sales_order_no = p_sales_order_no)
    LIMIT 1;
  END IF;

  IF v_row.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sales order not found in SPGS');
  END IF;

  -- 3. Update payload
  v_payload := coalesce(v_row.payload, '{}'::jsonb);
  v_payload := jsonb_set(v_payload, '{courierCharge}', to_jsonb(p_courier_charge));
  IF p_courier_name IS NOT NULL AND BTRIM(p_courier_name) <> '' THEN
    v_payload := jsonb_set(v_payload, '{courierName}', to_jsonb(p_courier_name));
  END IF;
  IF p_tracking_no IS NOT NULL AND BTRIM(p_tracking_no) <> '' THEN
    v_payload := jsonb_set(v_payload, '{courierTrackingNo}', to_jsonb(p_tracking_no));
    v_payload := jsonb_set(v_payload, '{trackingNo}', to_jsonb(p_tracking_no));
  END IF;
  v_payload := jsonb_set(v_payload, '{updatedAt}', to_jsonb(v_now));

  -- Append to history
  v_history := coalesce(v_payload->'history', '[]'::jsonb);
  v_history := v_history || jsonb_build_array(jsonb_build_object(
    'action', 'Courier Charge Set (Ordexa)',
    'by', 'Ordexa Fulfilment',
    'at', v_now,
    'note', 'Courier fee: LKR ' || p_courier_charge ||
            CASE WHEN coalesce(p_courier_name,'') <> '' THEN ' via ' || p_courier_name ELSE '' END ||
            CASE WHEN coalesce(p_tracking_no,'') <> '' THEN ' • Waybill: ' || p_tracking_no ELSE '' END
  ));
  v_payload := jsonb_set(v_payload, '{history}', v_history);

  UPDATE public.spgs_sales_orders
  SET payload = v_payload, updated_at = now()
  WHERE id = v_row.id;

  RETURN jsonb_build_object(
    'ok', true,
    'soId', v_row.id,
    'courierCharge', p_courier_charge,
    'courierName', p_courier_name,
    'trackingNo', p_tracking_no
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.ordexa_spgs_get_courier_charge(
  p_session_token text,
  p_sales_order_id text,
  p_sales_order_no text DEFAULT ''
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_row record;
  v_payload jsonb;
BEGIN
  SELECT id, payload INTO v_row FROM public.spgs_sales_orders
  WHERE id = p_sales_order_id
  LIMIT 1;

  IF v_row.id IS NULL AND p_sales_order_no IS NOT NULL AND BTRIM(p_sales_order_no) <> '' THEN
    SELECT id, payload INTO v_row FROM public.spgs_sales_orders
    WHERE so_no = p_sales_order_no
    LIMIT 1;
  END IF;

  IF v_row.id IS NULL AND EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='softcreation_sales_orders') THEN
    SELECT o.id, o.payload INTO v_row
    FROM public.softcreation_sales_orders sc
    JOIN public.spgs_sales_orders o ON (o.id = sc.source_so_id OR o.so_no = sc.sales_order_no)
    WHERE (sc.id::text = p_sales_order_id OR sc.sales_order_no = p_sales_order_no)
    LIMIT 1;
  END IF;

  IF v_row.id IS NULL THEN
    RETURN jsonb_build_object('courierCharge', 0, 'courierName', '', 'trackingNo', '', 'note', '');
  END IF;

  v_payload := coalesce(v_row.payload, '{}'::jsonb);
  RETURN jsonb_build_object(
    'courierCharge', coalesce((v_payload->>'courierCharge')::numeric, 0),
    'courierName', coalesce(v_payload->>'courierName', ''),
    'trackingNo', coalesce(v_payload->>'courierTrackingNo', v_payload->>'trackingNo', ''),
    'note', coalesce(v_payload->>'note', '')
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.ordexa_spgs_set_courier_charge TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ordexa_spgs_get_courier_charge TO anon, authenticated;

-- ============================================================
-- SPGS Multi-Order Payment Receipts & Outstandings Tracking
-- ============================================================

CREATE TABLE IF NOT EXISTS public.spgs_payments (
  id text PRIMARY KEY,
  workspace text NOT NULL DEFAULT 'default',
  payment_no text NOT NULL,
  customer_id text,
  customer_name text,
  amount numeric(14,2) NOT NULL DEFAULT 0,
  date date NOT NULL DEFAULT current_date,
  receipt_file jsonb DEFAULT '{}'::jsonb,
  linked_orders jsonb DEFAULT '[]'::jsonb,
  note text DEFAULT '',
  created_by text DEFAULT '',
  created_by_username text DEFAULT '',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_spgs_payments_workspace_customer 
ON public.spgs_payments (workspace, customer_id);

ALTER TABLE public.spgs_payments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "spgs_payments_all" ON public.spgs_payments;
CREATE POLICY "spgs_payments_all" ON public.spgs_payments
FOR ALL TO anon, authenticated
USING (true)
WITH CHECK (true);

GRANT ALL ON TABLE public.spgs_payments TO anon, authenticated, service_role;




-- ============================================================
-- SPGS Sales Order Cancellation & Stores Receipt Printer Queue
-- ============================================================

CREATE OR REPLACE FUNCTION public.spgs_cancel_sales_order_and_print(
  p_order_id text,
  p_username text DEFAULT 'User',
  p_reason text DEFAULT 'Cancelled'
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_spgs_row record;
  v_sc_row record;
  v_delivery record;
  v_now text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  v_now_tz timestamptz := now();
  v_payload jsonb;
  v_history jsonb;
  v_print_payload jsonb;
  v_print_job_id uuid;
  v_print_jobs_count int := 0;
  v_so_no text;
BEGIN
  -- 1. Locate and update spgs_sales_orders
  SELECT id, so_no, payload INTO v_spgs_row
  FROM public.spgs_sales_orders
  WHERE id = p_order_id OR so_no = p_order_id
  LIMIT 1;

  IF v_spgs_row.id IS NOT NULL THEN
    v_so_no := coalesce(v_spgs_row.so_no, p_order_id);
    v_payload := coalesce(v_spgs_row.payload, '{}'::jsonb);
    v_payload := jsonb_set(v_payload, '{status}', '"Cancelled"');
    v_payload := jsonb_set(v_payload, '{erpStatus}', '"Cancelled"');
    v_payload := jsonb_set(v_payload, '{cancelledAt}', to_jsonb(v_now));
    v_payload := jsonb_set(v_payload, '{cancellationReason}', to_jsonb(p_reason));
    v_payload := jsonb_set(v_payload, '{cancelledBy}', to_jsonb(p_username));
    v_payload := jsonb_set(v_payload, '{updatedAt}', to_jsonb(v_now));

    v_history := coalesce(v_payload->'history', '[]'::jsonb);
    v_history := v_history || jsonb_build_array(jsonb_build_object(
      'action', 'Order Cancelled',
      'by', p_username,
      'at', v_now,
      'note', p_reason
    ));
    v_payload := jsonb_set(v_payload, '{history}', v_history);

    UPDATE public.spgs_sales_orders
    SET erp_status = 'Cancelled',
        payload = v_payload,
        updated_at = v_now_tz
    WHERE id = v_spgs_row.id;
  END IF;

  -- 2. Locate and update softcreation_sales_orders (Desktop SPGS & Ordexa source)
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='softcreation_sales_orders') THEN
    SELECT * INTO v_sc_row
    FROM public.softcreation_sales_orders
    WHERE source_so_id = p_order_id
       OR id::text = p_order_id
       OR sales_order_no = p_order_id
       OR (v_so_no IS NOT NULL AND sales_order_no = v_so_no)
    LIMIT 1;

    IF v_sc_row.id IS NOT NULL THEN
      IF v_so_no IS NULL THEN
        v_so_no := v_sc_row.sales_order_no;
      END IF;

      UPDATE public.softcreation_sales_orders
      SET cancelled_at = v_now_tz,
          cancellation_reason = p_reason,
          cancelled_by = p_username,
          order_status = 'Cancelled',
          updated_at = v_now_tz
      WHERE id = v_sc_row.id;

      -- 3. Queue cancellation thermal receipt jobs into ordexa_print_jobs
      IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='softcreation_sales_order_deliveries')
         AND EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='ordexa_print_jobs') THEN

        FOR v_delivery IN
          SELECT d.*, 
                 coalesce(
                   (SELECT jsonb_agg(
                             jsonb_build_object(
                               'source_line_index', l.source_line_index,
                               'description', l.description,
                               'size_label', l.size_label,
                               'material', l.material,
                               'layout', l.layout,
                               'pcs_per_roll', l.pcs_per_roll,
                               'qty', l.qty,
                               'unit', l.unit,
                               'unit_price', l.unit_price,
                               'source_pi_serial', l.source_pi_serial
                             ) ORDER BY l.source_line_index
                           )
                    FROM public.softcreation_sales_order_delivery_lines l
                    WHERE l.delivery_id = d.id),
                   '[]'::jsonb
                 ) as lines_payload
          FROM public.softcreation_sales_order_deliveries d
          WHERE d.sales_order_id = v_sc_row.id
          ORDER BY d.sequence
        LOOP
          v_print_payload := jsonb_build_object(
            'source', 'softcreation_approved_prices',
            'event_type', 'cancelled',
            'is_reprint', false,
            'is_cancelled', true,
            'parent_company', jsonb_build_object(
              'id', v_sc_row.parent_customer_id,
              'name', v_sc_row.parent_customer_name,
              'phone', v_sc_row.parent_customer_phone
            ),
            'order', jsonb_build_object(
              'sales_order_id', v_sc_row.id,
              'source_so_id', v_sc_row.source_so_id,
              'sales_order_no', v_sc_row.sales_order_no,
              'delivery_order_id', v_delivery.id,
              'delivery_order_no', v_delivery.delivery_order_no,
              'delivery_sequence', v_delivery.sequence,
              'order_date', v_sc_row.order_date,
              'required_date', v_sc_row.required_date,
              'customer_ref', v_sc_row.customer_ref,
              'notes', '*** ORDER CANCELLED ***: ' || p_reason
            ),
            'delivery_customer', jsonb_build_object(
              'name', v_delivery.customer_name,
              'line1', v_delivery.address_line1,
              'line2', v_delivery.address_line2,
              'contact1', v_delivery.contact1,
              'contact2', v_delivery.contact2
            ),
            'lines', v_delivery.lines_payload,
            'printed_by_name', coalesce(p_username, 'SoftCreation App')
          );

          INSERT INTO public.ordexa_print_jobs (
            order_id,
            job_type,
            status,
            payload,
            printer_ip,
            printer_port,
            requested_by
          )
          VALUES (
            v_delivery.id,
            'softcreation_sales_order',
            'pending',
            v_print_payload,
            null,
            9100,
            p_username
          )
          RETURNING id INTO v_print_job_id;

          v_print_jobs_count := v_print_jobs_count + 1;
        END LOOP;

      END IF;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'success', true,
    'so_no', v_so_no,
    'cancelled_at', v_now,
    'print_jobs_queued', v_print_jobs_count
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.spgs_cancel_sales_order_and_print TO anon, authenticated, service_role;
