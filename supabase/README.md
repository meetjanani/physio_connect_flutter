# Local development

`scripts/local_dev.sh up` starts this backend on your machine with dummy data. See [`../AGENTS.md`](../AGENTS.md).

# Publishing service coverage

Run the migration in `migrations/20260921182448_service_coverage.sql` against the Supabase project before releasing the mobile flow.

Also apply newer migrations in order (production already has the ones up to 14 Dec 2026; those files are gone and `migrations/20261214233959_baseline_from_production.sql` holds the result):

- `migrations/20260925150000_booking_bulk_group.sql`
- `migrations/20260926140000_ratings_and_doctor_privacy.sql` (ratings columns + doctor.userId index)
- `migrations/20260930120000_doctor_privacy_indexes.sql` (booking/doctor indexes for multi-doctor filters)
- `migrations/20261003120000_doctor_public_catalog.sql` (`doctor_public` view + optional SELECT policy for active profiles)
- `migrations/20261004010000_online_session_meet.sql` (`session_type.mode`, `bookings.meetingUrl`)
- `migrations/20261129120000_user_push_tokens.sql` (`user_push_tokens`: push to every device a user is signed in on — Android app and website)
- `migrations/20261215090000_doctor_applications.sql` (`doctor_application`, `doctor_application_review`: in-app doctor applications). Undo with `rollbacks/20261215090000_doctor_applications_down.sql`.

## Online sessions (Google Meet)

Scheduling stays in the app (date + slot + pay). Video is a **Join** URL on the booking.

1. Set `session_type.mode` to `Online` (or keep `Home Visit`).
2. Deploy Edge Functions `verify-razorpay-payment` and `create-meet-for-booking`.
3. Optional auto-Meet: set function secrets
   - `GOOGLE_CALENDAR_CLIENT_ID`
   - `GOOGLE_CALENDAR_CLIENT_SECRET`
   - `GOOGLE_CALENDAR_REFRESH_TOKEN`
   for one PhysioConnect Google account with Calendar API enabled.
   Optional: `PHYSIOCONNECT_EMAIL` (defaults to `physioconnect.app@gmail.com`) is always added as a Meet attendee, along with the patient's and doctor's `users.guestEmail`.
4. If those secrets are missing, doctors can tap **Create Meet** / **Paste link** on the appointment.
5. WhatsApp is a backup chat (`wa.me`), not a scheduled video room.

## Doctor applications (in-app sign-up with admin review)

Doctors tap **Are you a physiotherapist? Apply to join** on the login screen, verify their number by SMS, fill in a four-step form and submit. Admins review it under **Admin > Doctor Applications**: mark each field OK, Needs change (with a note) or fix it, then send it back, reject it, or approve it. Approving opens the onboarding screen, which creates the user (if the number has none), the doctor profile, city and areas, copies the photo, and then marks the application approved. The doctor signs in with the number they verified.

To switch it on:

1. Run `migrations/20261215090000_doctor_applications.sql` in the SQL editor. Both tables have row-level security on and no policies, so the app's anon key can't read them; everything goes through the function below. To undo, run `rollbacks/20261215090000_doctor_applications_down.sql` (this deletes all applications; files in Storage stay).
2. Deploy the function: `supabase functions deploy doctor-application --no-verify-jwt`. It checks the caller's Firebase ID token itself (header `x-firebase-token`), because the app signs in with Firebase, not Supabase Auth.
3. Secrets it uses:
   - The service role key (Supabase sets `SUPABASE_SECRET_KEYS` / `SUPABASE_SERVICE_ROLE_KEY` for functions).
   - Optional `ADMIN_MOBILE_LIST`: comma-separated admin numbers (`+91…`). Users with `users.userType = 'admin'` are admins without it.
   - Optional email: the same `GOOGLE_CALENDAR_CLIENT_ID`, `GOOGLE_CALENDAR_CLIENT_SECRET`, `GOOGLE_CALENDAR_REFRESH_TOKEN` as `send-email`, plus `PHYSIOCONNECT_EMAIL` for the "new application" alert. Without them, no emails are sent and everything else works.
4. Firebase Storage: paste the rules in [`../firebase/storage.rules.snippet`](../firebase/storage.rules.snippet) (Console > Storage > Rules) with your admin numbers. Files go to `Doctor_Applications/<firebase uid>/`. Before publishing, check that no existing rule opens all paths.
5. Close the Google Form once the in-app flow is live. The CSV onboarding screen keeps working for older answers.

Files are kept after a decision (they are the record of what was checked). Admins open them through short download links; don't paste those links anywhere else.

## Push notifications

The app calls the edge function `send-booking-push` with a booking id and the side to notify. The function checks the caller's Firebase login, allows only that booking's patient, its doctor or an admin, looks up the devices and sends. The app holds no Google token and doesn't read other users' push tokens.

To switch it on, in this order (each step is safe for app versions already installed):

1. In Google Cloud (project `physio-connect-app`), create a service account with the single role **Firebase Cloud Messaging API Admin** and download a JSON key. Never commit it.
2. Save it as a secret, then delete the file: `supabase secrets set FCM_SERVICE_ACCOUNT_JSON="$(cat key.json)"`.
3. Deploy the functions: `supabase functions deploy send-booking-push` and `supabase functions deploy doctor-application` (it now shares its login check with the new function, in `functions/_shared/`).
4. Deploy the Firebase function: `firebase deploy --only functions:getFcmToken`. Then trigger a push from an installed 2.0.0 app. If it doesn't arrive, look at `firebase functions:log`.
5. Release the website and the Android app, and check that a real push arrives on both.
6. When Play Console shows (almost) nobody on 2.0.0 (13) or older, delete `getFcmToken`: `firebase functions:delete getFcmToken`, and remove it from `functions/index.js`. Older versions then stop sending pushes; everything else in them keeps working.

`scripts/deploy_all.sh` does steps 3 to 5 in one go, so do steps 1 and 2 before running it. Without the secret, bookings still work but no push is sent.

## 5-doctor soft launch

Ops pack:

- [`ops/5_doctor_seed.sql`](ops/5_doctor_seed.sql) — seed template + verification queries
- [`ops/SMOKE_TEST.md`](ops/SMOKE_TEST.md) — go-live smoke matrix

Coverage model for this release: **one doctor per area** via `area.doctorId`.
Bookings store `doctor.userId` in `bookings.doctorId`.

## Lightweight admin / ops checklist

Until a dedicated admin app exists, manage coverage from the Supabase dashboard (Table Editor / SQL):

1. **Cities & areas** — `city_state`, `area`, `service_areas`
2. **Doctors** — `doctor` row with `userId` linked to `users.id`, `userType = 'Doctor'`, registration number, Razorpay Route account, `sessionTypeId` / `timeSlotId` CSVs
3. **Coverage link** — set `area.doctorId` (live path). Optionally also `doctor_service_areas`
4. **Pause coverage** — set `isActive = false` on `area` or `service_areas`
5. **Disputes / refunds** — patient cancel frees the slot only; refund via doctor long-press (48h), Razorpay dashboard, or support email/WhatsApp in Help tab

## Role model

App resolves doctor role from `users.userType` (`Doctor` / `Patient`), with a legacy ID allowlist fallback. Prefer setting `userType` correctly when onboarding doctors.

To publish a new home-visit area:

1. Add or activate the state, city, and area row.
2. Create one `service_areas` row for the area and set its center `latitude`, `longitude`, and `radiusKm` (for example `5`).
3. Set `area.doctorId` to the serving doctor's **table id**. Optionally add `doctor_service_areas`.
4. Add or activate `session_type` rows with `mode = 'Home Visit'`.
5. Configure the matching active `time_slot` rows. Set `serviceAreaId` when a slot is area-specific; leave it null for a shared slot.

For online sessions, publish `session_type` rows with `mode = 'Online'`; they do not require a `service_areas` row. Keep `isActive` false until the provider, pricing, and customer-facing copy are ready.

Existing bookings are intentionally retained. New bookings store JSON snapshots so historical details do not change when coverage is edited.

The app groups the published records as `State — City`, lets the patient select an area, and assigns the doctor from `area.doctorId`.
