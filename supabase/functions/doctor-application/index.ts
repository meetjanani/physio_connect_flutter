// Doctor applications: the only way the app reads or writes the
// doctor_application tables (they have no row level security policies).
//
// Every call carries the caller's Firebase ID token in the
// `x-firebase-token` header. The function checks it against Google's keys,
// takes the verified phone number from it, and decides what the caller may
// do:
//   - applicant actions work on the caller's own open application only;
//   - admin actions need a users row with userType "Admin" for that phone
//     number, or the number in the ADMIN_MOBILE_LIST secret
//     (comma separated, e.g. "+919999000001,+919876543210").
//
// Body: { "action": "...", ...fields }. See the switch below.
//
// Optional secrets for emails (the same ones send-email uses):
// GOOGLE_CALENDAR_CLIENT_ID, GOOGLE_CALENDAR_CLIENT_SECRET,
// GOOGLE_CALENDAR_REFRESH_TOKEN (with gmail.send), PHYSIOCONNECT_EMAIL.

import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-firebase-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const FIREBASE_PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID")?.trim() ||
  "physio-connect-app";
const FIREBASE_JWKS = createRemoteJWKSet(
  new URL(
    "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
  ),
);

const TABLE = "doctor_application";
const REVIEW_TABLE = "doctor_application_review";

/** Statuses in which the applicant may edit. */
const EDITABLE = ["draft", "changes_requested"];
/** Statuses waiting for an admin. */
const WAITING = ["submitted", "resubmitted"];

/**
 * Review keys and the columns each one covers. The doctor may change a
 * column while changes are requested only when its key is marked
 * "needs_change".
 */
const FIELD_COLUMNS: Record<string, string[]> = {
  name: ["name"],
  email: ["email"],
  qualification: ["qualification"],
  experience: ["experience"],
  regNumber: ["regNumber"],
  about: ["about"],
  sessionTypeIds: ["sessionTypeIds"],
  suggestedPrice: ["suggestedPrice"],
  city: ["cityStateId", "cityName"],
  pincode: ["pincode"],
  areas: ["areas"],
  photo: ["photoPath"],
  bankDoc: ["bankDocPath"],
  aadhaar: ["aadhaarFrontPath", "aadhaarBackPath"],
};

/** Firebase Storage folder for application files (one subfolder per uid). */
const STORAGE_FOLDER = "Doctor_Applications";
const FILE_COLUMNS = [
  "photoPath",
  "bankDocPath",
  "aadhaarFrontPath",
  "aadhaarBackPath",
];

/** Text fields an admin may correct directly ("Fixed by admin"). */
const ADMIN_EDITABLE = [
  "name",
  "email",
  "qualification",
  "experience",
  "regNumber",
  "about",
  "cityName",
  "pincode",
];

const TEXT_LIMITS: Record<string, number> = {
  name: 120,
  email: 160,
  qualification: 200,
  experience: 60,
  regNumber: 80,
  about: 1500,
  cityName: 80,
  pincode: 6,
  photoPath: 300,
  bankDocPath: 300,
  aadhaarFrontPath: 300,
  aadhaarBackPath: 300,
};

class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  try {
    if (req.method !== "POST") throw new HttpError(405, "Method not allowed");

    const caller = await verifyCaller(req.headers.get("x-firebase-token"));
    const body = await req.json().catch(() => ({}));
    const action = String(body.action ?? "");

    const db = serviceClient();

    switch (action) {
      // ---- Applicant ----------------------------------------------------
      case "mine":
        return json({ application: await openApplication(db, caller) ?? null });
      case "save":
        return json({ application: await save(db, caller, body.fields ?? {}) });
      case "submit":
        return json({ application: await submit(db, caller) });

      // ---- Admin --------------------------------------------------------
      case "admin_list":
        await requireAdmin(db, caller);
        return json({ applications: await adminList(db, body.statuses) });
      case "admin_get":
        await requireAdmin(db, caller);
        return json(await adminGet(db, Number(body.id)));
      case "admin_review":
        await requireAdmin(db, caller);
        return json({ application: await adminReview(db, caller, body) });
      case "admin_mark_approved":
        await requireAdmin(db, caller);
        return json({ application: await adminMarkApproved(db, caller, body) });

      default:
        throw new HttpError(400, "Unknown action");
    }
  } catch (error) {
    if (error instanceof HttpError) {
      return json({ error: error.message }, error.status);
    }
    console.error("doctor-application failed", error);
    return json({ error: "Internal server error" }, 500);
  }
});

// ---------------------------------------------------------------------------
// Auth
// ---------------------------------------------------------------------------

interface Caller {
  uid: string;
  phone: string;
}

async function verifyCaller(token: string | null): Promise<Caller> {
  if (!token) throw new HttpError(401, "Sign in with your mobile number first");
  const emulator = authEmulatorHost();
  if (emulator) return await verifyEmulatorCaller(emulator, token);
  try {
    const { payload } = await jwtVerify(token, FIREBASE_JWKS, {
      issuer: `https://securetoken.google.com/${FIREBASE_PROJECT_ID}`,
      audience: FIREBASE_PROJECT_ID,
    });
    const uid = String(payload.sub ?? "");
    const phone = String(payload.phone_number ?? "").replaceAll(" ", "");
    if (!uid || !phone) {
      throw new HttpError(401, "This login has no verified mobile number");
    }
    return { uid, phone };
  } catch (error) {
    if (error instanceof HttpError) throw error;
    throw new HttpError(401, "Your login has expired. Verify your number again.");
  }
}

/**
 * host:port of the Firebase Auth emulator in local development
 * (scripts/local_dev.sh sets it), else null. Ignored on a hosted project,
 * whose SUPABASE_URL is always https: emulator tokens are unsigned.
 */
function authEmulatorHost(): string | null {
  const host = Deno.env.get("FIREBASE_AUTH_EMULATOR_HOST")?.trim();
  if (!host) return null;
  return (Deno.env.get("SUPABASE_URL") ?? "https:").startsWith("https:")
    ? null
    : host;
}

/** Local development only: the emulator itself says who the token is for. */
async function verifyEmulatorCaller(
  host: string,
  token: string,
): Promise<Caller> {
  const res = await fetch(
    `http://${host}/identitytoolkit.googleapis.com/v1/accounts:lookup?key=local-dev`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ idToken: token }),
    },
  );
  const user = (await res.json().catch(() => null))?.users?.[0];
  if (!res.ok || !user?.localId) {
    throw new HttpError(401, "Your login has expired. Verify your number again.");
  }
  if (!user.phoneNumber) {
    throw new HttpError(401, "This login has no verified mobile number");
  }
  return { uid: String(user.localId), phone: String(user.phoneNumber) };
}

function serviceClient(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL")!;
  // Same lookup the other functions use, with the older env name as a
  // fallback.
  let key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (secretKeys) {
    try {
      key = JSON.parse(secretKeys)["default"] ?? key;
    } catch (_) {
      // keep the fallback
    }
  }
  return createClient(url, key, { auth: { persistSession: false } });
}

/** "+919876543210" and "9876543210": the two ways users.mobileNumber is stored. */
function phoneVariants(phone: string): string[] {
  const digits = phone.replace(/\D/g, "");
  const local = digits.length > 10 ? digits.slice(-10) : digits;
  return [...new Set([phone, `+91${local}`, local])];
}

async function isAdmin(db: SupabaseClient, caller: Caller): Promise<boolean> {
  const list = (Deno.env.get("ADMIN_MOBILE_LIST") ?? "")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
  if (list.includes(caller.phone)) return true;
  const { data, error } = await db
    .from("users")
    .select('id, "userType"')
    .in("mobileNumber", phoneVariants(caller.phone));
  if (error) throw error;
  return (data ?? []).some(
    (u) => String(u.userType ?? "").trim().toLowerCase() === "admin",
  );
}

async function requireAdmin(db: SupabaseClient, caller: Caller) {
  if (!(await isAdmin(db, caller))) {
    throw new HttpError(403, "Only admins can do this");
  }
}

// ---------------------------------------------------------------------------
// Applicant
// ---------------------------------------------------------------------------

/**
 * The caller's open application, or else their latest decided one (so a
 * doctor can still see "approved" or "rejected").
 */
async function openApplication(db: SupabaseClient, caller: Caller) {
  const { data, error } = await db
    .from(TABLE)
    .select("*")
    .eq("mobileNumber", caller.phone)
    .order("createdAt", { ascending: false })
    .limit(5);
  if (error) throw error;
  const rows = data ?? [];
  return rows.find((r) => !["approved", "rejected"].includes(r.status)) ??
    rows[0];
}

async function save(
  db: SupabaseClient,
  caller: Caller,
  fields: Record<string, unknown>,
) {
  let app = await openApplication(db, caller);
  if (app && ["approved", "rejected"].includes(app.status)) {
    // Approved doctors are done; a rejected doctor starts a new application.
    if (app.status === "approved") {
      throw new HttpError(409, "Your application is already approved");
    }
    app = undefined;
  }
  if (app && !EDITABLE.includes(app.status)) {
    throw new HttpError(409, "Your application is with our team for review");
  }

  const allowed = app?.status === "changes_requested"
    ? columnsNeedingChange(app.fieldReview)
    : Object.values(FIELD_COLUMNS).flat().concat(["agreedPlatformFee"]);
  const values = cleanFields(fields, new Set(allowed));
  // Files must be the caller's own uploads, so nobody can point their
  // application at someone else's document.
  const ownFolder = `${STORAGE_FOLDER}/${caller.uid}/`;
  for (const key of FILE_COLUMNS) {
    const path = values[key];
    if (typeof path === "string" && path && !path.startsWith(ownFolder)) {
      throw new HttpError(400, "That file was not uploaded by you");
    }
  }
  if ("agreedPlatformFee" in values) {
    values.agreedAt = values.agreedPlatformFee ? new Date().toISOString() : null;
  }

  if (!app) {
    const { data, error } = await db
      .from(TABLE)
      .insert({
        ...values,
        mobileNumber: caller.phone,
        firebaseUid: caller.uid,
        status: "draft",
      })
      .select("*")
      .single();
    if (error) throw error;
    return data;
  }
  const { data, error } = await db
    .from(TABLE)
    .update({ ...values, updatedAt: new Date().toISOString() })
    .eq("id", app.id)
    .eq("status", app.status)
    .select("*")
    .single();
  if (error) throw error;
  return data;
}

async function submit(db: SupabaseClient, caller: Caller) {
  const app = await openApplication(db, caller);
  if (!app || !EDITABLE.includes(app.status)) {
    throw new HttpError(409, "There is nothing to submit");
  }
  const missing = missingRequired(app);
  if (missing.length > 0) {
    throw new HttpError(422, `Please fill in: ${missing.join(", ")}`);
  }
  const resubmit = app.status === "changes_requested";
  const now = new Date().toISOString();
  const { data, error } = await db
    .from(TABLE)
    .update({
      status: resubmit ? "resubmitted" : "submitted",
      round: (app.round ?? 0) + 1,
      submittedAt: now,
      updatedAt: now,
    })
    .eq("id", app.id)
    .eq("status", app.status)
    .select("*")
    .single();
  if (error) throw error;

  await sendEmail(
    Deno.env.get("PHYSIOCONNECT_EMAIL")?.trim() || "physioconnect.app@gmail.com",
    `Doctor application ${resubmit ? "resubmitted" : "received"}: ${data.name}`,
    `<p>${escapeHtml(data.name)} (${escapeHtml(data.cityName)}) ${
      resubmit ? "sent their application back with changes" : "applied to join"
    }.</p><p>Open Admin &gt; Doctor applications in the PhysioConnect app to review it.</p>`,
  );
  return data;
}

function missingRequired(app: Record<string, any>): string[] {
  const missing: string[] = [];
  const need = (ok: boolean, label: string) => {
    if (!ok) missing.push(label);
  };
  need(Boolean(app.name?.trim()), "name");
  need(/^\S+@\S+\.\S+$/.test(app.email ?? ""), "email");
  need(Boolean(app.qualification?.trim()), "qualification");
  need(Boolean(app.experience?.trim()), "experience");
  need(Boolean(app.regNumber?.trim()), "registration number");
  need(Boolean(app.about?.trim()), "about you");
  need((app.sessionTypeIds ?? []).length > 0, "specialties");
  need(Number(app.suggestedPrice) > 0, "suggested price");
  need(Boolean(app.cityName?.trim()), "city");
  need(/^\d{6}$/.test(app.pincode ?? ""), "pincode");
  need(Array.isArray(app.areas) && app.areas.length > 0, "at least one area");
  need(Boolean(app.photoPath), "profile photo");
  need(Boolean(app.bankDocPath), "passbook or cancelled cheque");
  need(Boolean(app.aadhaarFrontPath && app.aadhaarBackPath), "Aadhaar front and back");
  need(app.agreedPlatformFee === true, "agreement to the 20% platform fee");
  return missing;
}

function columnsNeedingChange(fieldReview: unknown): string[] {
  const review = (fieldReview ?? {}) as Record<string, { mark?: string }>;
  return Object.entries(FIELD_COLUMNS)
    .filter(([key]) => review[key]?.mark === "needs_change")
    .flatMap(([, columns]) => columns);
}

/** Keeps only [allowed] columns, with types and lengths checked. */
function cleanFields(
  fields: Record<string, unknown>,
  allowed: Set<string>,
): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [key, raw] of Object.entries(fields)) {
    if (!allowed.has(key)) continue;
    if (key in TEXT_LIMITS) {
      out[key] = String(raw ?? "").trim().slice(0, TEXT_LIMITS[key]);
    } else if (key === "sessionTypeIds") {
      out[key] = Array.isArray(raw)
        ? [...new Set(raw.map(Number).filter((n) => Number.isInteger(n) && n > 0))]
          .slice(0, 20)
        : [];
    } else if (key === "suggestedPrice") {
      const n = Math.round(Number(raw));
      out[key] = Number.isFinite(n) && n > 0 && n < 100000 ? n : null;
    } else if (key === "cityStateId") {
      const n = Number(raw);
      out[key] = Number.isInteger(n) && n > 0 ? n : null;
    } else if (key === "areas") {
      out[key] = Array.isArray(raw)
        ? raw.slice(0, 10).map((a: any) => {
          const areaId = Number(a?.areaId);
          return {
            ...(Number.isInteger(areaId) && areaId > 0 ? { areaId } : {}),
            name: String(a?.name ?? "").trim().slice(0, 80),
          };
        }).filter((a) => a.name)
        : [];
    } else if (key === "agreedPlatformFee") {
      out[key] = raw === true;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Admin
// ---------------------------------------------------------------------------

async function adminList(db: SupabaseClient, statuses: unknown) {
  const wanted = Array.isArray(statuses) && statuses.length > 0
    ? statuses.map(String)
    : WAITING;
  const { data, error } = await db
    .from(TABLE)
    .select(
      'id, status, round, name, "cityName", "sessionTypeIds", "mobileNumber", "submittedAt", "decidedAt", "updatedAt"',
    )
    .in("status", wanted)
    .order("submittedAt", { ascending: true, nullsFirst: false })
    .limit(200);
  if (error) throw error;
  return data ?? [];
}

async function adminGet(db: SupabaseClient, id: number) {
  if (!Number.isInteger(id)) throw new HttpError(400, "id is required");
  const { data: application, error } = await db
    .from(TABLE)
    .select("*")
    .eq("id", id)
    .maybeSingle();
  if (error) throw error;
  if (!application) throw new HttpError(404, "Application not found");
  const { data: reviews, error: reviewError } = await db
    .from(REVIEW_TABLE)
    .select("*")
    .eq("applicationId", id)
    .order("createdAt", { ascending: true });
  if (reviewError) throw reviewError;
  // Users already on this phone number (a patient account the doctor made
  // earlier, for example). Approval reuses that row instead of a new one.
  const { data: users } = await db
    .from("users")
    .select('id, name, "mobileNumber", "userType", "doctorId"')
    .in("mobileNumber", phoneVariants(application.mobileNumber));
  return { application, reviews: reviews ?? [], users: users ?? [] };
}

async function adminReview(
  db: SupabaseClient,
  caller: Caller,
  body: Record<string, any>,
) {
  const id = Number(body.id);
  const decision = String(body.decision ?? "");
  if (!["sent_back", "rejected"].includes(decision)) {
    throw new HttpError(400, "decision must be sent_back or rejected");
  }
  const { data: app, error } = await db
    .from(TABLE)
    .select("*")
    .eq("id", id)
    .maybeSingle();
  if (error) throw error;
  if (!app) throw new HttpError(404, "Application not found");
  if (!WAITING.includes(app.status)) {
    throw new HttpError(409, "This application is not waiting for review");
  }

  const fieldReview = cleanFieldReview(body.fieldReview);
  const needsChange = Object.values(fieldReview).some(
    (r) => r.mark === "needs_change",
  );
  if (decision === "sent_back" && !needsChange) {
    throw new HttpError(422, "Mark at least one field as Needs change");
  }
  const rejectReason = String(body.rejectReason ?? "").trim().slice(0, 1000);
  if (decision === "rejected" && !rejectReason) {
    throw new HttpError(422, "Give the doctor a reason");
  }
  const overallNote = String(body.overallNote ?? "").trim().slice(0, 1000);

  const { values: edits, record: editRecord } = adminEdits(app, body.adminEdits);
  const now = new Date().toISOString();
  const { data: updated, error: updateError } = await db
    .from(TABLE)
    .update({
      ...edits,
      status: decision === "sent_back" ? "changes_requested" : "rejected",
      fieldReview,
      overallNote,
      rejectReason: decision === "rejected" ? rejectReason : "",
      decidedAt: now,
      decidedByMobile: caller.phone,
      updatedAt: now,
    })
    .eq("id", id)
    .eq("status", app.status)
    .select("*")
    .single();
  if (updateError) throw updateError;

  await logReview(db, updated, caller, decision, fieldReview, editRecord, overallNote, rejectReason);

  if (decision === "sent_back") {
    const count = Object.values(fieldReview).filter(
      (r) => r.mark === "needs_change",
    ).length;
    await sendEmail(
      updated.email,
      "PhysioConnect: a few changes to your application",
      `<p>Hello ${escapeHtml(updated.name)},</p><p>Thank you for applying to PhysioConnect. Our team reviewed your application and needs ${count} ${count === 1 ? "change" : "changes"} before we can approve it.</p><p>Open the PhysioConnect app, tap <strong>Apply as a physiotherapist</strong> on the login screen and verify your number to see our notes.</p><p>PhysioConnect</p>`,
    );
  } else {
    await sendEmail(
      updated.email,
      "PhysioConnect: update on your application",
      `<p>Hello ${escapeHtml(updated.name)},</p><p>Thank you for applying to PhysioConnect. We are not able to approve your application at this time.</p><p>${escapeHtml(rejectReason)}</p><p>You are welcome to apply again from the app.</p><p>PhysioConnect</p>`,
    );
  }
  return updated;
}

/**
 * Called by the admin app after the onboarding steps succeeded. Stores the
 * users and doctor rows and closes the application as approved.
 */
async function adminMarkApproved(
  db: SupabaseClient,
  caller: Caller,
  body: Record<string, any>,
) {
  const id = Number(body.id);
  const doctorId = Number(body.doctorId);
  const userId = Number(body.userId);
  if (!Number.isInteger(doctorId) || doctorId <= 0) {
    throw new HttpError(400, "doctorId is required");
  }
  const { data: app, error } = await db
    .from(TABLE)
    .select("*")
    .eq("id", id)
    .maybeSingle();
  if (error) throw error;
  if (!app) throw new HttpError(404, "Application not found");
  if (!WAITING.includes(app.status)) {
    throw new HttpError(409, "This application is not waiting for review");
  }
  // The doctor row must exist; the admin app created or updated it.
  const { data: doctor } = await db
    .from("doctor")
    .select("id")
    .eq("id", doctorId)
    .maybeSingle();
  if (!doctor) throw new HttpError(422, "That doctor profile does not exist");

  const fieldReview = cleanFieldReview(body.fieldReview);
  const { values: edits, record: editRecord } = adminEdits(app, body.adminEdits);
  const now = new Date().toISOString();
  const { data: updated, error: updateError } = await db
    .from(TABLE)
    .update({
      ...edits,
      status: "approved",
      fieldReview,
      overallNote: String(body.overallNote ?? "").trim().slice(0, 1000),
      doctorId,
      userId: Number.isInteger(userId) && userId > 0 ? userId : null,
      decidedAt: now,
      decidedByMobile: caller.phone,
      updatedAt: now,
    })
    .eq("id", id)
    .eq("status", app.status)
    .select("*")
    .single();
  if (updateError) throw updateError;

  await logReview(db, updated, caller, "approved", fieldReview, editRecord, updated.overallNote, "");

  await sendEmail(
    updated.email,
    "Welcome to PhysioConnect: you're live",
    `<p>Hello ${escapeHtml(updated.name)},</p><p>Your PhysioConnect profile is approved and patients in your areas can now book you.</p><p>Sign in to the PhysioConnect app with ${escapeHtml(updated.mobileNumber)} to see your appointments and set your time slots.</p><p>PhysioConnect</p>`,
  );
  return updated;
}

function cleanFieldReview(raw: unknown) {
  const out: Record<string, { mark: string; note?: string }> = {};
  if (!raw || typeof raw !== "object") return out;
  for (const [key, value] of Object.entries(raw as Record<string, any>)) {
    if (!(key in FIELD_COLUMNS)) continue;
    const mark = String(value?.mark ?? "");
    if (!["ok", "needs_change", "fixed"].includes(mark)) continue;
    const note = String(value?.note ?? "").trim().slice(0, 500);
    out[key] = note ? { mark, note } : { mark };
  }
  return out;
}

function adminEdits(app: Record<string, any>, raw: unknown) {
  const values: Record<string, unknown> = {};
  const record: Record<string, { old: unknown; new: unknown }> = {};
  if (!raw || typeof raw !== "object") return { values, record };
  const cleaned = cleanFields(
    raw as Record<string, unknown>,
    new Set(ADMIN_EDITABLE),
  );
  for (const [key, value] of Object.entries(cleaned)) {
    if (app[key] === value) continue;
    values[key] = value;
    record[key] = { old: app[key], new: value };
  }
  return { values, record };
}

async function logReview(
  db: SupabaseClient,
  app: Record<string, any>,
  caller: Caller,
  decision: string,
  fieldReview: Record<string, unknown>,
  adminEditRecord: Record<string, unknown>,
  overallNote: string,
  rejectReason: string,
) {
  const { error } = await db.from(REVIEW_TABLE).insert({
    applicationId: app.id,
    round: app.round,
    decision,
    reviewerMobile: caller.phone,
    fieldReview,
    adminEdits: adminEditRecord,
    overallNote,
    rejectReason,
  });
  if (error) console.error("Could not log the review", error);
}

// ---------------------------------------------------------------------------
// Email (best effort: a missing secret or Gmail error never fails the call)
// ---------------------------------------------------------------------------

async function sendEmail(to: string, subject: string, html: string) {
  try {
    if (!/^\S+@\S+\.\S+$/.test(to ?? "")) return;
    const token = await googleAccessToken();
    if (!token) return;
    const mime = [
      `To: ${to}`,
      "From: me",
      `Subject: ${encodeSubject(subject)}`,
      "MIME-Version: 1.0",
      "Content-Type: text/html; charset=UTF-8",
      "",
      `<!DOCTYPE html><html><body style="font-family: Arial, sans-serif; color: #202124; line-height: 1.5;">${html}</body></html>`,
    ].join("\r\n");
    const res = await fetch(
      "https://gmail.googleapis.com/gmail/v1/users/me/messages/send",
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ raw: toBase64Url(mime) }),
        signal: AbortSignal.timeout(15000),
      },
    );
    if (!res.ok) console.error("Gmail send failed", res.status, await res.text());
  } catch (error) {
    console.error("Email failed", error);
  }
}

async function googleAccessToken() {
  const clientId = Deno.env.get("GOOGLE_CALENDAR_CLIENT_ID")?.trim();
  const clientSecret = Deno.env.get("GOOGLE_CALENDAR_CLIENT_SECRET")?.trim();
  const refreshToken = Deno.env.get("GOOGLE_CALENDAR_REFRESH_TOKEN")?.trim();
  if (!clientId || !clientSecret || !refreshToken) return null;
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: clientId,
      client_secret: clientSecret,
      refresh_token: refreshToken,
      grant_type: "refresh_token",
    }),
    signal: AbortSignal.timeout(10000),
  });
  const body = await res.json();
  const token = String(body.access_token ?? "").trim();
  return res.ok && token ? token : null;
}

function escapeHtml(value: unknown) {
  return String(value ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function encodeSubject(subject: string) {
  const bytes = new TextEncoder().encode(subject);
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return `=?UTF-8?B?${btoa(binary)}?=`;
}

function toBase64Url(raw: string) {
  const bytes = new TextEncoder().encode(raw);
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
