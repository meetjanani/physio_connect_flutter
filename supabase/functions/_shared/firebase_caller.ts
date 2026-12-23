// Who is calling an edge function.
//
// The app signs in with Firebase, not Supabase Auth, so it sends its Firebase
// ID token in the `x-firebase-token` header. Never trust a user id from the
// request body: take the caller from here.

import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5";

const FIREBASE_PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID")?.trim() ||
  "physio-connect-app";
const FIREBASE_JWKS = createRemoteJWKSet(
  new URL(
    "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
  ),
);

export class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

export interface Caller {
  uid: string;
  phone: string;
}

export async function verifyCaller(token: string | null): Promise<Caller> {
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
export function authEmulatorHost(): string | null {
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

export function serviceClient(): SupabaseClient {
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
export function phoneVariants(phone: string): string[] {
  const digits = phone.replace(/\D/g, "");
  const local = digits.length > 10 ? digits.slice(-10) : digits;
  return [...new Set([phone, `+91${local}`, local])];
}

export async function isAdmin(db: SupabaseClient, caller: Caller): Promise<boolean> {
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
