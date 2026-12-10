import { createClient } from "npm:@supabase/supabase-js@2.119.2";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";

const firebaseProjectId = Deno.env.get("FIREBASE_PROJECT_ID")!;
const firebaseKeys = createRemoteJWKSet(
  new URL("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com"),
);
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const bearer = request.headers.get("Authorization")?.match(/^Bearer\s+(.+)$/i)?.[1];
  if (!bearer || !firebaseProjectId) return json({ error: "unauthorized" }, 401);

  let uid: string;
  try {
    const { payload } = await jwtVerify(bearer, firebaseKeys, {
      audience: firebaseProjectId,
      issuer: `https://securetoken.google.com/${firebaseProjectId}`,
    });
    if (typeof payload.sub !== "string" || payload.sub.length === 0) {
      return json({ error: "invalid_firebase_user" }, 401);
    }
    uid = payload.sub;
  } catch {
    return json({ error: "invalid_firebase_token" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const secretKeysJson = Deno.env.get("SUPABASE_SECRET_KEYS");
  let serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (secretKeysJson) {
    try {
      const secretKeys = JSON.parse(secretKeysJson) as Record<string, string>;
      serviceKey = secretKeys.default ?? serviceKey;
    } catch {
      return json({ error: "storage_not_configured" }, 500);
    }
  }
  if (!supabaseUrl || !serviceKey) return json({ error: "storage_not_configured" }, 500);
  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const input = await request.json();
    if (input.action === "upload") {
      const mime = input.content_type;
      const extension = mime === "image/png" ? "png" : mime === "image/webp" ? "webp" : "jpg";
      if (!["image/jpeg", "image/png", "image/webp"].includes(mime)) {
        return json({ error: "unsupported_image_type" }, 415);
      }
      if (typeof input.image_base64 !== "string") return json({ error: "missing_image" }, 400);
      const binary = Uint8Array.from(atob(input.image_base64), (char) => char.charCodeAt(0));
      if (binary.byteLength === 0 || binary.byteLength > 650 * 1024) {
        return json({ error: "image_size_limit" }, 413);
      }
      const path = `${uid}/${crypto.randomUUID()}.${extension}`;
      const { error } = await admin.storage.from("profile-photos").upload(path, binary, {
        contentType: mime,
        cacheControl: "3600",
        upsert: false,
      });
      if (error) return json({ error: "upload_failed", detail: error.message }, 400);
      const { data } = admin.storage.from("profile-photos").getPublicUrl(path);
      return json({ path, url: data.publicUrl });
    }

    if (input.action === "delete") {
      const path = input.path;
      if (typeof path !== "string" || !path.startsWith(`${uid}/`)) {
        return json({ error: "forbidden_path" }, 403);
      }
      const { error } = await admin.storage.from("profile-photos").remove([path]);
      if (error) return json({ error: "delete_failed", detail: error.message }, 400);
      return json({ deleted: true });
    }
    return json({ error: "unknown_action" }, 400);
  } catch {
    return json({ error: "invalid_request" }, 400);
  }
});
