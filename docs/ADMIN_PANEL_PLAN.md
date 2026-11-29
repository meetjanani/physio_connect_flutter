# PhysioConnect — Admin Panel Architecture & Implementation Plan (Phase 1 + Phase 2)

> **Goal:** Add a complete, crash-safe Admin Panel inside the existing Flutter app (Mobile + Web) using the existing Firebase Phone OTP + Supabase `users` authentication, **zero database schema changes**, **direct Supabase queries only (no RPCs)**, and **existing project coding style**.

---

## 1. Non-Negotiable Constraints & Engineering Rules

1. **Zero Database Schema Changes:**
   - Do **not** alter any Supabase table, add SQL migrations, or create triggers/views.
   - All required columns already exist in `users`, `bookings`, `doctor`, `city_state`, `area`, `doctor_service_areas`, `session_type`, and `time_slot` (see `lib/utils/database_schema.dart`).
   - Only **one data row** is needed in Supabase `users` for each admin phone number (plus Firebase Console test phone + static OTP).
2. **Supabase Queries Only (No RPCs / Hidden Functions):**
   - Use standard `supabaseClient.from(...).select/insert/update/delete` queries with `DatabaseSchema.*` constants.
   - Do **not** create any Postgres RPC functions (`supabase.rpc(...)`).
3. **Keep `SupabaseController` Clean — Add `AdminSupabaseController`:**
   - `lib/supabase/supabase_controller.dart` is already ~1,000 lines.
   - Create `lib/supabase/admin_supabase_controller.dart` (`AdminSupabaseController`) for all new admin-specific Supabase queries and client-side aggregations.
   - Reuse existing methods on `SupabaseController.to` wherever possible:
     - `getBookingById`, `getFilteredBookings` (extended with optional `isAdmin` / `filterDoctorUserId`), `getBookingsByBulkAppointmentId`
     - `updateBookingStatus`, `updateBookingDate`, `updateDoctorTimeSlotIds`
     - `getCityState`, `getServiceAreas`, `getActiveServiceAreas`, `getSessionTypeMaster`, `getActiveTimeSlots`
     - `checkWebPaymentStatus`, `releaseDoctorPayment`, `callInitiateRefundEdgeFunction`, `ensureGoogleMeetForBookings`, `sentNotification`
4. **Match Existing Project Coding Style:**
   - Use the same GetX + Flutter patterns already used in `BookingHistoryScreen`, `DoctorEarningsScreen`, and `ManageTimeSlotScreen`:
     - `GetxController` with `static X get to => Get.find();`, `RxBool`, `RxList`, `Rxn<T>`, `Obx(...)`
     - `StatefulWidget` / `StatelessWidget` with `commonAppBar(...)`, `AppColors.*`, `AppSpacing.*`, `GoogleFonts.inter(...)`, `PhysioProgressBar`, `buildDatePickerButton(...)`, `showSuccessSnackbar` / `showErrorSnackbar`
     - Straightforward imperative Dart (`if/else`, `for` loops, `try/catch`) — avoid overly clever or experimental syntax and do **not** add new third-party packages.
5. **No Duplicate Booking History Screens or Cards:**
   - Reuse `BookingHistoryScreen`, `BookingHistoryController`, `SessionBookingCard`, and `BookingDetailScreen` / `BookingDetailRoute` for all platform-wide and doctor-wise booking views.

---

## 2. Authentication & Admin Phone Allowlist

### How Existing Auth Works (Verified)
1. `LoginScreen` (`lib/ui/logIn/login_screen.dart`) sets `countryCodeController.text = '+91'` and submits `'+91' + mobileNumber.text`.
2. `LoginController.signIn()` validates the form using `String.validateMobile()` (`lib/utils/field_validations.dart`).
3. `FirebaseAuthController.fbLogin(phoneNumber)` (`lib/supabase/firebase_auth_controller.dart`):
   - Calls `checkUserIsRegisteredOrNot(phoneNumber)` against Supabase `users` (`mobileNumber == phoneNumber.trim()`). If missing, it redirects to `AppPage.signUpScreen`.
   - Calls Firebase `verifyPhoneNumber` (mobile) or `signInWithPhoneNumber` (web).
   - After OTP verification, `fetchUserProfile(phoneNumber)` loads `UserModelSupabase`, saves it to secure storage, and routes to `AppPage.dashboardScreen`.

### Locked Auth Decision (Zero Changes to Auth Module)
- **Admin mobile number:** **`9999000001`** (10 digits → `+919999000001`).
- **Auth module stays 100% untouched:** Do **not** modify `LoginScreen`, `LoginController`, `FirebaseAuthController`, `OtpPage`, `SignUpController`, or `validateMobile()` (`lib/utils/field_validations.dart`).
- **Setup outside code:**
  - In **Firebase Console → Authentication → Sign-in method → Phone → Phone numbers for testing**, register `+919999000001` with your private 6-digit static OTP so real SMS is never sent to anyone else.
  - Ensure one row exists in Supabase `users` with `mobileNumber = '+919999000001'` and `userType = 'admin'` (even if `userType` is `'Patient'`, the `ADMIN_MOBILE_LIST` allowlist recognizes it as admin).

### Code Design for Admin Role Detection
* **`lib/utils/enum.dart`**:
  ```dart
  enum UserType { patient, doctor, admin }
  ```
* **`lib/utils/constants.dart`** (mirrors existing `DOCTOR_USER_ID_LIST` / `isDoctorTypeUser`):
  ```dart
  const List<String> ADMIN_MOBILE_LIST = [
    '+919999000001', // Primary Admin (Firebase test OTP)
  ];

  bool isAdminTypeUser(UserModelSupabase? user) {
    if (user == null) return false;
    final mobile = (user.mobileNumber ?? '').replaceAll(' ', '').trim();
    if (ADMIN_MOBILE_LIST.contains(mobile)) return true;
    final type = (user.userType ?? '').toLowerCase().trim();
    return type == UserType.admin.name;
  }
  ```
  - Optional: also normalize comparison by stripping `+91` or matching last 10 digits if formats vary, while keeping `+91...` exact match as primary.
* **`lib/utils/app_shared_preference.dart`**:
  - Note: `SecureStorage.userIsAdminSessionStorage` already exists; persist `isAdminTypeUser(user)` if helpful, while always computing `isAdminTypeUser(user)` from `UserModelSupabase` as source of truth.
* **Routing after Login (`DashboardBottomNavigationScreen`)**:
  - In `lib/ui/dashboard/dashboard_bottom_navigation_screen.dart`, check `_isAdmin = isAdminTypeUser(value)`.
  - If `_isAdmin == true`, render the **Admin Navigation Tabs**:
    1. **Overview** (`AdminDashboardScreen` — Platform Commission + KPIs + Ops Alerts)
    2. **Commissions** (`AdminDoctorCommissionScreen` — Doctor-wise Commission & Payouts)
    3. **Bookings** (`BookingHistoryScreen` — Reused screen in Admin mode)
    4. **Manage** (`AdminManagementHubScreen` — Doctors, Users, Areas, Session Types, Slots, Ratings)
    5. **Profile** (`ProfileAboutUsScreen` — Shows `Admin Profile` badge + Logout)
  - Existing Patient and Doctor tab flows remain **100% untouched**.

---

## 3. Combined Feature Scope (Phase 1 + Phase 2)

### Part A — Core Revenue & Booking Visibility (Phase 1)

#### 1. Platform Commission Screen (Date Range: From / To)
- **Date Filter UI:** Reuse `buildDatePickerButton` (`lib/utils/view_extension.dart`) + quick filter chips (`Today`, `Last 7 days`, `Last 30 days`, `This month`), matching `BookingHistoryScreen`.
- **Date Field Choice:** Filter by `bookingDate` (`yyyy-MM-dd`) by default (consistent with `BookingHistoryScreen` and `DoctorEarningsScreen`), with an optional toggle to filter by `paymentVerifiedAt` if needed for cash-basis accounting.
- **Data Rules (Verified against `create-razorpay-order/index.ts`):**
  - `create-razorpay-order` writes `platformFeeAmount` and `doctorAmount` when `paymentStatus == 'created'` (before payment succeeds).
  - Therefore, **Commission & Revenue totals must ONLY include rows where `paymentStatus.toLowerCase() == 'paid'`** (or track `refunded` separately).
  - Fallback for older rows where `platformFeeAmount == null`: compute from `price` and the doctor's `percentageSplit` (default `85` → platform fee `15%`), matching `SupabaseController.getDoctorEarningsSummary`.
- **KPI Cards:**
  - **Platform Commission Earned (`₹`)** — `sum(platformFeeAmount)` on paid bookings
  - **Gross Paid Revenue (`₹`)** — `sum(price)` on paid bookings
  - **Doctor Share (`₹`)** — `sum(doctorAmount)` on paid bookings
  - **Paid Sessions Count** vs **Active / Upcoming** vs **Completed**
  - **Refunded Count & Amount (`₹`)** (`paymentStatus == 'refunded'`)
  - **Transfer Settlement Summary:** **Released (`transferStatus == 'released'`)** vs **On Hold** (`₹` awaiting release)
- **CSV Export Button (Zero-package):** Generate CSV text in Dart and share/copy using already-installed `share_plus` (`SharePlus`) or clipboard.

#### 2. Doctor-Wise Platform Commission Screen (Date Range: From / To)
- Uses the same `From / To` date range picker and quick chips.
- Fetches all doctors via `AdminSupabaseController.getAllDoctorsForAdmin()` (`select('*')` — **not** `doctorPublicColumns` so `percentageSplit`, `isActive`, and `razorpayAccountStatus` are included) and groups paid bookings in `from..to` by `bookings.doctorId` (which stores **`doctor.userId`**, not `doctor.id`).
- Displays per-doctor summary cards/rows:
  - Doctor Name, Active/Inactive badge, Razorpay Route status (`active` / not onboarded)
  - Commission Split (`Doctor 85% / Platform 15%` from `doctor.percentageSplit`)
  - Total Paid Sessions (Completed / Active / Cancelled-Refunded)
  - Gross Volume (`₹`), Doctor Share (`₹`), **Platform Commission (`₹`)**
  - Held vs Released payout (`₹`)
- **Drill-down Interaction:** Tapping any doctor card opens the **existing `BookingHistoryScreen`** pre-filtered to `doctor.userId` and the same `From / To` dates.

#### 3. Platform-Wide & Doctor-Wise Bookings — Reusing `BookingHistoryScreen`
No duplicate booking list screen or card widget will be created. Changes are purely additive and conditional on `isAdmin`:
- **`SupabaseController.getFilteredBookings`**:
  - Add optional named parameters `{bool isAdmin = false, int? filterDoctorUserId}` (keeps existing callers 100% compatible).
  - When `isAdmin == true`:
    - If `filterDoctorUserId != null && filterDoctorUserId > 0`: filter `.eq(DatabaseSchema.bookingsDoctorId, filterDoctorUserId)`.
    - Otherwise: fetch all bookings across all doctors within `fromDate..toDate`.
- **`BookingHistoryController`**:
  - Add:
    - `RxBool isAdmin = false.obs;`
    - `RxnInt selectedDoctorUserId = RxnInt();` (stores `doctor.userId`)
    - `RxString statusSegment = 'all'.obs;` (`'all'`, `'active'`, `'past'`, `'cancelled'`)
    - `RxList<DoctorModel> allDoctors = <DoctorModel>[].obs;`
  - Expose computed `List<BookingsModel> get displayBookings`:
    - **`active`** (Active / Ongoing): `bookingStatus` is `pending`, `confirmed`, or `booked` **and** `bookingDate >= today` (in local `yyyy-MM-dd`).
    - **`past`** (Past History): `bookingStatus` is `completed`, `cancelled`, `canceled`, `noshow`, `refunded`, **or** `bookingDate < today`.
    - **`cancelled`**: `cancelled`, `canceled`, `noshow`, `refunded`.
    - **`all`**: all rows in the date range.
  - Skip `_reconcileUnpaidBookings` when `isAdmin.value == true` (already skipped when `isDoctor.value == true`).
- **`BookingHistoryScreen`**:
  - Optional constructor args: `initialDoctorUserId`, `initialFromDate`, `initialToDate`, `initialStatusSegment`, `customTitle`.
  - When `controller.isAdmin.value == true`:
    - AppBar title: `customTitle` (e.g. `"Dr. Name · Bookings"`) or `"All Bookings"`.
    - Inside `_buildDateFilter`: add a **Doctor Dropdown** (`All Doctors` + doctor list) and **Status Filter Chips** (`All`, `Active / Ongoing`, `Past`, `Cancelled / Refunded`).
    - In `_buildEmptyState`: hide the patient `"Book Appointment"` button for Admin.
- **`SessionBookingCard`**:
  - When `controller.isAdmin.value == true`:
    - Show **Doctor Name** alongside **Patient Name** (e.g., `Dr. Parul Desai → Patient Name`).
    - Show a compact **Price / Platform Fee / Payment Status** line (e.g. `₹800 · Fee ₹120 · Paid`).
    - Replace patient `"Call Doctor"` notification button with **View Details** and optional direct WhatsApp/Dialer buttons for Patient / Doctor (never send patient callback notifications as Admin).
- **`BookingDetailRoute` & `BookingDetailScreen`**:
  - In `BookingDetailRoute._load`: allow `allowed` when `isAdminTypeUser(me)` is true (prevents 404/blocked error on web refresh `/booking-detail?id=42`).
  - In `BookingDetailScreen`:
    - When `controller.isAdmin.value == true`:
      - Show both **Patient Details** and **Therapist Details** (hide patient `"Call"` callback request button, hide patient `"Pay now"` / `"Rate"` buttons).
      - Allow Admin to view notes, view invoice, copy/open Google Meet link, and access Phase 2 operational overrides (Status change, Reschedule, Check Payment Status, Create Meet Link, Release Doctor Funds).

---

### Part B — Operational & Management Tools (Phase 2)

#### 4. Operations & Payment Health Monitor (Admin Action Queue)
Directly solves real-world support cases visible in your schema & Edge Functions:
1. **Stuck / Unreconciled Payments:**
   - Query recent bookings where `paymentStatus` is `'created'` or `'pending'` (or has `paymentFailureReason`) and `orderId` is non-empty.
   - One-tap **"Verify with Razorpay"** button calling existing `SupabaseController.to.checkWebPaymentStatus(...)`.
2. **Missing Google Meet Links (Online Sessions):**
   - Query paid upcoming bookings where `meetingUrl` is null/empty and session mode is online.
   - One-tap **"Generate Meet Link"** calling existing `SupabaseController.to.ensureGoogleMeetForBookings(...)`.
3. **Held Doctor Transfers Ready to Release:**
   - Query bookings where `bookingStatus == 'completed'`, `paymentStatus == 'paid'`, `razorpayTransferId` is non-empty, and `transferStatus != 'released'`.
   - One-tap **"Release Funds"** calling existing `SupabaseController.to.releaseDoctorPayment(bookingIds: ..., doctorId: booking.doctorId)`.
   - *Verified:* `release-doctor-payment/index.ts` validates `booking.doctorId == doctorId` and `bookingStatus == 'completed'`, so passing `appointment.doctorId` from Admin works **with zero Edge Function or DB changes**.
4. **Refund Override (Optional Edge Function Note):**
   - Within 48 hours of `paymentVerifiedAt`, `callInitiateRefundEdgeFunction` works by passing `appointment.doctorId`.
   - If Admin later needs refunds **after 48 hours**, that requires only a small optional flag/check inside `supabase/functions/initiate-refund/index.ts` (still **zero DB changes**).

#### 5. Doctor Management & Onboarding
Addresses the existing note in `DoctorEarningsScreen`: *"Ask admin to set doctor.userId"*.
- **Doctor List Screen:** Shows all doctors (`isActive = true` and `false`) with `percentageSplit`, `razorpayAccountStatus`, linked `userId`, assigned areas count, and active slots count.
- **Create / Edit Doctor Form:**
  - Fields mapping 1:1 to `doctor` table (`DatabaseSchema`):
    - `name`, `degree`, `experience`, `drRegNumber`, `biodata`, `profilePhotoUrl`
    - `percentageSplit` (e.g., `85`)
    - `isActive` toggle
    - `userId` selector (pick from `users` table and optionally update `users.userType = 'doctor'` and `users.doctorId = doctor.id`)
    - `razorpayAccountId` & `razorpayAccountStatus` (`active` / `pending` / empty)
    - Assign `sessionTypeId` (multi-select CSV from `session_type`)
    - Assign `timeSlotId` (multi-select CSV from `time_slot`, using existing `TimeSlotModel` pattern from `ManageTimeSlotScreen`)
    - Assign Service Areas (`doctor_service_areas` rows linking `doctorId` ↔ `serviceAreaId`)

#### 6. Users & Role Directory
- Search `users` by `name` or `mobileNumber` (`ilike` Supabase query).
- View user details, total bookings count, and change `userType` (`patient` / `doctor` / `admin`) or link `doctorId`.

#### 7. Master Catalog Management (Cities, Areas, Session Types, Time Slots)
Simple list + add/edit dialog/sheet for existing tables:
- **City / State (`city_state`):** `cityStateName`, `description`, `isActive`
- **Service Areas (`area` / `service_areas`):** `areaName`, `description`, `cityStateId`, `orderBy`, `isActive` *(Note: verify in Supabase whether your production booking flow reads `area`—currently `SupabaseController.getServiceAreas` queries `areaTable`, while `getDoctorsForArea` queries `doctor_service_areas`)*
- **Session Types (`session_type`):** `name`, `description`, `duration`, `price`, `mode` (`Home Visit` / `Online`), `orderBy`, `isActive`
- **Time Slots (`time_slot`):** `time`, `orderBy`, `isActive`

#### 8. Ratings & Reviews Overview
- Query bookings where `rating != null` (ordered by `bookingDate` desc).
- Display average rating per doctor + list of patient comments (`ratingComment`), highlighting low ratings (< 4 stars) for quick follow-up.

---

## 4. Crash-Prevention & Regression Verification Checklist

Every item below was verified against the live codebase before implementation:

| # | Risk Found in Current Codebase | Fix / Safeguard |
|---|-------------------------------|-----------------|
| 1 | **`BookingsModel.aDoctor()`, `aPatient()`, `aTimeslot()`, `aSessionType()` crash on empty/bad JSON:** Calling `jsonDecode("")` throws `FormatException` if any legacy or draft booking has empty JSON strings. | Add safe try-catch wrapper helpers (or `safeDoctor()`, `safePatient()`, `safeTimeslot()`, `safeSessionType()`) when rendering Admin lists, cards, and commission tables so one bad row never crashes the screen. |
| 2 | **`BookingHistoryController` singleton state collision:** `BookingHistoryScreen` uses `Get.put(BookingHistoryController())` and `SessionBookingCard` / `BookingDetailScreen` use `Get.find<BookingHistoryController>()` (untagged). Drilling down from Doctor Commissions to `BookingHistoryScreen` for 1 doctor would overwrite the Bookings tab filter. | Keep the single untagged `BookingHistoryController` (so `SessionBookingCard` and `BookingDetailScreen` never fail `Get.find`), pass initial filter parameters when drilling down, and restore/reset `selectedDoctorUserId` when returning from the drill-down route. |
| 3 | **UTC vs IST Date Shift (`toIso8601String().split('T')[0]`):** Converting local `DateTime` to ISO UTC can shift dates by 1 day around midnight IST. | Use `DateFormat('yyyy-MM-dd').format(date)` consistently in `AdminSupabaseController` and admin filters. |
| 4 | **`DateFormat('yyyy-MM-dd').parse(...)` crash in `BookingDetailScreen`:** Throws if `bookingDate` has a timestamp or empty string. | Prefer `DateTime.tryParse` with a safe fallback when checking active/past segments or rendering dates. |
| 5 | **`BookingDetailRoute` blocks Admin on Web Refresh:** Line 52 only allows `booking.userId == myId || booking.doctorId == myId`. | Add `|| isAdminTypeUser(me)` in `BookingDetailRoute._load`. |
| 6 | **Admin treated as Patient in `SessionBookingCard` & `BookingDetailScreen`:** Any non-doctor falls into patient branch (showing `"Call Doctor"` notification, `"Pay now"`, `"Rate"`). | Add `isAdmin` checks alongside `isDoctor` in `BookingHistoryController`, `SessionBookingCard`, and `BookingDetailScreen`. |
| 7 | **`bookings.doctorId` vs `doctor.id` mismatch:** `bookings.doctorId` stores **`doctor.userId`** (`users.id`), whereas `doctor_service_areas.doctorId` stores **`doctor.id`**. | Document and strictly separate `doctor.userId` (used for `bookings` and commissions) vs `doctor.id` (used for `doctor` edits and `doctor_service_areas`). |
| 8 | **Unpaid orders counted in commissions:** `create-razorpay-order` populates `platformFeeAmount` while `paymentStatus == 'created'`. | Strictly filter commission sums to `paymentStatus == 'paid'`. |
| 9 | **`doctorPublicColumns` omits admin fields:** `getActiveDoctors()` omits `percentageSplit`, `isActive`, `razorpayAccountId`, `razorpayAccountStatus`. | `AdminSupabaseController` must query `.select('*')` on `doctorTable` without filtering `isActive`. |
| 10 | **GetX binding on Web deep links:** Opening an admin route directly on web requires controllers to be registered. | Register `AdminSupabaseController` in both `BaseBinding` and `AppBinding` (`fenix: true`) in `lib/base_code/base_binding.dart`. |
| 11 | **Auth module untouched:** `LoginScreen`, `FirebaseAuthController`, and `validateMobile()` must not be modified. | Use 10-digit admin number `9999000001` (`+919999000001`), so existing auth & validation work as-is with zero edits. |
| 12 | **`DoctorModel` missing `isActive` / `razorpayOnboardedAt` fields:** Existing `DoctorModel` in Dart doesn't map `isActive` or `razorpayOnboardedAt` yet (though DB columns exist). | Add `bool? isActive;` and `String? razorpayOnboardedAt;` to `DoctorModel` and regenerate `doctor_model.g.dart` (or update JSON mapping safely with null defaults so existing callers never break). |

---

## 5. Planned File Structure (Clean & Modular)

### Modified Existing Files (Minimal, Targeted Edits)
- `lib/utils/enum.dart` — Add `admin` to `UserType`
- `lib/utils/constants.dart` — Add `ADMIN_MOBILE_LIST` & `isAdminTypeUser(...)`
- `lib/base_code/base_binding.dart` — Register `AdminSupabaseController` with `fenix: true`
- `lib/model/doctor_model.dart` (+ `.g.dart`) — Add optional `bool? isActive` and `String? razorpayOnboardedAt`
- `lib/model/bookings_model.dart` — Add crash-safe `safeDoctor()`, `safePatient()`, `safeTimeslot()`, `safeSessionType()` helpers
- `lib/supabase/supabase_controller.dart` — Extend `getFilteredBookings` with optional `{bool isAdmin = false, int? filterDoctorUserId}`
- `lib/ui/dashboard/dashboard_bottom_navigation_screen.dart` — Switch tabs cleanly when `isAdminTypeUser` is true
- `lib/ui/booking_history/booking_history_controller.dart` — Add `isAdmin`, `selectedDoctorUserId`, `statusSegment`, `allDoctors`, `displayBookings`
- `lib/ui/booking_history/booking_history_screen.dart` — Conditional Admin Doctor dropdown + Active/Past/All chips + optional drill-down constructor params
- `lib/ui/booking_history/session_booking_card.dart` — Admin card header (Doctor + Patient + Fee/Payment) & Admin actions
- `lib/ui/booking_history/booking_detail_route.dart` — Allow `isAdminTypeUser(me)`
- `lib/ui/booking_history/booking_detail_screen.dart` — Admin-safe view & operational actions
- `lib/ui/profile/profile_about_us_screen.dart` — Show `"Admin Profile"` badge when `isAdminTypeUser` is true
- `lib/route/route_module.dart` — Register Admin routes (with `AuthGuard()` + `AdminGuard()` if needed)

### New Files
- `lib/supabase/admin_supabase_controller.dart` — All new admin Supabase queries & commission grouping helpers (direct queries only, zero RPCs)
- `lib/ui/admin/admin_controller.dart` — GetX state for Platform Commission, Doctor-wise Commission, Ops Queue, and Master CRUD
- `lib/ui/admin/admin_dashboard_screen.dart` — Platform Commission (From / To) + KPIs + CSV Export + Ops Alerts
- `lib/ui/admin/admin_doctor_commission_screen.dart` — Doctor-wise Commission (From / To) + tap-to-open `BookingHistoryScreen`
- `lib/ui/admin/admin_management_hub_screen.dart` — Hub linking to Doctors, Users, Master Catalog, Ops Queue, and Ratings
- `lib/ui/admin/admin_doctors_screen.dart` — Doctor list + Create/Edit Doctor + Area/Slot/SessionType assignment
- `lib/ui/admin/admin_users_screen.dart` — User search & role/doctor linking
- `lib/ui/admin/admin_catalog_screen.dart` — City/State, Area, Session Type, and Time Slot management
- `lib/ui/admin/admin_ops_screen.dart` — Stuck payments, missing Meet links, held transfer releases, and ratings overview

---

## 6. Pre-Launch Checklist (Before You Test)

1. **Firebase Console:** Add test phone number (e.g., `+919999000001`) + your chosen 6-digit static OTP under *Authentication → Sign-in method → Phone → Phone numbers for testing*.
2. **Supabase `users` Table:** Insert 1 row for `+919999000001` with `userType = 'admin'` and `name = 'Admin'`.
3. **Verify Doctor Links:** Confirm existing active doctors have valid `doctor.userId` matching `users.id` (required for booking & commission grouping).
4. **Regression Test After Implementation:**
   - Patient login → Book flow → My Bookings → Booking Detail (unchanged).
   - Doctor login → My Bookings → Status update / Release Funds / Manage Time Slots (unchanged).
   - Admin login (`+919999000001` + static OTP) → Platform Commission (From/To) → Doctor-wise Commission (From/To) → Drill-down into `BookingHistoryScreen` → Active vs Past tabs → Booking Detail → Doctor/Master CRUD.
