import { supabase } from './supabase.js';

export async function signUp(email, password, username) {
  const { data, error } = await supabase.auth.signUp({
    email,
    password,
    options: {
      data: { username: username.trim() }
    }
  });

  if (error) throw error;
  return data;
}

export async function signIn(email, password) {
  const { data, error } = await supabase.auth.signInWithPassword({
    email,
    password
  });

  if (error) throw error;

  return data;
}

export async function signOut() {
  const { error } = await supabase.auth.signOut();
  if (error) throw error;
}

export async function getCurrentUser() {
  const { data, error } = await supabase.auth.getSession();
  if (error) throw error;
  return data.session?.user ?? null;
}

export async function getProfile(userId) {
  const { data, error } = await supabase
    .from('profiles')
    .select('id, username, display_name, avatar_url, bio, level, xp')
    .eq('id', userId)
    .single();

  if (error) throw error;
  return data;
}
export async function requestLiveKitToken(roomName) {
  const { data, error } = await supabase.functions.invoke(
    'livekit-token',
    {
      body: { roomName }
    }
  );

  if (error) throw error;

  if (!data?.token || !data?.url) {
    throw new Error('لم يتم استلام بيانات LiveKit كاملة');
  }

  return {
    connected: true,
    roomName: data.roomName,
    url: data.url,
    token: data.token
  };
}

export async function createLiveRoom({ title, description = "", maxSeats = 8, isPrivate = false }) {
  const user = await getCurrentUser();
  if (!user) throw new Error("يجب تسجيل الدخول لإنشاء غرفة");
  const { data, error } = await supabase
    .from("rooms")
    .insert({
      owner_id: user.id,
      title: title.trim(),
      description,
      max_seats: maxSeats,
      is_private: isPrivate
    })
    .select("id,title,status,max_seats,is_private,created_at")
    .single();
  if (error) throw error;
  return data;
}

export async function listLiveRooms() {
  const { data, error } = await supabase
    .from("rooms")
    .select("id,title,description,status,max_seats,is_private,created_at")
    .in("status", ["scheduled", "live"])
    .eq("is_private", false)
    .order("created_at", { ascending: false });
  if (error) throw error;
  return data ?? [];
}

export async function joinLiveRoom(roomId) {
  const { error } = await supabase.rpc("join_public_room", { p_room_id: roomId });
  if (error) throw error;
}

export async function setLiveRoomStatus(roomId, status) {
  if (!["live", "ended"].includes(status)) throw new Error("حالة غرفة غير صالحة");
  const { error } = await supabase.rpc("set_room_status", {
    p_room_id: roomId,
    p_status: status
  });
  if (error) throw error;
}

export async function manageLiveRoomMember(roomId, userId, role, seatNumber = null) {
  if (!["host", "moderator", "speaker", "listener"].includes(role)) {
    throw new Error("صلاحية عضو غير صالحة");
  }
  const { error } = await supabase.rpc("manage_room_member", {
    p_room_id: roomId,
    p_user_id: userId,
    p_role: role,
    p_seat_number: seatNumber
  });
  if (error) throw error;
}

export async function createGameSession(gameKey, settings = {}) {
  const { data, error } = await supabase.rpc("create_game_session", {
    p_game_key: gameKey,
    p_settings: settings
  });
  if (error) throw error;
  return data;
}

export async function joinGameSession(sessionId) {
  const { data, error } = await supabase.rpc("join_game_session", {
    p_session_id: sessionId
  });
  if (error) throw error;
  return data;
}

export async function createDirectConversation(otherUserId) {
  const { data, error } = await supabase.rpc("create_direct_conversation", {
    p_other_user: otherUserId
  });
  if (error) throw error;
  return data;
}

export async function sendChatMessage(conversationId, body) {
  const user = await getCurrentUser();
  if (!user) throw new Error("يجب تسجيل الدخول");
  if (!conversationId || !body?.trim()) throw new Error("المحادثة والرسالة مطلوبتان");
  const { data, error } = await supabase.from("messages").insert({
    conversation_id: conversationId,
    sender_id: user.id,
    kind: "text",
    body: body.trim()
  }).select("id,created_at").single();
  if (error) throw error;
  return data;
}

export async function sendConversationMediaMessage(conversationId, file) {
  const uploaded = await uploadConversationMedia(conversationId, file);
  const user = await getCurrentUser();
  if (!user) {
    await supabase.storage.from(CHAT_MEDIA_BUCKET).remove([uploaded.path]);
    throw new Error("يجب تسجيل الدخول");
  }
  const { data, error } = await supabase.from("messages").insert({
    conversation_id: conversationId,
    sender_id: user.id,
    kind: uploaded.kind,
    body: "",
    media_path: uploaded.path
  }).select("id,created_at,kind,media_path").single();
  if (error) {
    await supabase.storage.from(CHAT_MEDIA_BUCKET).remove([uploaded.path]);
    throw error;
  }
  return data;
}

export async function sendPaidGift(recipientId, giftId, quantity = 1, idempotencyKey = crypto.randomUUID()) {
  const { data, error } = await supabase.rpc("send_gift", {
    p_recipient_id: recipientId,
    p_gift_id: giftId,
    p_quantity: quantity,
    p_idempotency_key: idempotencyKey
  });
  if (error) throw error;
  return data;
}

export async function listGiftCatalog() {
  const { data, error } = await supabase.from("gifts")
    .select("id,name,asset_url,coin_price")
    .eq("is_active", true)
    .order("coin_price", { ascending: true });
  if (error) throw error;
  return data ?? [];
}
export async function listConversationMessages(conversationId, limit = 50) {
  const { data, error } = await supabase.from("messages")
    .select("id,sender_id,kind,body,media_path,created_at")
    .eq("conversation_id", conversationId)
    .is("deleted_at", null)
    .order("created_at", { ascending: true })
    .limit(Math.min(Math.max(limit, 1), 100));
  if (error) throw error;
  return data ?? [];
}

export async function sendFriendRequest(addresseeId) {
  const user = await getCurrentUser();
  if (!user) throw new Error("يجب تسجيل الدخول");
  const { data, error } = await supabase.from("friendships")
    .insert({ requester_id: user.id, addressee_id: addresseeId, status: "pending" })
    .select("id,status")
    .single();
  if (error) throw error;
  return data;
}

export async function respondFriendRequest(friendshipId, accept) {
  const { error } = await supabase.rpc("respond_friend_request", {
    p_friendship_id: friendshipId,
    p_accept: Boolean(accept)
  });
  if (error) throw error;
}

export async function followUser(targetUserId) {
  const { error } = await supabase.rpc("follow_user", { p_target_user: targetUserId });
  if (error) throw error;
}

export async function unfollowUser(targetUserId) {
  const { error } = await supabase.rpc("unfollow_user", { p_target_user: targetUserId });
  if (error) throw error;
}

export async function blockUser(targetUserId) {
  const { error } = await supabase.rpc("block_user", { p_target_user: targetUserId });
  if (error) throw error;
}

export async function unblockUser(targetUserId) {
  const { error } = await supabase.rpc("unblock_user", { p_target_user: targetUserId });
  if (error) throw error;
}

export async function getProfileSocialCounts(profileId) {
  const { data, error } = await supabase.rpc("get_profile_social_counts", { p_profile_id: profileId });
  if (error) throw error;
  return Array.isArray(data) ? data[0] : data;
}

export async function startLudoGame(sessionId) {
  const { data, error } = await supabase.rpc("start_ludo_game", { p_session_id: sessionId });
  if (error) throw error;
  return data;
}
export async function rollLudoDice(sessionId) {
  const { data, error } = await supabase.rpc("roll_ludo_dice", { p_session_id: sessionId });
  if (error) throw error;
  return data;
}
export async function moveLudoToken(sessionId, tokenIndex) {
  const { data, error } = await supabase.rpc("move_ludo_token", { p_session_id: sessionId, p_token_index: tokenIndex });
  if (error) throw error;
  return data;
}

export async function startDominoGame(sessionId) {
  const { data, error } = await supabase.rpc("start_domino_game", { p_session_id: sessionId });
  if (error) throw error;
  return data;
}
export async function getDominoState(sessionId) {
  const { data, error } = await supabase.rpc("get_domino_state", { p_session_id: sessionId });
  if (error) throw error;
  return data;
}
export async function playDominoTile(sessionId, tileIndex, side = "right", flip = false) {
  const { data, error } = await supabase.rpc("play_domino_tile", {
    p_session_id: sessionId, p_tile_index: tileIndex, p_side: side, p_flip: flip
  });
  if (error) throw error;
  return data;
}
export async function drawDominoTile(sessionId) {
  const { data, error } = await supabase.rpc("draw_domino_tile", { p_session_id: sessionId });
  if (error) throw error;
  return data;
}

export async function submitReport(category, details, targetUserId = null, roomId = null) {
  const { data, error } = await supabase.rpc("submit_report", {
    p_category: category, p_details: details, p_target_user_id: targetUserId, p_room_id: roomId
  });
  if (error) throw error;
  return data;
}
export async function applyForAgency(name) {
  const { data, error } = await supabase.rpc("apply_for_agency", { p_name: name });
  if (error) throw error;
  return data;
}
export async function listOpenReports() {
  const { data, error } = await supabase.rpc("list_open_reports");
  if (error) throw error;
  return data ?? [];
}
export async function reviewReport(reportId, status, note = "") {
  const { error } = await supabase.rpc("review_report", {
    p_report_id: reportId, p_status: status, p_note: note
  });
  if (error) throw error;
}

export async function listPendingAgencyApplications() {
  const { data, error } = await supabase.rpc("list_pending_agency_applications");
  if (error) throw error;
  return data ?? [];
}
export async function reviewAgencyApplication(agencyId, approve, note = "") {
  const { error } = await supabase.rpc("review_agency_application", {
    p_agency_id: agencyId, p_approve: Boolean(approve), p_note: note
  });
  if (error) throw error;
}

export async function getLudoState(sessionId) {
  const { data, error } = await supabase.rpc("get_ludo_state", { p_session_id: sessionId });
  if (error) throw error;
  return data;
}


const AVATAR_BUCKET = 'lumora-avatars';
const CHAT_MEDIA_BUCKET = 'lumora-chat-media';

function validateMediaFile(file, { maxBytes, allowedTypes }) {
  if (!file || typeof file !== 'object') throw new Error('الملف غير صالح');
  if (!allowedTypes.includes(file.type)) throw new Error('نوع الملف غير مدعوم');
  if (!Number.isFinite(file.size) || file.size <= 0 || file.size > maxBytes) {
    throw new Error('حجم الملف غير مسموح');
  }
}

function mediaExtension(file) {
  const extensions = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
    'audio/webm': 'webm',
    'audio/ogg': 'ogg',
    'audio/mpeg': 'mp3',
    'audio/mp4': 'm4a',
    'audio/aac': 'aac'
  };
  return extensions[file.type];
}

export async function uploadProfileAvatar(file) {
  validateMediaFile(file, {
    maxBytes: 5 * 1024 * 1024,
    allowedTypes: ['image/jpeg', 'image/png', 'image/webp']
  });
  const user = await getCurrentUser();
  if (!user) throw new Error('يجب تسجيل الدخول');
  const path = `${user.id}/${crypto.randomUUID()}.${mediaExtension(file)}`;
  const { error: uploadError } = await supabase.storage
    .from(AVATAR_BUCKET)
    .upload(path, file, { contentType: file.type, upsert: false });
  if (uploadError) throw uploadError;

  const { data } = supabase.storage.from(AVATAR_BUCKET).getPublicUrl(path);
  const { error: profileError } = await supabase
    .from('profiles')
    .update({ avatar_url: data.publicUrl })
    .eq('id', user.id);
  if (profileError) {
    await supabase.storage.from(AVATAR_BUCKET).remove([path]);
    throw profileError;
  }
  return data.publicUrl;
}

export async function uploadConversationMedia(conversationId, file) {
  validateMediaFile(file, {
    maxBytes: 15 * 1024 * 1024,
    allowedTypes: [
      'image/jpeg', 'image/png', 'image/webp',
      'audio/webm', 'audio/ogg', 'audio/mpeg', 'audio/mp4', 'audio/aac'
    ]
  });
  const user = await getCurrentUser();
  if (!user) throw new Error('يجب تسجيل الدخول');
  if (!conversationId) throw new Error('المحادثة غير محددة');
  const path = `${conversationId}/${user.id}/${crypto.randomUUID()}.${mediaExtension(file)}`;
  const { data, error } = await supabase.storage
    .from(CHAT_MEDIA_BUCKET)
    .upload(path, file, { contentType: file.type, upsert: false });
  if (error) throw error;
  return {
    path: data.path,
    kind: file.type.startsWith('audio/') ? 'audio' : 'image'
  };
}

export async function createConversationMediaUrl(path, expiresIn = 300) {
  if (!path || typeof path !== 'string') throw new Error('مسار الملف غير صالح');
  const ttl = Math.min(Math.max(Number(expiresIn) || 300, 60), 3600);
  const { data, error } = await supabase.storage
    .from(CHAT_MEDIA_BUCKET)
    .createSignedUrl(path, ttl);
  if (error) throw error;
  return data.signedUrl;
}


export async function adminAdjustWallet(targetUserId, walletKind, signedAmount, reason) {
  const amount = Number(signedAmount);
  if (!targetUserId || !Number.isSafeInteger(amount) || amount === 0 || Math.abs(amount) > 1000000000) {
    throw new Error("بيانات تعديل الرصيد غير صحيحة");
  }
  const idempotencyKey = globalThis.crypto?.randomUUID
    ? globalThis.crypto.randomUUID()
    : "lumora-admin-" + Date.now() + "-" + Math.random().toString(36).slice(2);
  const { data, error } = await supabase.rpc("admin_adjust_wallet", {
    p_target_user_id: targetUserId,
    p_kind: walletKind,
    p_amount: amount,
    p_reason: reason,
    p_idempotency_key: idempotencyKey
  });
  if (error) throw error;
  return data;
}


export async function adminSearchWalletTargets(query) {
  const term = String(query ?? "").trim();
  if (term.length < 2 || term.length > 80) throw new Error("اكتب حرفين على الأقل للبحث");
  const { data, error } = await supabase.rpc("admin_search_wallet_targets", { p_query: term });
  if (error) throw error;
  return data ?? [];
}

export async function sendPhoneOtp(phone) {
  const normalized = String(phone ?? "").trim();
  if (!/^\+[1-9]\d{7,14}$/.test(normalized)) {
    throw new Error("أدخل رقم الهاتف مع مفتاح الدولة، مثل +967...");
  }
  const { error } = await supabase.auth.signInWithOtp({
    phone: normalized,
    options: { channel: "sms" }
  });
  if (error) throw error;
  return normalized;
}

export async function verifyPhoneOtp(phone, token) {
  const normalized = String(phone ?? "").trim();
  const code = String(token ?? "").trim();
  if (!/^\+[1-9]\d{7,14}$/.test(normalized)) throw new Error("رقم الهاتف غير صالح");
  if (!/^\d{4,8}$/.test(code)) throw new Error("رمز التحقق يجب أن يتكون من 4 إلى 8 أرقام");
  const { data, error } = await supabase.auth.verifyOtp({
    phone: normalized,
    token: code,
    type: "sms"
  });
  if (error) throw error;
  return data;
}

export async function signInWithProvider(provider) {
  if (!["google", "facebook", "apple"].includes(provider)) {
    throw new Error("مزود تسجيل الدخول غير مدعوم");
  }
  const { data, error } = await supabase.auth.signInWithOAuth({
    provider,
    options: { redirectTo: window.location.origin }
  });
  if (error) throw error;
  return data;
}

export async function updateDisplayName(displayName) {
  const clean = String(displayName ?? "").trim();
  if (clean.length < 2 || clean.length > 40) throw new Error("الاسم يجب أن يكون بين حرفين و40 حرفاً");
  const user = await getCurrentUser();
  if (!user) throw new Error("يجب تسجيل الدخول أولاً");
  const { data, error } = await supabase.from("profiles")
    .update({ display_name: clean })
    .eq("id", user.id)
    .select("id,display_name")
    .single();
  if (error) throw error;
  return data;
}
