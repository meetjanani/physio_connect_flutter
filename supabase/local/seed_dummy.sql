-- Dummy data for the LOCAL Supabase only (config.toml [db.seed]; applied by
-- scripts/local_dev.sh). Never run this against production.
--
-- Everyone here is fictional. Sign in with any number below; the code is
-- never sent by SMS, read it with `scripts/local_dev.sh otp`.
--   Patients : 9000000001 Asha (has bookings), 9000000002 Rohan, 9000000003 Meera (no bookings)
--   Doctors  : 9000000011 Dr. Kavya (Ahmedabad), 9000000012 Dr. Arjun (Ahmedabad / Gandhinagar),
--              9000000013 Dr. Nisha (Rajkot), 9000000014 Dr. Vikram (switched off)
--   Admin    : 9999000001 (ADMIN_MOBILE_LIST in lib/utils/constants.dart)
-- Any other number signs up as a new patient or applies as a doctor.
--
-- Booking dates are relative to today, so `scripts/local_dev.sh reset` always
-- gives fresh upcoming sessions.

BEGIN;

-- --------------------------------------------------------------- catalogue
-- Cities, session types and time slots as on Production (public catalogue).
INSERT INTO public.city_state (id, "cityStateName", description, "isActive") VALUES
  (1, 'Ahmedabad - Gujarat',   'Ahmedabad - Gujarat',   true),
  (2, 'Gandhinagar - Gujarat', 'Gandhinagar - Gujarat', true),
  (3, 'Pune - Maharastra',     'Pune - Maharastra',     false),
  (4, 'Rajkot - Gujrat',       'Rajkot - Gujrat',       true),
  (5, 'Tirupur - Tamil Nadu',  'Tirupur - Tamil Nadu',  true);

INSERT INTO public.session_type (id, name, description, "isActive", "imageUrl", duration, price, "orderBy", mode) VALUES
  (1, 'Physiotherapy Rehabilitation', 'Shoulder pain, cervical pain, Back pain, hip joint pain, Knee pain, Post Surgical rehab, Diabitic neuropathy.rheumatoid and osteoarthritis of joints', true, 'https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/session_type%2F01_physiotherapy_rehabilitation.webp?alt=media&token=ca982c10-8ce1-4a0d-86c5-bce2dcc313de', '45 Mins', 600, 1, 'Home Visit'),
  (2, 'Sports Rehabilitation', 'Specialized therapy for athletes recovering from sports injuries likes Maniscus injuries, muscle pull,tendon ijury,ligament tear,', true, 'https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/session_type%2F02_sports_rehabilitation.webp?alt=media&token=5c0d8d8c-00cc-4987-b98a-f499d48b0dfe', '45 Mins', 600, 2, 'Home Visit'),
  (3, 'Neurological Therapy', 'Therapy focused on neurological conditions like stroke(paralysis) recovery or MS,parkinson ieses,muscular dystrophy,', true, 'https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/session_type%2F03_neurological_therapy.webp?alt=media&token=dae0c34b-c379-4bf5-8821-453cf251089a', '45 Mins', 600, 3, 'Home Visit'),
  (4, 'Geriatric Physiotherapy', 'Gentle therapy designed for elderly patients with age-related conditions , balance issues, walking standing difficulties', true, 'https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/session_type%2F04_geriatric_physiotherapy.webp?alt=media&token=4b7501bf-3fad-4f69-b03c-ad5bffb1008d', '45 Mins', 600, 4, 'Home Visit'),
  (5, 'Pediatric Therapy', 'Specialized therapy for children with developmental or physical challenges.', true, 'https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/session_type%2FGemini_Generated_Image_k05wwlk05wwlk05w.png?alt=media&token=9715921d-5de0-4799-9525-899db17d4655', '45 Mins', 600, 6, 'Home Visit'),
  (6, 'Fitness and Wellness', '#Fat to Fat it and maintain daily strengh and movement', true, 'https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/session_type%2F06_fitness_and_wellness.webp?alt=media&token=dec9a9cc-46c7-4dd6-8b7c-b3b8add36bac', '45 Mins', 600, 5, 'Home Visit'),
  (7, 'General Consultation / Guidance', 'General Consultation / Guidance', true, 'https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/session_type%2F07_general_consultation.webp?alt=media&token=ebb9b3f5-e479-465a-abb3-e40bdafb3599', '45 Mins', 600, 0, 'Home Visit'),
  (8, 'Pelvic Health / Women Health Physiotherapy', 'Pelvic Health / Women Health Physiotherapy', true, 'https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/session_type%2F07_general_consultation.webp?alt=media&token=ebb9b3f5-e479-465a-abb3-e40bdafb3599', '45 Mins', 300, 10, 'Online Session'),
  (9, 'Ergonomic & Posture Assessment', 'Comprehensive workplace and daily posture evaluation via Zoom. Includes desk setup advice, body mechanic corrections, and customized corrective exercises for desk workers.', true, 'https://images.unsplash.com/photo-1576091160399-112ba8d25d1d', '30 Mins', 300, 1, 'Online Session'),
  (10, 'Neck & Upper Back Pain Relief', 'Targeted virtual consultation for cervical spondylosis, tech-neck, trap stiffness, and tension headaches with guided stretching and strengthening routines.', true, 'https://images.unsplash.com/photo-1544367567-0f2fcb009e0b', '30 Mins', 300, 2, 'Online Session'),
  (11, 'Low Back Pain & Sciatica Rehab', 'Virtual movement screening, core stability assessment, and spine-friendly rehabilitation routines designed to alleviate lumbar pain and stiffness.', true, 'https://images.unsplash.com/photo-1518611012118-696072aa579a', '30 Mins', 300, 3, 'Online Session'),
  (12, 'Knee & Joint Mobility Session', 'Functional range of motion assessment and strengthening exercises for patellofemoral pain, early osteoarthritis, and knee stiffness over video call.', true, 'https://images.unsplash.com/photo-1571019613454-1cb2f99b2d8b', '30 Mins', 300, 4, 'Online Session'),
  (13, 'Shoulder & Rotator Cuff Care', 'Guided virtual assessment for frozen shoulder, rotator cuff tendonitis, and impingement. Includes active assisted exercises and mobility progression.', true, 'https://images.unsplash.com/photo-1599447421416-3414500d18a5', '30 Mins', 300, 5, 'Online Session'),
  (14, 'Sports Injury & Return-to-Play Rehab', 'Specialized virtual consult for runners, athletes, and gym-goers to assess movement patterns, load management, muscle imbalances, and safe training return.', true, 'https://images.unsplash.com/photo-1517838277536-f5f99be501cd', '30 Mins', 300, 6, 'Online Session'),
  (15, 'Post-Surgical Follow-up & Progress Review', 'Remote tracking of range of motion, swelling, gait, and exercise progression following orthopedic surgeries (e.g., ACL reconstruction, TKR).', true, 'https://images.unsplash.com/photo-1584515979956-d9f6e5d09982', '30 Mins', 300, 7, 'Online Session'),
  (16, 'Elderly Balance & Fall Prevention', 'Supervised, gentle low-impact balance, coordination, and functional strength exercises tailored for seniors to prevent falls and boost confidence at home.', true, 'https://images.unsplash.com/photo-1581579438747-1dc8d17bbce4', '30 Mins', 300, 8, 'Online Session'),
  (17, 'Pre & Postnatal Mobility & Pelvic Care', 'Physiotherapist-guided breathing mechanics, pelvic floor awareness, safe pregnancy movement, and postpartum core retraining via 1-on-1 video call.', true, 'https://images.unsplash.com/photo-1518611012118-696072aa579a', '30 Mins', 300, 9, 'Online Session'),
  (18, 'Quick Physio Consultation & Triage', 'Short virtual evaluation to assess acute or chronic symptoms, offer immediate pain relief guidance, ice/heat advice, and recommend if in-person care is needed.', true, 'https://images.unsplash.com/photo-1629909613654-28e377c37b09', '30 Mins', 399, 10, 'Online Session');

-- 72 slots, every 15 minutes from 6:00 AM (id 1) to 11:45 PM (id 72).
INSERT INTO public.time_slot (id, "time", "isActive", "orderBy")
SELECT n, to_char(time '06:00' + (n - 1) * interval '15 minutes', 'FMHH12:MI AM'), true, n
FROM generate_series(1, 72) AS n;

-- ------------------------------------------------------------------ people
INSERT INTO public.users (id, "userType", name, "mobileNumber", "guestEmail") VALUES
  (101, 'Patient', 'Asha Patel',       '+919000000001', 'asha.patient@example.com'),
  (102, 'Patient', 'Rohan Shah',       '+919000000002', 'rohan.patient@example.com'),
  (103, 'Patient', 'Meera Joshi',      '+919000000003', NULL),
  (201, 'Doctor',  'Dr. Kavya Desai',  '+919000000011', 'kavya.doctor@example.com'),
  (202, 'Doctor',  'Dr. Arjun Mehta',  '+919000000012', 'arjun.doctor@example.com'),
  (203, 'Doctor',  'Dr. Nisha Rao',    '+919000000013', 'nisha.doctor@example.com'),
  (204, 'Doctor',  'Dr. Vikram Iyer',  '+919000000014', 'vikram.doctor@example.com'),
  (901, 'Admin',   'Local Admin',      '+919999000001', 'admin@example.com');

-- razorpayAccountStatus must be 'active' or create-razorpay-order refuses the
-- doctor. The account ids are made up.
INSERT INTO public.doctor
  (id, name, "isActive", degree, experience, "drRegNumber", biodata, "userId",
   "razorpayAccountId", "razorpayAccountStatus", "percentageSplit", "sessionTypeId", "timeSlotId") VALUES
  (1, 'Dr. Kavya Desai', true, 'BPT, MPT (Ortho)', '8 Years', 'LOCAL-0001',
   'Works with back, neck and knee pain, and rehab after surgery.', 201,
   'acc_LOCALDUMMY0001', 'active', 85, '1,2,4,7,10,11,12,18',
   '13,17,21,25,29,33,41,45,49,53,57'),
  (2, 'Dr. Arjun Mehta', true, 'BPT, MPT (Neuro)', '12 Years', 'LOCAL-0002',
   'Stroke recovery, balance and long-term neurological care.', 202,
   'acc_LOCALDUMMY0002', 'active', 80, '1,3,4,5,7,16,18',
   '5,9,13,17,41,45,49,53'),
  (3, 'Dr. Nisha Rao', true, 'BPT', '4 Years', 'LOCAL-0003',
   'Women''s health, posture and fitness sessions.', 203,
   'acc_LOCALDUMMY0003', 'active', 85, '1,6,7,8,9,17',
   '17,21,25,29,33,37'),
  (4, 'Dr. Vikram Iyer', false, 'BPT', '6 Years', 'LOCAL-0004',
   'Switched off: areas linked to this doctor must stay hidden.', 204,
   'acc_LOCALDUMMY0004', 'active', 85, '1,2', '13,17,21');

UPDATE public.users u SET "doctorId" = d.id, "doctorName" = d.name
FROM public.doctor d WHERE d."userId" = u.id;

-- One doctor per area (area.doctorId = doctor.id).
INSERT INTO public.area (id, "areaName", description, "isActive", "cityStateId", "doctorId", "orderBy") VALUES
  (1,  'Nehrunagar, Paldi',    '3 KM nearby of Nehrunagar',    true,  1, 1, 99),
  (2,  'Science City',         '3 KM nearby of Science City',  true,  1, 2, 98),
  (3,  'Bodakdev / Vastrapur', '3 KM nearby of Bodakdev',      true,  1, 1, 97),
  (4,  'Chandkheda',           'Doctor switched off: hidden',  true,  1, 4, 96),
  (5,  'Maninagar',            'Area switched off: hidden',    false, 1, 1, 95),
  (6,  'Gandhinagar',          'Gandhinagar',                  true,  2, 2, 90),
  (7,  'Kalawad Road',         '3 KM nearby of Kalawad Road',  true,  4, 3, 80),
  (8,  'University Road',      '3 KM nearby of University Road', true, 4, 3, 79),
  (9,  'Kongu Nagar',          'No doctor yet: hidden',        true,  5, NULL, 50);

-- ---------------------------------------------------------------- bookings
-- bookings.doctorId is the doctor's users.id. The *Json columns are the
-- snapshots the app stores with every booking.
INSERT INTO public.bookings
  (id, "userId", "doctorId", "sessionTypeId", "timeSlotId", "bookingDate", "createdAt",
   "bookingStatus", "paymentStatus", price, "doctorAmount", "platformFeeAmount",
   "paymentId", "orderId", "razorpayTransferId", "transferStatus", "paymentVerifiedAt",
   "razorpayRefundId", "paymentFailureReason", "isBulkAppointment", "bulkAppointmentId",
   "doctorNotes", rating, "ratingComment", "meetingUrl", "meetingProvider", "guestEmail",
   address, "latLong", signature,
   "patientJson", "doctorJson", "sessionTypeJson", "timeSlotJson", "areaJson", "cityStateJson")
SELECT
  b.id, b.patient, b.doctor, b.session, b.slot,
  current_date + b.day, now() + (LEAST(b.day, 0) - 2) * interval '1 day',
  b.status, b.payment, st.price,
  CASE WHEN b.payment IN ('paid', 'refunded') THEN round(st.price * d."percentageSplit" / 100.0) END,
  CASE WHEN b.payment IN ('paid', 'refunded') THEN st.price - round(st.price * d."percentageSplit" / 100.0) END,
  CASE WHEN b.payment IN ('paid', 'refunded') THEN 'pay_LOCAL' || b.id ELSE '' END,
  CASE WHEN b.payment IN ('paid', 'refunded') THEN 'order_LOCAL' || coalesce(b.bulk, b.id::text) ELSE '' END,
  CASE WHEN b.payment IN ('paid', 'refunded') THEN 'trf_LOCAL' || b.id ELSE '' END,
  b.transfer,
  CASE WHEN b.payment IN ('paid', 'refunded') THEN (now() + (LEAST(b.day, 0) - 2) * interval '1 day')::text END,
  CASE WHEN b.payment = 'refunded' THEN 'rfnd_LOCAL' || b.id END,
  b.failure, b.bulk IS NOT NULL, b.bulk,
  coalesce(b.notes, ''), b.stars, b.comment,
  CASE WHEN st.mode ILIKE '%online%' AND b.payment = 'paid' THEN 'https://meet.google.com/lookup/local-dummy' END,
  CASE WHEN st.mode ILIKE '%online%' AND b.payment = 'paid' THEN 'pasted' END,
  p."guestEmail",
  CASE WHEN st.mode ILIKE '%online%' THEN '' ELSE '12, Sample Residency, ' || a."areaName" END,
  CASE WHEN st.mode ILIKE '%online%' THEN '' ELSE '23.0225@-@72.5714' END,
  '',
  to_json(p)::text, to_json(d)::text, to_json(st)::text,
  json_build_object('id', ts.id, 'time', ts."time", 'isBooked', false)::text,
  to_json(a)::text, to_json(c)::text
FROM (VALUES
  -- id, patient, doctor, session, slot, area, day, status, payment, transfer, bulk, failure, notes, stars, comment
  -- Upcoming
  (1001, 101, 201,  1, 17, 1,   1, 'confirmed', 'paid',     'on_hold',  NULL, NULL, NULL, NULL::smallint, NULL),
  (1002, 101, 201, 11, 45, 1,   3, 'confirmed', 'paid',     'on_hold',  NULL, NULL, NULL, NULL, NULL),
  (1003, 102, 202,  3, 13, 2,   0, 'confirmed', 'paid',     'on_hold',  NULL, NULL, NULL, NULL, NULL),
  -- One purchase of three sessions
  (1004, 102, 202,  4, 41, 6,   2, 'confirmed', 'paid',     'on_hold',  'bulk-local-1', NULL, NULL, NULL, NULL),
  (1005, 102, 202,  4, 41, 6,   4, 'confirmed', 'paid',     'on_hold',  'bulk-local-1', NULL, NULL, NULL, NULL),
  (1006, 102, 202,  4, 41, 6,   6, 'confirmed', 'paid',     'on_hold',  'bulk-local-1', NULL, NULL, NULL, NULL),
  -- Checkout not finished / failed
  (1007, 101, 202,  1, 49, 2,   5, 'pending',   'pending',  NULL,       NULL, NULL, NULL, NULL, NULL),
  (1008, 102, 203,  6, 21, 7,   5, 'pending',   'failed',   NULL,       NULL, 'Payment cancelled by user', NULL, NULL, NULL),
  -- Past
  (1009, 101, 201,  1, 21, 1,  -3, 'completed', 'paid',     'on_hold',  NULL, NULL, '<p>Knee flexion improved to 110 degrees. Continue quad sets twice a day.</p>', NULL, NULL),
  (1010, 101, 201,  2, 25, 3, -10, 'completed', 'paid',     'released', NULL, NULL, '<p>Ankle strapping removed. Start light jogging.</p>', 5, 'Very clear about the exercises.'),
  (1011, 102, 203,  7, 29, 7, -15, 'completed', 'paid',     'released', NULL, NULL, '<p>Posture advice given.</p>', 4, 'Helpful session.'),
  (1012, 102, 201,  1, 33, 1,  -1, 'confirmed', 'paid',     'on_hold',  NULL, NULL, NULL, NULL, NULL), -- past, never closed by the doctor
  (1013, 101, 202,  1, 45, 2,  -6, 'cancelled', 'paid',     'on_hold',  NULL, NULL, NULL, NULL, NULL),
  (1014, 101, 203,  7, 17, 7, -20, 'refunded',  'refunded', 'on_hold',  NULL, NULL, NULL, NULL, NULL),
  (1015, 102, 202,  3, 17, 2,  -8, 'noShow',    'paid',     'on_hold',  NULL, NULL, NULL, NULL, NULL)
) AS b (id, patient, doctor, session, slot, area, day, status, payment, transfer, bulk, failure, notes, stars, comment)
JOIN public.users p         ON p.id = b.patient
JOIN public.doctor d        ON d."userId" = b.doctor
JOIN public.session_type st ON st.id = b.session
JOIN public.time_slot ts    ON ts.id = b.slot
JOIN public.area a          ON a.id = b.area
JOIN public.city_state c    ON c.id = a."cityStateId";

-- New rows continue after the ids above.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['city_state', 'session_type', 'time_slot', 'users', 'doctor', 'area', 'bookings'] LOOP
    EXECUTE format('SELECT setval(pg_get_serial_sequence(%L, ''id''), (SELECT max(id) FROM public.%I))', 'public.' || t, t);
  END LOOP;
END $$;

COMMIT;
