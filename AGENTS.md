# Agent and developer instructions

## Always run and test against the local backend

Never run, test or debug the app against production. Use the local Supabase (Docker), the edge functions and the
Firebase Auth + Storage emulators, with dummy data:

```bash
scripts/local_dev.sh up                    # start everything; writes secrets.local.json
scripts/local_dev.sh run -d emulator-5554  # flutter run against it (Android; -d chrome for the website)
scripts/local_dev.sh otp                   # sign-in codes (no SMS is sent)
```

- `reset` rebuilds the database from `supabase/migrations/` plus `supabase/local/seed_dummy.sql`; `status` / `down` as named.
- Plain `flutter run` (no `--dart-define-from-file=secrets.local.json`) talks to **production**. In VS Code / Cursor pick
  **PhysioConnect [Local]**, in Android Studio **local_main**. For Android from an editor, run `scripts/local_dev.sh run` once per device start, or
  `adb reverse` ports 55321, 9199 and 9198, so the device reaches this machine.
- Test logins (dummy, local only): patients `9000000001` (has bookings), `9000000002`, `9000000003`; doctors `9000000011`,
  `9000000012`, `9000000013`; admin `9999000001`. Any other number signs up as a new patient.
- Supabase Studio: http://127.0.0.1:55323 · Firebase emulator UI: http://127.0.0.1:4100
- Database: `docker exec -it supabase_db_physio_connect psql -U postgres`
- Ports differ from GIFTCityCarpool's, so both local stacks can run together.

What is different locally:

- **Payments**: the Razorpay keys are dummies, so checkout can't open. To pay, put your Razorpay **test** keys
  (`rzp_test_…`) in `supabase/.env.local`, then `down` and `up`. The script refuses live keys. The seeded doctors have
  made-up Route accounts, so doctor transfers fail unless you set a real test account on the doctor.
- **Push** is only logged (`Local run, push not sent: …`). **Emails and Google Meet links** need the `GOOGLE_CALENDAR_*`
  secrets, which are not set locally.
- Emulator logins and uploaded files are lost on `down`; the database is kept. Sign in again after a restart.
- iOS is not set up in this project (no `GoogleService-Info.plist`), so use Android or web.

The switch is `lib/config/app_env.dart` (`AppEnv.isLocal`). Without `--dart-define` it is Production, so release builds
and `scripts/deploy_all.sh` work as before.

## Database changes: local first

The schema lives in `supabase/migrations/`. The baseline (`20261214233959_baseline_from_production.sql`) is
production's `public` schema on 14 Dec 2026.

1. Write a **new** migration (`supabase migration new <name>`); never edit an applied one or change production by hand.
2. Apply and test it locally: `scripts/local_dev.sh reset`, then run the app.
3. Tables that need the app's anon key need an explicit `GRANT`; prefer row level security plus an edge function, as
   `doctor_application` does.
4. Production only when the user asks. One time, before the first `supabase db push`, tell it what it already has, or
   the push tries to create every table again:
   `supabase migration repair --status applied 20261214233959` (and `20261215090000` if that file was already run in
   the SQL editor). Then check `supabase db push --dry-run`.

## Edge functions

Served locally from `supabase/functions/` with `supabase/.env.local`; edits reload by themselves, changes to the env
file need `down` and `up`. Log: `supabase/.temp/local-dev/functions.log`.

`supabase functions deploy` reads `supabase/config.toml`, so don't add `[functions.*]` blocks there without meaning to
change production.

## Safety

- Never commit `secrets.local.json`, `supabase/.env.local` or `backups/` (real patient data). Seed data is fictional only.
- Commit, push and deploy only when the user asks.
