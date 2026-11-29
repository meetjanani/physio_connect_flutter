-- Push tokens, one row per device (Android app install, or one browser).
--
-- A user can be signed in on the Android app and on the website (Android
-- Chrome/Edge, iPhone Home Screen app) at the same time; users.firebaseToken
-- holds only one token, so the other devices never got notifications.
-- The app keeps writing users.firebaseToken too, for older app versions.
--
-- Safe to run more than once.

CREATE TABLE IF NOT EXISTS public.user_push_tokens (
  token       text PRIMARY KEY,
  "userId"    bigint NOT NULL REFERENCES public.users (id) ON DELETE CASCADE,
  platform    text NOT NULL DEFAULT 'android',   -- android | ios | web
  "updatedAt" timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS user_push_tokens_user_idx
  ON public.user_push_tokens ("userId", "updatedAt" DESC);

-- Same access model as public.users (the app uses the anon key, no RLS).
GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_push_tokens TO anon, authenticated;

-- Seed from the existing single-token column so current devices keep working.
INSERT INTO public.user_push_tokens (token, "userId", platform)
SELECT "firebaseToken", id, 'android'
FROM public.users
WHERE "firebaseToken" IS NOT NULL
  AND "firebaseToken" <> ''
  AND "firebaseToken" <> 'null'
ON CONFLICT (token) DO NOTHING;

COMMENT ON TABLE public.user_push_tokens IS
  'FCM tokens per device. Read by the app to push to every device of a user.';
