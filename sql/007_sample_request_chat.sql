-- ====================================================================
-- PARTNER APP: SAMPLE REQUESTING CHAT & VOICE MESSAGES
-- Run in Supabase SQL Editor after 006_sample_requests.sql, then redeploy:
--   supabase functions deploy spgs-mobile --no-verify-jwt
-- ====================================================================

CREATE TABLE IF NOT EXISTS public.spgs_sample_request_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id uuid NOT NULL REFERENCES public.spgs_sample_requests(id) ON DELETE CASCADE,
  workspace text NOT NULL DEFAULT 'softcreation_main',
  sender text NOT NULL,
  sender_display text NOT NULL DEFAULT '',
  sender_role text NOT NULL DEFAULT 'user',
  message_type text NOT NULL DEFAULT 'text',
  body text NOT NULL DEFAULT '',
  voice_bucket text NOT NULL DEFAULT '',
  voice_path text NOT NULL DEFAULT '',
  voice_duration_sec integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_spgs_sample_messages_req
  ON public.spgs_sample_request_messages(request_id, created_at ASC);

ALTER TABLE public.spgs_sample_request_messages ENABLE ROW LEVEL SECURITY;

NOTIFY pgrst, 'reload schema';
