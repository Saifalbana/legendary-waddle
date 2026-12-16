import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { AccessToken } from "npm:livekit-server-sdk";

const configuredOrigin = Deno.env.get("APP_ORIGIN")?.trim() ?? "";
// Capacitor Android serves the bundled app from https://localhost by default.
// Keep the configured web origin and explicitly allow the native WebView origin.
const allowedOrigins = new Set([configuredOrigin, "https://localhost"].filter(Boolean));
const baseHeaders = {
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
};

function response(
  body: Record<string, unknown>,
  status: number,
  origin?: string | null,
) {
  const headers = new Headers(baseHeaders);
  if (origin && configuredOrigin && origin === configuredOrigin) {
    headers.set("Access-Control-Allow-Origin", origin);
  }
  return Response.json(body, { status, headers });
}

Deno.serve(async (req) => {
  const origin = req.headers.get("Origin");

  if (origin && !configuredOrigin) {
    return response({ error: "Application origin is not configured" }, 503);
  }
  if (origin && !allowedOrigins.has(origin)) {
    return response({ error: "Origin not allowed" }, 403);
  }
  if (req.method === "OPTIONS") {
    if (origin && !configuredOrigin) {
      return response({ error: "Application origin is not configured" }, 503);
    }
    return new Response("ok", {
      status: 200,
      headers: {
        ...baseHeaders,
        ...(origin && allowedOrigins.has(origin) ? { "Access-Control-Allow-Origin": origin } : {}),
      },
    });
  }
  if (req.method !== "POST") {
    return response({ error: "Method not allowed" }, 405, origin);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const apiKey = Deno.env.get("LIVEKIT_API_KEY");
    const apiSecret = Deno.env.get("LIVEKIT_API_SECRET");
    const livekitUrl = Deno.env.get("LIVEKIT_URL");

    if (!supabaseUrl || !anonKey || !apiKey || !apiSecret || !livekitUrl) {
      return response({ error: "LiveKit service is not configured" }, 503, origin);
    }

    let parsedLivekitUrl: URL;
    try {
      parsedLivekitUrl = new URL(livekitUrl);
    } catch {
      return response({ error: "LiveKit URL is invalid" }, 503, origin);
    }
    if (parsedLivekitUrl.protocol !== "wss:") {
      return response({ error: "LiveKit must use a secure wss:// endpoint" }, 503, origin);
    }

    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) {
      return response({ error: "Unauthorized" }, 401, origin);
    }

    const supabase = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: { user }, error: userError } = await supabase.auth.getUser();
    if (userError || !user) {
      return response({ error: "Unauthorized" }, 401, origin);
    }

    const contentLength = Number(req.headers.get("Content-Length") ?? "0");
    if (Number.isFinite(contentLength) && contentLength > 2048) {
      return response({ error: "Request body too large" }, 413, origin);
    }
    const body = await req.json().catch(() => null);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return response({ error: "Invalid request body" }, 400, origin);
    }

    const roomName = typeof body.roomName === "string" ? body.roomName.trim() : "";
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(roomName)) {
      return response({ error: "Invalid room id" }, 400, origin);
    }

    const { data: room, error: roomError } = await supabase
      .from("rooms")
      .select("id,status")
      .eq("id", roomName)
      .maybeSingle();
    if (roomError || !room || room.status !== "live") {
      return response({ error: "Room unavailable" }, 404, origin);
    }

    const { data: membership, error: membershipError } = await supabase
      .from("room_members")
      .select("role")
      .eq("room_id", room.id)
      .eq("user_id", user.id)
      .maybeSingle();
    if (membershipError || !membership) {
      return response({ error: "Join the room before connecting" }, 403, origin);
    }

    const token = new AccessToken(apiKey, apiSecret, {
      identity: user.id,
      ttl: "15m",
      metadata: JSON.stringify({ role: membership.role }),
    });
    token.addGrant({
      roomJoin: true,
      room: room.id,
      canPublish: ["host", "moderator", "speaker"].includes(membership.role),
      canSubscribe: true,
      canPublishData: true,
    });

    return response({
      token: await token.toJwt(),
      url: livekitUrl,
      roomName: room.id,
    }, 200, origin);
  } catch {
    return response({ error: "Unable to create room token" }, 500, origin);
  }
});
