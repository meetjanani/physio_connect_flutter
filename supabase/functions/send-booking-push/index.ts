// Sends a push notification about one booking to its patient or doctor.
//
// The app never sees a device token or a Google access token: it names the
// booking and the side to notify, and this function does the rest.
//   - The caller comes from the Firebase ID token (`x-firebase-token`).
//   - Only the booking's patient, its doctor or an admin may send, and only to
//     that same patient or doctor.
//
// Body: { "bookingId": 12, "to": "patient" | "doctor", "title": "...", "body": "..." }
// Reply: { "success": true, "devices": 2, "sent": 2 }
//
// Secret: FCM_SERVICE_ACCOUNT_JSON, the key of a Google service account whose
// only role is "Firebase Cloud Messaging API Admin".

import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5";
import {
  authEmulatorHost,
  HttpError,
  isAdmin,
  phoneVariants,
  serviceClient,
  verifyCaller,
} from "../_shared/firebase_caller.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-firebase-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SITE_ORIGIN = "https://physio-connect-app.web.app";
/** Page a tap opens. */
const LINK = "/booking-history";
/** Same id as PushNotificationService.androidChannelId in the app. */
const ANDROID_CHANNEL_ID = "physio_connect_alerts";
const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
const TOKEN_URL = "https://oauth2.googleapis.com/token";

const MAX_TITLE = 100;
const MAX_BODY = 500;
const MAX_DEVICES = 10;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  try {
    if (req.method !== "POST") throw new HttpError(405, "Method not allowed");

    const caller = await verifyCaller(req.headers.get("x-firebase-token"));
    const input = await req.json().catch(() => null) ?? {};
    const bookingId = Number(input.bookingId);
    const to = input.to;
    const title = String(input.title ?? "").trim().slice(0, MAX_TITLE);
    const body = String(input.body ?? "").trim().slice(0, MAX_BODY);
    if (!Number.isSafeInteger(bookingId) || bookingId <= 0) {
      throw new HttpError(400, "bookingId is required");
    }
    if (to !== "patient" && to !== "doctor") {
      throw new HttpError(400, 'to must be "patient" or "doctor"');
    }
    if (!title || !body) {
      throw new HttpError(400, "title and body are required");
    }

    const db = serviceClient();
    const { data: booking, error } = await db
      .from("bookings")
      .select('id, "userId", "doctorId"')
      .eq("id", bookingId)
      .maybeSingle();
    if (error) throw error;
    // Same answer for "no such booking" and "not yours", so ids can't be probed.
    if (!booking || !(await maySend(db, caller, booking))) {
      throw new HttpError(403, "You can't send notifications for this booking");
    }

    const recipient = Number(to === "patient" ? booking.userId : booking.doctorId);
    const tokens = recipient > 0 ? await deviceTokens(db, recipient) : [];

    if (authEmulatorHost()) {
      // Local development: never reach real devices.
      console.log(`Local run, push not sent to user ${recipient}: ${title} / ${body}`);
      return json({ success: true, devices: tokens.length, sent: 0, local: true });
    }
    if (tokens.length === 0) return json({ success: true, devices: 0, sent: 0 });

    const { accessToken, projectId } = await fcmAccess();
    const results = await Promise.all(
      tokens.map((token) => send(accessToken, projectId, token, title, body)),
    );
    await Promise.all(
      tokens
        .filter((_, i) => results[i] === "invalid")
        .map((token) => forgetToken(db, token)),
    );
    const sent = results.filter((r) => r === "sent").length;
    return json({ success: true, devices: tokens.length, sent });
  } catch (error) {
    if (error instanceof HttpError) {
      return json({ error: error.message }, error.status);
    }
    console.error("send-booking-push failed", error);
    return json({ error: "Internal server error" }, 500);
  }
});

async function maySend(
  db: SupabaseClient,
  caller: { uid: string; phone: string },
  booking: { userId: number | null; doctorId: number | null },
): Promise<boolean> {
  const { data, error } = await db
    .from("users")
    .select("id")
    .in("mobileNumber", phoneVariants(caller.phone));
  if (error) throw error;
  const ids = (data ?? []).map((u) => Number(u.id));
  // bookings.doctorId holds the doctor's users.id.
  return ids.includes(Number(booking.userId)) ||
    ids.includes(Number(booking.doctorId)) ||
    await isAdmin(db, caller);
}

/** Every device of a user, newest first, plus the older single-token column. */
async function deviceTokens(db: SupabaseClient, userId: number): Promise<string[]> {
  const [devices, user] = await Promise.all([
    db.from("user_push_tokens").select("token").eq("userId", userId)
      .order("updatedAt", { ascending: false }).limit(MAX_DEVICES),
    db.from("users").select('"firebaseToken"').eq("id", userId).maybeSingle(),
  ]);
  if (devices.error) throw devices.error;
  if (user.error) throw user.error;
  const all = [
    ...(devices.data ?? []).map((row) => row.token),
    user.data?.firebaseToken,
  ].map((t) => String(t ?? "").trim());
  return [...new Set(all)].filter((t) => t && t !== "null");
}

/** The app was uninstalled or permission withdrawn: stop using the token. */
async function forgetToken(db: SupabaseClient, token: string) {
  const [devices, users] = await Promise.all([
    db.from("user_push_tokens").delete().eq("token", token),
    db.from("users").update({ firebaseToken: null }).eq("firebaseToken", token),
  ]);
  const error = devices.error ?? users.error;
  if (error) console.error("Could not remove an old push token", error.message);
}

let cached: { accessToken: string; projectId: string; expires: number } | null =
  null;

/** Short-lived Google access token that can only send messages. */
async function fcmAccess() {
  if (cached && cached.expires > Date.now()) return cached;
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON")?.trim();
  if (!raw) throw new Error("FCM_SERVICE_ACCOUNT_JSON is not set");
  const account = JSON.parse(raw);
  const assertion = await new SignJWT({ scope: FCM_SCOPE })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(account.client_email)
    .setAudience(TOKEN_URL)
    .setIssuedAt()
    .setExpirationTime("1h")
    .sign(await importPKCS8(account.private_key, "RS256"));
  const res = await fetch(TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || !data.access_token) {
    throw new Error(`Google token request failed: ${res.status} ${data.error ?? ""}`);
  }
  cached = {
    accessToken: data.access_token,
    projectId: account.project_id,
    // Renew 5 minutes early.
    expires: Date.now() + (Number(data.expires_in ?? 3600) - 300) * 1000,
  };
  return cached;
}

/**
 * One message works for the Android app, Android browsers and iPhone Home
 * Screen web apps.
 */
async function send(
  accessToken: string,
  projectId: string,
  token: string,
  title: string,
  body: string,
): Promise<"sent" | "invalid" | "failed"> {
  try {
    const res = await fetch(
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${accessToken}`,
        },
        body: JSON.stringify({
          message: {
            token,
            notification: { title, body },
            data: { screen: "booking", title, body, link: LINK },
            // Deliver at once, even in Doze, as a heads-up alert.
            android: {
              priority: "HIGH",
              ttl: "86400s",
              notification: {
                channel_id: ANDROID_CHANNEL_ID,
                icon: "ic_stat_notification",
                color: "#0EA5E9",
                sound: "default",
                default_vibrate_timings: true,
                notification_priority: "PRIORITY_HIGH",
              },
            },
            apns: {
              headers: { "apns-priority": "10", "apns-push-type": "alert" },
              payload: { aps: { sound: "default" } },
            },
            webpush: {
              headers: { Urgency: "high", TTL: "86400" },
              notification: {
                icon: `${SITE_ORIGIN}/icons/Icon-192.png`,
                badge: `${SITE_ORIGIN}/icons/Icon-192.png`,
              },
              fcm_options: { link: `${SITE_ORIGIN}${LINK}` },
            },
          },
        }),
      },
    );
    if (res.ok) {
      await res.body?.cancel();
      return "sent";
    }
    const text = await res.text();
    console.error(`FCM send failed: ${res.status} ${text.slice(0, 300)}`);
    const invalid = res.status === 404 || text.includes("UNREGISTERED") ||
      (res.status === 400 && text.includes("registration token"));
    return invalid ? "invalid" : "failed";
  } catch (error) {
    console.error("FCM send failed", error);
    return "failed";
  }
}

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
