# PhysioConnect — End-to-End (E2E) Live Test Cases

Comprehensive live end-to-end test suite covering **Authentication & Sign-Up**, **Doctor Directory**, **Home Visit**, **Online Session (Google Meet)**, **Razorpay Test Mode Payments** (Web Payment Link & Android Native SDK), **Doctor Post-Session & Slot Management Workflows**, **Booking Edge Cases**, **Filters & Empty States**, **Push Notifications & Local Reminders**, **Admin Panel & Ops Queue**, and **Web Route Guards**.

> **Note on Patient Self-Cancellation**: Patient-side cancel (`_buildPatientCancelButton`) is currently commented out in `booking_detail_screen.dart`. Cancellation is tested from the Doctor/Admin status controls (`E2E-STAT-01`).

---

## 1. Test Environment & Preconditions

### 1.1 Test Logins (Firebase Test Phone Numbers)
`LoginScreen` automatically prepends `+91` (`countryCodeController.text = '+91'`), so enter the 10-digit number:

| Role | Mobile Number | Submitted E.164 | Static OTP | Expected Landing |
|---|---|---|---|---|
| **Patient** | `1122334455` | `+911122334455` | `111222` | Patient Dashboard (`Home`, `Bookings`, `Profile`, `About Us`) |
| **Doctor** | `5544332211` | `+915544332211` | `111222` | Dashboard (`Home` + `Bookings` tab titled **`Doctor Dashboard`**) |
| **Admin** *(for Suite I)* | `9999000001` | `+919999000001` | *(Firebase test OTP)* | Admin Panel (`Overview`, `Commissions`, `Bookings`, `Manage`, `Profile`) |

### 1.2 Razorpay Test Mode Setup
Ensure Supabase Edge Function secrets and Razorpay Dashboard are switched to **Test Mode**:
- `RAZORPAY_KEY_ID` = `rzp_test_...`
- `RAZORPAY_KEY_SECRET` = Razorpay test secret
- `RAZORPAY_WEBHOOK_SECRET` configured + Razorpay **Test Mode** Webhook pointing to `https://cjnxrkzrmeetzragwrlm.supabase.co/functions/v1/razorpay-webhook` with events: `payment.captured`, `payment.failed`, `order.paid`, `payment_link.paid`, `qr_code.credited`.
- **Web payment method (`_collectOnWeb`)**: Use **Pay on this device** (Razorpay Payment Link) and pay via **Test UPI ID `success@razorpay`** or a **Razorpay Test Card**. *(UPI QR cannot be paid in Razorpay test mode.)*
- **Android payment method (`RazorpayCheckout`)**: Native Razorpay Checkout sheet using **Test UPI `success@razorpay`** or **Razorpay Test Card**.

### 1.3 Data & Date Preconditions (Important App Rules)
1. **Assigned Doctor & Catalog**: At least one active City and Service Area must be assigned to the test Doctor (`5544332211`), and that doctor must have:
   - At least one **Home Visit** session type (`isOnline == false`)
   - At least one **Online** session type (`isOnline == true`)
   - At least **2+ active time slots** enabled for **Today** and **Tomorrow**
2. **Doctor Route Account**: For `Doctor Fund Release` / held transfer checks, the test doctor's `razorpayAccountId` / `razorpayAccountStatus` should be configured in Razorpay Test Mode.
3. **Date rules in `BookingDetailScreen`**:
   - **`DateTimeScreen` default date**: Opens on **Today** (`_fetchTimeSlotAfterDateSelection(DateTime.now())`).
   - **`Completed Session` & `Missed Appointment` (`noShow`)**: Locked by `_isAppointmentDateReached` until `today >= bookingDate`. Use **Today's date** when running full end-to-end completion, `Doctor Fund Release`, `Generate Invoice`, and Patient `Rate your session` live in one pass.
   - **Patient `Reschedule`**: Only visible when `_isAfterToday(bookingDate)` is true (strictly **Tomorrow or later**). Doctor/Admin can reschedule any paid confirmed booking.

---

## 2. Suite A — Authentication, Sign-Up & Session Persistence

### `E2E-AUTH-01` — Patient Login (`1122334455` / `111222`)
- **Preconditions**: User is signed out on `/login`.
- **Steps**:
  1. Enter `1122334455` in **Mobile Number**.
  2. Tap **Sign In**.
  3. On the OTP bottom sheet (`Enter Verification Code`), enter `111222` and tap **Confirm**.
- **Expected Result**:
  - Snackbar `Login successfully.` appears.
  - Navigates to `/dashboard`.
  - Bottom navigation shows `Home`, `Bookings`, `Profile`, `About Us`.
  - Home screen displays the **Book Appointment** floating button and **Our physiotherapists** section.

### `E2E-AUTH-02` — Invalid / Incomplete OTP Error Handling & Resend
- **Preconditions**: On OTP bottom sheet for `1122334455`.
- **Steps**:
  1. Tap **Confirm** before entering all 6 digits -> verify validation snackbar (`Please enter the 6-digit verification code.`).
  2. Enter `000000` and tap **Confirm**.
  3. Wait for countdown if testing **Resend**, or enter valid OTP `111222` and tap **Confirm**.
- **Expected Result**:
  - Step 1 blocks submission with a 6-digit OTP validation error.
  - Step 2 shows error snackbar (`invalid-verification-code` or Firebase error).
  - User remains unauthenticated and can log in cleanly with `111222`.

### `E2E-AUTH-03` — Logout & Doctor Login (`5544332211` / `111222`)
- **Preconditions**: Patient is logged in (after opening **Bookings** and **Profile** tabs).
- **Steps**:
  1. Open **Profile** tab -> tap **Logout**.
  2. Verify navigation back to `/login`.
  3. Enter `5544332211` -> tap **Sign In** -> enter OTP `111222` -> tap **Confirm**.
  4. Tap the **Bookings** bottom navigation tab.
  5. Open the **Profile** tab.
- **Expected Result**:
  - `Profile` header displays **Doctor Profile** with doctor stats (`Upcoming`, `Completed`, `Cancelled / NoShow`, `Total`) and the **Manage Time Slot** button (no stale patient state).
  - `Bookings` tab header displays **Doctor Dashboard** with patient names and phone numbers (not patient `My Bookings`).

### `E2E-AUTH-04` — New User Sign-Up (`/register`) & Terms Validation
- **Preconditions**: An unregistered Firebase test phone number (or fresh test number) not yet present in Supabase `users`.
- **Steps**:
  1. On `/login`, enter the unregistered 10-digit mobile number -> tap **Sign In**.
  2. Verify automatic redirect to `/register` (`SignupScreen`).
  3. Leave **Name** blank or leave the **Terms of Service** checkbox unchecked and tap **Sign Up**.
  4. Tap the **Terms of Service** link (`TERMS_OF_SERVICE_URL`) to verify it opens.
  5. Enter a valid **Name**, **Mobile Number**, check the Terms checkbox, and tap **Sign Up**.
  6. Complete OTP verification on the bottom sheet.
- **Expected Result**:
  - Unchecked Terms blocks signup with `Please approve Terms & Condition and Privacy Policy`.
  - Successful signup inserts the new row into Supabase `users`, shows `New user successfully created.`, completes OTP login, and lands on `/dashboard`.
  - *(Clean up the temporary test user afterward if running against production data.)*

### `E2E-AUTH-05` — Cold-Start Auth Persistence (`SplashScreen`)
- **Preconditions**: User is signed in (Patient or Doctor).
- **Steps**:
  1. Fully close and relaunch the app (Android/iOS) or reload the root URL (`/splash` / `/`) on Web.
  2. Log out via **Profile** -> **Logout**, then relaunch/reload `/splash`.
- **Expected Result**:
  - When `FirebaseAuth.instance.currentUser != null`, `SplashController` routes straight to `/dashboard` without showing `/login`.
  - After logout (`currentUser == null`), `SplashController` routes to `/login`.

---

## 3. Suite B — Doctor Directory & Direct Booking Entry Point

### `E2E-DIR-01` — Browse Physiotherapists & Book from Doctor Profile
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. On **Home**, verify **Our physiotherapists** preview cards are visible -> tap **See all** (`/doctors`).
  2. Search by the test doctor's name/degree in `Search by name, degree, or experience`.
  3. Tap the doctor card to open `/doctor-profile?id=<doctorId>`.
  4. Verify `About`, `Serves` area chips, and `Treatments offered` (`₹...`) render cleanly.
  5. Tap **Book a visit**. (If the doctor serves multiple areas, select an area from the **Choose an area** bottom sheet.)
- **Expected Result**:
  - Navigates straight to **Select Session Type** (`/selectSessionType`) with City, Area, and Doctor pre-selected, skipping City & Area screens.

---

## 4. Suite C — Home Visit End-to-End Flow

> **Goal**: Verify the complete Home Visit lifecycle from Patient booking and Razorpay test payment through Doctor completion, notes, prescription, fund release, invoice, and patient rating.

### `E2E-HV-01` — Select City, Area, Doctor & Home Visit Session Type
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. From **Home**, tap **Book Appointment** (`/selectServiceCity`).
  2. Search/select the City -> select the Service Area assigned to the test Doctor (`5544332211`). *(Note: if a city has only 1 area, it is pre-selected in the list; tap the area card to proceed, and pressing Back from Select Session Type returns to Select Area.)*
  3. On **Select Session Type** (`/selectSessionType`), verify a card with the green **`Home visit`** badge is listed.
  4. Tap the **`Home visit`** session card.
- **Expected Result**:
  - Navigates to **Select Date & Time** (`/selectDateAndTime`).
  - `SessionTypeInfo` shows the selected doctor and Home Visit session type & price.

### `E2E-HV-02` — Date, Time Slot & Home Address Validation
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. Keep **Number of sessions** = `1` and verify date is **Today's date** (so Doctor completion can be tested immediately).
  2. Select an available (non-booked) time slot chip under **Select Time**.
  3. Verify **Enter Address** is visible (and the Online Google Meet banner is **not** shown).
  4. Leave address fields blank and tap **Continue to Payment** to check validation.
  5. Enter:
     - **Apartment/House Name & Block number \***: `B-204, Green Valley Residency`
     - **Address \***: `SG Highway, Ahmedabad` (or tap the `Use current location` GPS icon to auto-fill/set coordinates)
     - **Email (optional)**: valid test email (optional)
  6. Tap **Continue to Payment**.
- **Expected Result**:
  - Step 4 blocks navigation and shows `Apartment/House name & block number is required` and `Address is required`.
  - Step 6 navigates to **Payment** (`/performPayment`).

### `E2E-HV-03` — Home Visit Payment (Razorpay Test Mode) & Confirmation
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. On **Payment**, verify Booking Summary shows Today's date, selected time slot, and exact `Total Amount` (`₹...`).
  2. Tap **Pay Now**.
  3. Complete payment in Razorpay Test Mode:
     - **On Web**: In the `Pay ₹...` dialog, tap **Pay on this device** (opens Razorpay Payment Link tab) -> pay using `success@razorpay` or Test Card -> return to PhysioConnect tab (auto-polls every 3s, or tap **I have paid — verify now**).
     - **On Android**: In native Razorpay Checkout sheet, pay using `success@razorpay` or Test Card.
- **Expected Result**:
  - `Preparing your booking…` -> checkout -> payment verification completes.
  - Navigates to **Booking Confirmed!** (`/bookingConfirmation`).
  - `Payment Status` shows `paid`, `Transaction ID` shows a non-empty `pay_...` ID, and the Home Visit note (`Please get ready 10 minutes before your appointment time`) + `BookingReminderOptInCard` are displayed.
  - Tap **Back to Home** -> returns to `/dashboard` and **Your Next Appointment** updates.

### `E2E-HV-04` — Patient Verifies Home Visit on `Home` & `My Bookings`
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. On **Home**, check **Your Next Appointment** shows Doctor name, Today's date, time, **View Details**, and **Reschedule** (no `Join` button).
  2. Open **Bookings** tab (`My Bookings`) -> verify date filter covers Today, card shows Doctor name, degree, **`Upcoming`** badge, **`View Details`**, and **`Call Doctor`** -> tap **View Details** on the Home Visit card (`/booking-detail?id=<id>`).
  3. On **Appointment Details**, tap **Therapist** (`View profile`) to verify `/doctor-profile?id=<doctorId>` opens, then navigate back.
- **Expected Result**:
  - Banner displays **Upcoming Appointment** (`Your session is scheduled and confirmed`).
  - `Address` row shows `B-204, Green Valley Residency ...` (tapping opens Google Maps directions when lat/long is set, or address search fallback).
  - `Online · Google Meet` row and `Join Google Meet` button are **NOT** shown.
  - `Payment Information` shows `Status: Paid`, `Payment Date`, and `Doctor Payout: On hold until the session is completed` (when Route transfer was created).

### `E2E-HV-05` — Doctor Views Booking & Edits Doctor's Notes
- **Actor**: Doctor (`5544332211`)
- **Steps**:
  1. Log out Patient and log in as Doctor (`5544332211` / `111222`).
  2. Open **Bookings** tab (`Doctor Dashboard`), ensure Today is within `From`–`To`.
  3. Tap **View Details** on the new Home Visit booking.
  4. Verify the **Patient** section displays the Patient's name and phone number (not the Doctor's own name).
  5. Tap the **Recommendations & Precautions** card under `Doctor's Notes`.
  6. Enter note HTML/text (e.g., `Perform 15 mins hot fomentation and gentle knee flexion exercises twice daily.`) and save.
- **Expected Result**:
  - Booking appears under Doctor Dashboard with patient name, phone number, **`Upcoming`** badge, and Home Visit session type; **Appointment Details** shows the Patient card and Home Visit address.
  - Doctor's note saves to Supabase and renders immediately in `Recommendations & Precautions`.

### `E2E-HV-06` — Doctor Marks Home Visit Completed, Releases Funds & Generates Documents
- **Actor**: Doctor (`5544332211`)
- **Steps**:
  1. On **Appointment Details**, tap **Change** in the status banner.
  2. Verify `Completed Session` is unlocked (enabled because `bookingDate` is Today). Select **Completed Session**.
  3. Verify **Doctor Fund Release** button appears -> tap **Doctor Fund Release** -> confirm **Release Funds** in dialog.
  4. Tap **Generate Prescription** -> verify prefilled patient, session, doctor, and registration fields -> submit/generate PDF.
  5. Tap **Generate Letter Head** -> verify PDF opens.
  6. Tap **Generate Invoice** -> verify PDF opens.
  7. Tap **Share Invoice** -> verify email field pre-fills `guestEmail` (or enter recipient email) -> tap **Send Invoice**.
- **Expected Result**:
  - Status updates to **Completed Session**; patient receives status notification (and email if `guestEmail` was provided).
  - `Doctor Payout` updates to **Released to doctor** (`transferStatus = released`) and `Doctor Fund Release` button disappears.
  - Prescription, Letterhead, Invoice PDF, and Share Invoice email succeed without errors.

### `E2E-HV-07` — Patient Verifies Completed Home Visit, Rating & Invoice
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. Log back in as Patient (`1122334455` / `111222`) -> open the completed Home Visit booking in **Bookings**.
  2. Verify updated `Doctor's Notes` are visible.
  3. Under **Rate your session**, tap the 5th star -> enter comment (`Great home visit session!`) -> tap **Submit**.
  4. Tap **Generate Invoice**.
- **Expected Result**:
  - Banner shows **Completed Session**.
  - Rating updates to **Your rating** with 5 filled stars and comment persisted after reloading the page.
  - Invoice PDF opens successfully.

---

## 5. Suite D — Online Session End-to-End Flow

> **Goal**: Verify the complete Online Session flow: address bypass, optional email invite, Razorpay test payment, Google Meet link creation/fallback, Join Google Meet (from Home, Card, and Details), WhatsApp fallback, completion, fund release, and rating.

### `E2E-ON-01` — Select Online Session Type & Date/Time
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. From **Home**, tap **Book Appointment** -> select City -> select Area assigned to test Doctor (`5544332211`).
  2. On **Select Session Type**, tap a session card with the purple **`Online`** badge (`isOnline == true`).
  3. On **Select Date & Time**:
     - Keep date as **Today's date** (for full live completion).
     - Select an available time slot.
     - Enter a valid email in **Email (optional)** (e.g., `patient.test@example.com`) to verify calendar invite display.
     - Verify **Enter Address** fields are **NOT** displayed and the blue info box (`This is an online session. After payment we add a Google Meet link...`) **IS** displayed.
  4. Tap **Continue to Payment**.
- **Expected Result**:
  - Proceeds directly to `/performPayment` without requiring any street address.

### `E2E-ON-02` — Online Session Payment & Google Meet Provisioning
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. On **Payment**, tap **Pay Now**.
  2. Complete Razorpay Test Mode payment (Test UPI `success@razorpay` or Test Card).
  3. Verify **Booking Confirmed!** shows the online info note (`Join from the app when your session is due...`), then tap **Back to Home**.
  4. Open **Bookings** -> open the new Online booking's **Appointment Details**.
- **Expected Result**:
  - `verify-razorpay-payment` marks booking `confirmed` / `paid` and invokes `create-meet-for-booking`.
  - **Appointment Details** shows:
    - `Session: Online · Google Meet`
    - `Invite email: patient.test@example.com`
    - `Join Google Meet` button (if Google Calendar is connected and `meetingUrl` was generated), OR `Your Meet link will appear here after it is created.` if Calendar OAuth is not connected yet.
  - When `meetingUrl` is present, **Home** (`Your Next Appointment`) and the **My Bookings** card also display the compact **Join** button.

### `E2E-ON-03` — Doctor Online Session Tools (`Create Meet`, `Paste link`, `Join`, `WhatsApp`)
- **Actor**: Doctor (`5544332211`)
- **Steps**:
  1. Log in as Doctor (`5544332211` / `111222`) -> open the Online booking in **Doctor Dashboard**.
  2. If no Meet URL exists yet, tap **Create Meet** (verifies `create-meet-for-booking` edge function).
  3. Tap **Paste link** -> enter `https://meet.google.com/abc-defg-hij` -> tap **Save** (tests manual Meet fallback).
  4. Tap **Join Google Meet** -> verify external Meet URL launches.
  5. Tap **WhatsApp patient** -> verify WhatsApp `wa.me` link launches with patient's number and prefilled session message.
- **Expected Result**:
  - Saved/created Meet URL persists on the booking (`meetingUrl` + `meetingProvider`).
  - Patient logging back in sees **Join Google Meet** immediately on **Appointment Details** and **Join** on **Home** & **My Bookings** cards.

### `E2E-ON-04` — Complete Online Session, Fund Release & Patient Rating
- **Actor**: Doctor (`5544332211`) then Patient (`1122334455`)
- **Steps**:
  1. Doctor changes status to **Completed Session**, taps **Doctor Fund Release** -> **Release Funds**, and verifies **Generate Prescription** / **Generate Invoice**.
  2. Patient logs in -> opens the completed Online booking -> submits star rating & comment -> verifies **Generate Invoice**.
- **Expected Result**:
  - Same post-session completion guarantees as Home Visit, with `Session: Online · Google Meet` preserved on details and invoice.

---

## 6. Suite E — Slot Management, Occupancy Locking & Communication

### `E2E-DOC-01` — Doctor `Manage Time Slot` & Minimum-2 Guard
- **Actor**: Doctor (`5544332211`) -> Patient (`1122334455`)
- **Steps**:
  1. As Doctor, open **Profile** -> tap **Manage Time Slot** (`/manage-time-slot`).
  2. Search for a slot (e.g., `7:00 pm`) and verify search matching works.
  3. Toggle one active slot OFF -> save/verify persistence.
  4. Attempt to disable slots down to `< 2` enabled slots -> verify guard snackbar `Keep at least 2 time slots enabled.`.
  5. Re-enable the slot if needed for subsequent tests.
  6. As Patient, go to **Select Date & Time** for this Doctor and verify the toggled-off slot is excluded from the grid.
- **Expected Result**:
  - Doctor's `timeSlotId` CSV updates in Supabase and immediately controls slots displayed to Patients.

### `E2E-SLOT-01` — Double-Booking Prevention (Slot Occupancy Locking)
- **Actor**: Patient (`1122334455`)
- **Preconditions**: Doctor has a `Paid` (or `Pending` unpaid) booking on Date `D` at Slot `S`.
- **Steps**:
  1. Start a new booking for the same Doctor on Date `D`.
  2. Inspect Slot `S` in **Select Time**.
- **Expected Result**:
  - Slot `S` is marked booked (`isBooked == true`) and cannot be selected for a second overlapping booking.

### `E2E-COMM-01` — Card & Detail `Call` / Callback / WhatsApp Actions
- **Actor**: Patient (`1122334455`) & Doctor (`5544332211`)
- **Steps**:
  1. On Patient **My Bookings** card, tap **Call Doctor**; also open **Appointment Details** -> tap **Call** on Therapist card.
  2. On Doctor **Doctor Dashboard** card, tap **Call Patient** (opens WhatsApp) and long-press **Call Patient** (opens `tel:` dialer); also open **Appointment Details** -> tap **Call** on Patient card.
- **Expected Result**:
  - Patient **Call** sends `'Patient callback request'` notification to Doctor and shows confirmation snackbar.
  - Doctor **Call** on detail screen sends `'Join your online session'` (Online) or `'Appointment reminder'` (Home visit) notification to Patient.

---

## 7. Suite F — Payment Edge Cases, Reschedule, Statuses, Bulk & Refund

### `E2E-PAY-01` — Payment Cancelled & `Pay now` Retry
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. Start a booking (Home Visit or Online) -> reach `/performPayment` -> tap **Pay Now**.
  2. Close/cancel the Razorpay sheet (Android) or tap `X` / Close on the `Pay ₹...` dialog (Web) without paying.
  3. Observe behavior:
     - **Android**: Unpaid draft is deleted (`deleteUnpaidDraftsIfNoPaymentId = true`) and failure/cancelled snackbar appears; user can tap **Pay Now** again cleanly.
     - **Web**: Draft is kept (`Pending Payment`); open **Bookings** -> open that pending booking -> tap **Pay now** -> complete payment in test mode.
- **Expected Result**:
  - No duplicate bookings or stuck loading spinners; retry via **Pay now** transitions the existing booking to `Upcoming Appointment` / `Paid`.

### `E2E-PAY-02` — Payment Failure & Webhook / Auto-Reconciliation
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. Start payment and simulate a **Failed** payment in Razorpay Test Mode (e.g., UPI `failure@razorpay` or Razorpay test failure option).
  2. Verify error snackbar and that booking remains payable (`Pay now` on Web, or re-attempt on Payment screen).
  3. **Tab-close safety net (Web)**: Open the Payment Link, complete payment with `success@razorpay`, close the dialog/tab *before* polling finishes, then re-open **Bookings** (`My Bookings`).
- **Expected Result**:
  - `_reconcileUnpaidBookings` (and/or `razorpay-webhook`) reconciles the order with Razorpay and displays the booking as **Paid** / **Confirmed**.

### `E2E-RESCH-01` — Patient & Doctor Reschedule (Future Booking)
- **Actor**: Patient (`1122334455`) & Doctor (`5544332211`)
- **Preconditions**: Create/use a **Paid + Confirmed** booking dated **Tomorrow or later**. *(Verify Today's bookings hide **Reschedule** for Patients.)*
- **Steps**:
  1. As Patient, open the future booking -> tap **Reschedule**.
  2. Pick a different future date and an available time slot -> tap **Confirm**.
  3. Log in as Doctor -> open the same booking -> verify updated date/time -> tap **Reschedule** -> move it to another available slot -> tap **Confirm**.
- **Expected Result**:
  - Occupied slots appear disabled/red (`Occupied slots are shown in red and cannot be selected`).
  - Booking date and time update in Supabase and UI for both Patient and Doctor.

### `E2E-STAT-01` — Doctor `Missed Appointment` (`noShow`) & `Cancelled Appointment`
- **Actor**: Doctor (`5544332211`) & Patient (`1122334455`)
- **Steps**:
  1. On a **Today** Paid booking, Doctor taps **Change** -> selects **Missed Appointment** (`noShow`).
  2. Verify Doctor/Patient status banner shows **`Missed Appointment`** and the booking is removed from **Your Next Appointment** on Home.
  3. Verify Patient detail screen hides **Rate your session** for `noShow` (as well as `cancelled` and `refunded`), while **Generate Invoice** remains available for `noShow`.
  4. On another Paid/Confirmed booking, Doctor taps **Change** -> selects **Cancelled Appointment** (`cancelled`).
  5. Start a new booking for that same Doctor + Date and inspect the previously booked slot.
- **Expected Result**:
  - Status updates to **`Missed Appointment`** / **`Cancelled Appointment`** (`No Show` / `Cancelled` badge on list cards) and notifications are sent.
  - Cancelling frees the time slot in `getTimeSlotsMaster` so it can be booked again.

### `E2E-FLOW-01` — Abandoned Booking State Reset
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. Start a booking -> on **Select Date & Time**, set **Number of sessions** = `3` and select a time slot.
  2. Press Back repeatedly to return to Home (`/dashboard`).
  3. Tap **Book Appointment** again -> select City, Area, and Session Type -> reach **Select Date & Time**.
- **Expected Result**:
  - **Number of sessions** resets cleanly to `1` and no previous slots, conflicts, or pending booking IDs carry over.

### `E2E-BULK-01` — Multi-Session (Bulk) Booking, Conflict Resolution & Group Payout/Invoice
- **Actor**: Patient (`1122334455`) & Doctor (`5544332211`)
- **Steps**:
  1. Start a new booking -> on **Select Date & Time**, tap `+` on **Number of sessions** to set count = `3`.
  2. Switch **Repeat** chip (**Every day** -> **Alternate day** / **Every 2 days**), and tap a date row to verify editing a date cascades to later dates.
  3. Pick a preferred time slot. If any date shows **`Conflict · Tap to choose time`**, tap **Choose** and pick an alternate free slot.
  4. Verify **Continue to Payment** enables only after all conflicts are resolved -> tap it -> confirm **Confirm appointments** dialog (`3 appointments will be created...`).
  5. On **Payment**, verify `Total Amount` = `sessionPrice × 3` and pay once in Razorpay Test Mode -> verify **Booking Confirmed!** lists `3 sessions`.
  6. As Doctor, mark **only 1** of the 3 sessions `Completed`, tap **Generate Invoice** -> verify guard message (`Invoice not ready ... 2 appointment(s) still need updating.`).
  7. Mark the remaining 2 sessions `Completed`, then test **Generate Invoice** (combined multi-session PDF) and **Doctor Fund Release** (releases all 3 `bookingIds` in the group).
- **Expected Result**:
  - Single Razorpay order pays for all 3 bookings sharing `bulkAppointmentId`.
  - Group invoice and group payout release enforce all-sessions readiness accurately.

### `E2E-REF-01` — Doctor Double-Long-Press Refund (Within 48 Hours)
- **Actor**: Doctor (`5544332211`)
- **Preconditions**: Paid booking verified within the last 48 hours, not yet refunded.
- **Steps**:
  1. Open the paid booking as Doctor -> scroll to **Long Press Twice to Unlock Refund**.
  2. Long press once -> observe snackbar `Refund Locked`.
  3. Long press a second time -> button enables and changes to **Refund Payment**.
  4. Tap **Refund Payment** -> confirm in **Confirm Refund** dialog.
- **Expected Result**:
  - `initiate-refund` edge function processes Razorpay test refund.
  - Booking updates to `paymentStatus = refunded`, `bookingStatus = refunded`, showing `Payment refunded` notice, `Refund Reference` (`rfnd_...`), and `Generate Invoice` remains available.

---

## 8. Suite G — Filters, Empty States, Push Notifications & Reminders

### `E2E-FILT-01` — Booking Filters & Search/Empty States
- **Actor**: Patient (`1122334455`) & Doctor (`5544332211`)
- **Steps**:
  1. On **Bookings** (`My Bookings` / `Doctor Dashboard`), tap **Last 7 days**, **Last 30 days**, and **This month** quick-filter chips, then pick custom **From** / **To** dates with no bookings.
  2. Verify empty state (`No appointments found` + `Book Appointment` CTA for non-admin users).
  3. On **Select City** (`/selectServiceCity`), **Select Area** (`/selectServiceArea`), and **Our physiotherapists** (`/doctors`), type a non-matching query (`zzzzzz`).
- **Expected Result**:
  - Quick filters and custom date ranges refresh bookings without stale results.
  - Empty states display cleanly (`No physiotherapists match your search.` etc.).

### `E2E-NOTIF-01` — FCM Push Tokens, Notification Tap Routing & Local Reminders
- **Actor**: Patient (`1122334455`) & Doctor (`5544332211`)
- **Steps**:
  1. On **Home** (Web) or **Booking Confirmed!** / **Profile**, accept notifications in `WebPushBanner` / `BookingReminderOptInCard`.
  2. Verify a token is registered for the logged-in user in Supabase `user_push_tokens`.
  3. Keep Doctor logged in on a device/browser and have Patient trigger a booking payment or **Call Doctor** (`sendReminderNotification`).
  4. Tap the received push notification.
  5. On Android/iOS, verify `AppointmentReminderService` schedules `T-24h` and `T-1h` local reminders for future confirmed bookings.
  6. Tap **Logout** on **Profile** and verify `PushNotificationService.unregister()` cleans up the active token so the signed-out user stops receiving pushes.
- **Expected Result**:
  - Push arrives for the target role only, tapping navigates to Bookings (`_openBookingsWhenReady`), and logout stops further pushes to that device.

---

## 9. Suite H — Profile, Help & Support, and Web Route Guards

### `E2E-PROF-01` — Edit Name, Edit Email & Pre-fill
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. Open **Profile** tab -> tap **Edit name** -> update name -> save.
  2. Tap **Edit email** -> enter valid email -> save.
  3. Start a new booking -> reach **Select Date & Time** -> verify **Email (optional)** is pre-filled with the saved email.
- **Expected Result**:
  - Name and email persist across app restarts and pre-fill future bookings.

### `E2E-HELP-01` — Help & Support / Cancellation Policy Tab
- **Actor**: Patient (`1122334455`)
- **Steps**:
  1. Tap **About Us** (`Help & Support`) bottom navigation tab.
  2. Verify **About Us (Physio Connect)**, **Share with friends**, **WhatsApp support**, **Email support** (`physioconnect.app@gmail.com`), and **Cancellation & refund policy** cards load and launch external actions cleanly.

### `E2E-WEB-01` — Web Refresh, Deep Links & Route Guards (Web Only)
- **Steps**:
  1. While logged in as Patient on Web, open `/booking-detail?id=<validId>` and refresh the browser (`F5` / Cmd+R).
  2. Open `/doctor-profile?id=<validDoctorId>` and refresh the browser.
  3. Try navigating directly to `/performPayment` without completing booking steps.
  4. Log out and try opening `/booking-detail?id=<validId>` or `/dashboard` directly.
- **Expected Result**:
  - Steps 1–2 reload the exact booking / doctor profile without crashing or bouncing to login.
  - Step 3 is intercepted by `BookingStepGuard` and redirected back.
  - Step 4 is intercepted by `AuthGuard` and redirected to `/login`.

---

## 10. Suite I — Admin Panel & Ops Queue (`+919999000001`)

### `E2E-ADM-01` — Admin Login, Role Guard & Overview KPIs (`/admin-overview`)
- **Actor**: Admin (`9999000001`) + Non-admin verification (`1122334455`)
- **Steps**:
  1. While logged in as Patient (`1122334455`), try opening `/admin-overview` or `/admin-ops` -> verify `AdminGuard` blocks access (`AdminOnlyNotice` or redirect).
  2. Log out and log in with Admin mobile `9999000001` (`+919999000001`).
  3. Verify 5 bottom nav tabs: `Overview`, `Commissions`, `Bookings`, `Manage`, `Profile` (`Admin Profile`).
  4. On **Admin Overview**, change date range, verify `Platform Commission Earned` excludes unpaid/pending orders, and tap **Export Bookings CSV**.
- **Expected Result**:
  - Non-admins cannot access admin screens.
  - Overview KPIs match paid bookings only and CSV share/clipboard copy succeeds.

### `E2E-ADM-02` — Doctor Commissions & Drill-Down (`/admin-commissions`)
- **Actor**: Admin (`9999000001`)
- **Steps**:
  1. Open **Commissions** tab (`/admin-commissions`).
  2. Toggle the "only with bookings" filter and tap **Export Doctor Summary CSV**.
  3. Tap a doctor row (e.g., Doctor `5544332211`) to drill down to `/admin-bookings?doctorUserId=...&from=...&to=...`.
- **Expected Result**:
  - Drill-down opens filtered bookings for that doctor & date range; refreshing the browser preserves the URL query filters.

### `E2E-ADM-03` — Admin All Bookings & Booking Detail Actions
- **Actor**: Admin (`9999000001`)
- **Steps**:
  1. Open **Bookings** tab (`All Bookings`), filter by **Doctor** dropdown and segment chips (`All`, `Active / Ongoing`, `Past`, `Cancelled / Refunded`), plus quick filters (`Today`, `Lifetime`).
  2. Open a booking's **Appointment Details**:
     - Verify both **Patient** card (with WhatsApp & Call shortcuts) and **Therapist** card appear.
     - Verify `Platform Commission`, `Doctor Share`, `Order ID`, `Payment Reference`, and `Transfer Reference` rows appear for paid bookings.
     - On an unpaid booking with an `orderId`, tap **Check Payment Status** (`_checkPaymentAsAdmin`).
     - Tap **Change** status -> verify confirmation dialog (`Change status?`) appears before updating.
- **Expected Result**:
  - Patient-only actions (`Pay now`, `Rate`, `Call Doctor`) are hidden for Admin; Admin payment check, reschedule, fund release, and invoice work cleanly.

### `E2E-ADM-04` — Admin Ops Queue (`/admin-ops`)
- **Actor**: Admin (`9999000001`)
- **Steps**:
  1. Open **Manage** -> **Ops Queue** (`/admin-ops`) and inspect all 4 tabs:
     - `payments`: verify a stuck order against Razorpay.
     - `meet`: create a missing Google Meet link for a paid online booking.
     - `payouts`: release held Razorpay Route funds for a completed booking group.
     - `ratings`: review doctor ratings and toggle low-ratings filter.
- **Expected Result**:
  - Each Ops action updates state immediately and removes resolved items from the queue.

### `E2E-ADM-05` — Admin Management Hub (`/admin-manage`)
- **Actor**: Admin (`9999000001`)
- **Steps**:
  1. Open **Doctors** (`/admin-doctors`), edit a test doctor's split/slots/sessions (or inspect read-only if live), and save.
  2. Open **Users & Roles** (`/admin-users`), search for Patient (`1122334455`) or Doctor (`5544332211`), and verify role/link display.
  3. Open **Cities & Areas** (`/admin-catalog?tab=cities`) and **Session Types & Time Slots** (`/admin-catalog?tab=sessions`) and verify all 4 catalog tabs load cleanly.
- **Expected Result**:
  - All management screens load, search/filter, and persist edits cleanly.

---

## 11. Quick Live Execution Checklist

| # | Flow | Platform | Status | Notes / Booking ID |
|---|---|---|---|---|
| 1 | `E2E-AUTH-01..05` Login, Invalid OTP, Logout, Sign-Up, Cold-Start | Web / Android | [ ] | |
| 2 | `E2E-DIR-01` Doctor Directory & Profile Direct Booking | Web / Android | [ ] | |
| 3 | `E2E-HV-01..07` Home Visit Full E2E + Payment + Complete + Payout + Invoice + Rating | Web / Android | [ ] | |
| 4 | `E2E-ON-01..04` Online Session Full E2E + Payment + Meet + Complete + Payout + Rating | Web / Android | [ ] | |
| 5 | `E2E-DOC-01`, `E2E-SLOT-01`, `E2E-COMM-01` Slot Mgmt, Occupancy Lock & Call/WhatsApp | Web / Android | [ ] | |
| 6 | `E2E-PAY-01..02` Cancel / Failure / Webhook Reconciliation | Web / Android | [ ] | |
| 7 | `E2E-RESCH-01`, `E2E-STAT-01` Reschedule, No-Show & Doctor Cancel | Web / Android | [ ] | |
| 8 | `E2E-BULK-01` Multi-session Bulk Booking + Conflicts + Group Invoice/Release | Web / Android | [ ] | |
| 9 | `E2E-REF-01` Doctor 48h Refund Flow | Web / Android | [ ] | |
| 10 | `E2E-FILT-01`, `E2E-NOTIF-01` Filters, Empty States, Push Tokens & Local Reminders | Web / Android | [ ] | |
| 11 | `E2E-PROF-01`, `E2E-HELP-01`, `E2E-WEB-01` Profile, Support & Web Route Guards | Web / Android | [ ] | |
| 12 | `E2E-ADM-01..05` Admin Overview, Commissions, Bookings, Ops Queue & Manage Hub | Web / Android | [ ] | |
