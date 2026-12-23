const functions = require("firebase-functions");
const {GoogleAuth} = require("google-auth-library");

const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";

/**
 * TEMPORARY, only for app versions up to 2.0.0+13. Newer versions send pushes
 * through the Supabase edge function `send-booking-push` and never hold a
 * Google token. Delete this function once those versions are no longer used.
 *
 * Until then: signed-in users only, and the token can do nothing except send
 * messages.
 */
exports.getFcmToken = functions.https.onCall(async (request) => {
  if (!request.auth || !request.auth.token.phone_number) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in first");
  }
  try {
    const client = await new GoogleAuth({scopes: [FCM_SCOPE]}).getClient();
    const {token} = await client.getAccessToken();
    // Never hand out more than intended: check what Google really issued.
    const info = await client.getTokenInfo(token);
    if (info.scopes.length !== 1 || info.scopes[0] !== FCM_SCOPE) {
      throw new Error(`Token has other scopes: ${info.scopes.join(" ")}`);
    }
    return {
      token,
      expiryTime: Math.floor((info.expiry_date - Date.now()) / 1000),
    };
  } catch (error) {
    console.error("Error generating FCM token:", error);
    throw new functions.https.HttpsError("internal",
        "Failed to generate token");
  }
});
