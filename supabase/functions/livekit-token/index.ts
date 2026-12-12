import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { AccessToken } from "npm:livekit-server-sdk";

const cors = {
  "Access-Control-Allow-Origin": Deno.env.get("APP_ORIGIN") ?? "https://localhost",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return Response.json({ error: "Method not allowed" }, { status: 405, headers: cors });

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) return Response.json({ error: "Unauthorized" }, { status: 401, headers: cors });

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const supabase = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false },
    });
    const { data: { user }, error: userError } = await supabase.auth.getUser();
    if (userError || !user) return Response.json({ error: "Unauthorized" }, { status: 401, headers: cors });

    const body = await req.json().catch(() => ({}));
    const roomName = typeof body.roomName === "string" ? body.roomName.trim() : "";
    if (!/^[a-zA-Z0-9_-]{3,64}$/.test(roomName)) {
      return Response.json({ error: "Invalid room name" }, { status: 400, headers: cors });
    }

    const { data: room, error: roomError } = await supabase
      .from("rooms").select("id,status").eq("id", roomName).maybeSingle();
    if (roomError || !room || room.status !== "live") {
      return Response.json({ error: "Room unavailable" }, { status: 404, headers: cors });
    }

    const { data: membership } = await supabase
      .from("room_members").select("role").eq("room_id", room.id).eq("user_id", user.id).maybeSingle();
    if (!membership) return Response.json({ error: "Join the room before connecting" }, { status: 403, headers: cors });

    const apiKey = Deno.env.get("LIVEKIT_API_KEY");
    const apiSecret = Deno.env.get("LIVEKIT_API_SECRET");
    const livekitUrl = Deno.env.get("LIVEKIT_URL");
    if (!apiKey || !apiSecret || !livekitUrl) {
      return Response.json({ error: "LiveKit is not configured" }, { status: 503, headers: cors });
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
    return Response.json({ token: await token.toJwt(), url: livekitUrl, roomName: room.id }, { headers: cors });
  } catch {
    return Response.json({ error: "Unable to create room token" }, { status: 500, headers: cors });
  }
});
