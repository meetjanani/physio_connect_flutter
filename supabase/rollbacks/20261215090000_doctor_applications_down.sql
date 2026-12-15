-- Undoes supabase/migrations/20261215090000_doctor_applications.sql.
--
-- WARNING: this deletes every doctor application and review note. Doctors
-- already approved keep their users, doctor and area rows, because the
-- migration never changed those tables. Files in Firebase Storage
-- (Doctor_Applications/) are not touched; delete them in the Firebase
-- Console if you want them gone too.

begin;

drop table if exists public.doctor_application_review;
drop table if exists public.doctor_application;

commit;
