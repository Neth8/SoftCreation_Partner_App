-- ====================================================================
-- PARTNER APP: "SAMPLE REQUESTING" TAB
-- Run in Supabase SQL Editor, then redeploy the spgs-mobile edge function:
--   supabase functions deploy spgs-mobile --no-verify-jwt
-- ====================================================================

CREATE TABLE IF NOT EXISTS public.spgs_sample_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace text NOT NULL DEFAULT 'softcreation_main',
  request_no text NOT NULL,
  requester text NOT NULL,
  requester_display text NOT NULL DEFAULT '',
  customer_name text NOT NULL DEFAULT '',
  label_size text NOT NULL DEFAULT '',
  pcs_per_roll integer,
  rolls integer NOT NULL DEFAULT 1,
  material text NOT NULL DEFAULT '',
  layout text NOT NULL DEFAULT '',
  notes text NOT NULL DEFAULT '',
  voice_bucket text NOT NULL DEFAULT '',
  voice_path text NOT NULL DEFAULT '',
  voice_duration_sec integer NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'Pending',
  admin_note text NOT NULL DEFAULT '',
  history jsonb NOT NULL DEFAULT '[]'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_spgs_sample_requests_no
  ON public.spgs_sample_requests(workspace, request_no);
CREATE INDEX IF NOT EXISTS idx_spgs_sample_requests_updated
  ON public.spgs_sample_requests(workspace, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_spgs_sample_requests_requester
  ON public.spgs_sample_requests(workspace, requester, updated_at DESC);

-- Only the edge function (service role) touches this table.
ALTER TABLE public.spgs_sample_requests ENABLE ROW LEVEL SECURITY;

-- Private bucket for voice notes
INSERT INTO storage.buckets (id, name, public)
VALUES ('sample-request-voice-notes', 'sample-request-voice-notes', false)
ON CONFLICT (id) DO NOTHING;

NOTIFY pgrst, 'reload schema';
