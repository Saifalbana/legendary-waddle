import { supabase } from "./supabase.js";
import { Room } from "livekit-client";
import {
  createLiveRoom, listLiveRooms, joinLiveRoom, setLiveRoomStatus,
  requestLiveKitToken, createGameSession, joinGameSession, createDirectConversation, adminAdjustWallet, adminSearchWalletTargets,
  sendChatMessage, sendConversationMediaMessage, createConversationMediaUrl, listConversationMessages, sendFriendRequest, listGiftCatalog, sendPaidGift, followUser, blockUser, getProfileSocialCounts, startLudoGame, rollLudoDice, moveLudoToken, getLudoState, startDominoGame, getDominoState, playDominoTile, drawDominoTile, submitReport, applyForAgency, listOpenReports, reviewReport, listPendingAgencyApplications, reviewAgencyApplication
} from "./auth.js";

let activeConversationId = null;
let messageChannel = null;
let liveKitRoom = null;\nlet roomFilter = "all";
const byId = (id) => document.getElementById(id);
const report = (id, message) => { if (byId(id)) byId(id).textContent = message; };

async function connectAudio(roomId) {
  const credentials = await requestLiveKitToken(roomId);
  if (liveKitRoom) await liveKitRoom.disconnect();
  liveKitRoom = new Room();
  liveKitRoom.on("disconnected", () => { report("live-room-status", "انقطع الاتصال الصوتي."); renderAudioParticipants(); });\n  liveKitRoom.on("participantConnected", renderAudioParticipants);\n  liveKitRoom.on("participantDisconnected", renderAudioParticipants);\n  liveKitRoom.on("trackMuted", renderAudioParticipants);\n  liveKitRoom.on("trackUnmuted", renderAudioParticipants);
  liveKitRoom.on("trackSubscribed", (track) => {
    const element = track.attach();
    element.autoplay = true;
    element.playsInline = true;
    element.style.display = "none";
    document.body.append(element);
  });
  liveKitRoom.on("trackUnsubscribed", (track) => track.detach().forEach((element) => element.remove()));
  await liveKitRoom.connect(credentials.url, credentials.token);
  const controls = byId("live-room-controls");
  if (controls) {
    controls.replaceChildren();
    const mic = document.createElement("button");
    mic.className = "gold";
    mic.textContent = "تشغيل / إيقاف الميكروفون";
    mic.addEventListener("click", async () => {
      try {
        await liveKitRoom.localParticipant.setMicrophoneEnabled(!liveKitRoom.localParticipant.isMicrophoneEnabled);
        report("live-room-status", liveKitRoom.localParticipant.isMicrophoneEnabled ? "الميكروفون يعمل." : "الميكروفون مغلق.");
      } catch (error) { report("live-room-status", "لا تملك صلاحية التحدث أو تعذر تشغيل الميكروفون: " + error.message); }
    });
    const leave = document.createElement("button");
    leave.textContent = "مغادرة الغرفة";
    leave.addEventListener("click", async () => { await liveKitRoom.disconnect(); controls.replaceChildren(); });
    controls.append(mic, leave);
  }
  renderAudioParticipants();\n  report("live-room-status", "اتصلت بالغرفة الصوتية بنجاح.");
}


function renderAudioParticipants() {
  const root = byId("live-room-participants");
  if (!root) return;
  root.replaceChildren();
  if (!liveKitRoom) {
    root.textContent = "لا يوجد اتصال صوتي نشط.";
    return;
  }
  const participants = [liveKitRoom.localParticipant, ...liveKitRoom.remoteParticipants.values()];
  for (const participant of participants) {
    const card = document.createElement("div");
    card.className = "tile";
    const icon = document.createElement("span");
    icon.className = "ico";
    icon.textContent = participant.isSpeaking ? "🔊" : "🎙️";
    const details = document.createElement("span");
    const name = document.createElement("b");
    name.textContent = participant.identity || "مشارك";
    const state = document.createElement("small");
    state.textContent = participant.isSpeaking ? "يتحدث الآن" : "متصل";
    details.append(name, state);
    card.append(icon, details);
    root.append(card);
  }
}
\nasync function refreshLiveRooms() {
  const rooms = await listLiveRooms();
  const root = byId("roomlist");
  if (!root) return;
  const filtered = roomFilter === "all" ? rooms : rooms.filter(room => room.status === roomFilter);
  const count = byId("room-count");
  if (count) count.textContent = "عدد الغرف: " + filtered.length;
  root.replaceChildren();
  if (!filtered.length) {
    const empty = document.createElement("p");
    empty.className = "muted";
    empty.textContent = "لا توجد غرف ضمن هذا التصنيف حالياً.";
    root.append(empty);
    return;
  }
  for (const room of filtered) {
    const card = document.createElement("div");
    card.className = "room";
    const title = document.createElement("h3");
    title.textContent = room.title;
    const state = document.createElement("p");
    state.textContent = room.status === "live" ? "● مباشر الآن" : "● مجدولة";
    const enter = document.createElement("button");
    enter.className = "gold";
    enter.textContent = "دخول";
    enter.addEventListener("click", async () => {
      try {
        if (room.status !== "live") throw new Error("الغرفة لم تبدأ بعد");
        await joinLiveRoom(room.id);
        await connectAudio(room.id);
      } catch (error) { report("live-room-status", error.message); }
    });
    card.append(title, state, enter);
    root.append(card);
  }
}

const createRoomButton = byId("create-live-room");
if (createRoomButton) createRoomButton.addEventListener("click", async () => {
  try {
    const title = byId("roomname").value.trim();
    if (title.length < 2) throw new Error("اسم الغرفة يجب أن يتكون من حرفين على الأقل");
    const room = await createLiveRoom({ title });
    await setLiveRoomStatus(room.id, "live");
    await connectAudio(room.id);
    await refreshLiveRooms();
  } catch (error) { report("live-room-status", "تعذر إنشاء الغرفة: " + error.message); }
});

for (const [buttonId, gameKey] of [["create-ludo", "ludo"], ["create-domino", "domino"]]) {
  const button = byId(buttonId);
  if (button) button.addEventListener("click", async () => {
    try {
      const sessionId = await createGameSession(gameKey);
      if (gameKey === "ludo") byId("game-session-id").value = sessionId;
      report("game-session-status", "تم إنشاء جلسة " + gameKey + ": " + sessionId);
    } catch (error) { report("game-session-status", error.message); }
  });
}

if (byId("chat-create")) byId("chat-create").addEventListener("click", async () => {
  try {
    activeConversationId = await createDirectConversation(byId("chat-user-id").value.trim());
    await subscribeToConversation();
    await refreshConversationMessages();
    report("chat-status", "تم فتح المحادثة: " + activeConversationId);
  } catch (error) { report("chat-status", "تعذر فتح المحادثة: " + error.message); }
});
if (byId("chat-media-send")) byId("chat-media-send").addEventListener("click", async () => {
  try {
    if (!activeConversationId) throw new Error("افتح محادثة أولاً");
    const picker = byId("chat-media-file");
    const file = picker?.files?.[0];
    if (!file) throw new Error("اختر صورة أو تسجيلاً صوتياً أولاً");
    await sendConversationMediaMessage(activeConversationId, file);
    picker.value = "";
    await refreshConversationMessages();
    report("chat-status", "تم إرسال المرفق بنجاح.");
  } catch (error) { report("chat-status", "تعذر إرسال المرفق: " + error.message); }
});
if (byId("chat-send")) byId("chat-send").addEventListener("click", async () => {
  try {
    if (!activeConversationId) throw new Error("افتح محادثة أولاً");
    const body = byId("chat-body").value.trim();
    if (!body) throw new Error("اكتب رسالة أولاً");
    await sendChatMessage(activeConversationId, body);
    byId("chat-body").value = "";
    await refreshConversationMessages();
    report("chat-status", "تم إرسال الرسالة.");
  } catch (error) { report("chat-status", "تعذر إرسال الرسالة: " + error.message); }
});

async function loadGiftCatalog() {
  try {
    const gifts = await listGiftCatalog();
    const select = byId("gift-catalog");
    if (!select) return;
    for (const gift of gifts) {
      const option = document.createElement("option");
      option.value = gift.id;
      option.textContent = gift.name + " — " + gift.coin_price + " كونز";
      select.append(option);
    }
  } catch (error) { report("gift-status", "تعذر تحميل الهدايا: " + error.message); }
}
if (byId("gift-send")) byId("gift-send").addEventListener("click", async () => {
  try {
    const recipient = byId("gift-user-id").value.trim();
    const giftId = byId("gift-catalog").value;
    const quantity = Number(byId("gift-quantity").value);
    if (!recipient || !giftId) throw new Error("أدخل المستلم واختر هدية");
    const transferId = await sendPaidGift(recipient, giftId, quantity);
    report("gift-status", "تم إرسال الهدية. رقم العملية: " + transferId);
  } catch (error) { report("gift-status", "تعذر إرسال الهدية: " + error.message); }
});

async function subscribeToConversation() {
  if (messageChannel) {
    await supabase.removeChannel(messageChannel);
    messageChannel = null;
  }
  if (!activeConversationId) return;
  messageChannel = supabase.channel("conversation-" + activeConversationId)
    .on("postgres_changes", {
      event: "*",
      schema: "public",
      table: "messages",
      filter: "conversation_id=eq." + activeConversationId
    }, () => refreshConversationMessages())
    .subscribe();
}

async function refreshConversationMessages() {
  if (!activeConversationId || !byId("chat-messages")) return;
  try {
    const messages = await listConversationMessages(activeConversationId);
    const root = byId("chat-messages");
    root.replaceChildren();
    for (const message of messages) {
      const item = document.createElement("div");
      item.className = "muted";
      const mine = message.sender_id === (await supabase.auth.getUser()).data.user?.id;
      const label = document.createElement("small");
      label.textContent = mine ? "أنت" : "المستخدم";
      item.append(label);
      if (message.kind === "image" && message.media_path) {
        const url = await createConversationMediaUrl(message.media_path);
        const image = document.createElement("img");
        image.src = url;
        image.alt = "صورة مرفقة";
        image.loading = "lazy";
        image.style.cssText = "display:block;max-width: min(100%, 320px);max-height:320px;border-radius:12px;margin:8px 0";
        item.append(image);
      } else if (message.kind === "audio" && message.media_path) {
        const url = await createConversationMediaUrl(message.media_path);
        const audio = document.createElement("audio");
        audio.controls = true;
        audio.preload = "none";
        audio.src = url;
        item.append(audio);
      } else {
        const body = document.createElement("p");
        body.textContent = message.body || "مرفق";
        item.append(body);
      }
      root.append(item);
    }
  } catch (error) { report("chat-status", error.message); }
}

if (byId("friend-request-send")) byId("friend-request-send").addEventListener("click", async () => {
  try {
    const result = await sendFriendRequest(byId("friend-user-id").value.trim());
    report("friend-status", "تم إرسال طلب الصداقة: " + result.id);
  } catch (error) { report("friend-status", "تعذر إرسال الطلب: " + error.message); }
});


document.querySelectorAll("[data-room-filter]").forEach(button => {
  button.addEventListener("click", async () => {
    roomFilter = button.dataset.roomFilter || "all";
    document.querySelectorAll("[data-room-filter]").forEach(item => item.setAttribute("aria-pressed", String(item === button)));
    try { await refreshLiveRooms(); }
    catch (error) { report("live-room-status", "تعذر تحميل الغرف: " + error.message); }
  });
});
\nrefreshLiveRooms().catch(error => report("live-room-status", error.message));
loadGiftCatalog();

const joinGameButton = byId("join-game-session");
if (joinGameButton) joinGameButton.addEventListener("click", async () => {
  try {
    const sessionId = byId("game-session-id").value.trim();
    if (!sessionId) throw new Error("أدخل معرّف الجلسة");
    const seat = await joinGameSession(sessionId);
    report("game-session-status", "انضممت إلى الجلسة في المقعد رقم " + seat);
  } catch (error) { report("game-session-status", "تعذر الانضمام: " + error.message); }
});

const socialFollowButton = byId("social-follow");
if (socialFollowButton) socialFollowButton.addEventListener("click", async () => {
  try {
    const target = byId("social-user-id").value.trim();
    if (!target) throw new Error("أدخل معرّف المستخدم");
    await followUser(target);
    const counts = await getProfileSocialCounts(target);
    report("social-status", "تمت المتابعة. المتابعون: " + counts.followers_count + " · يتابع: " + counts.following_count);
  } catch (error) { report("social-status", "تعذرت المتابعة: " + error.message); }
});
const socialBlockButton = byId("social-block");
if (socialBlockButton) socialBlockButton.addEventListener("click", async () => {
  try {
    const target = byId("social-user-id").value.trim();
    if (!target) throw new Error("أدخل معرّف المستخدم");
    await blockUser(target);
    report("social-status", "تم حظر المستخدم وإزالة المتابعة وطلب الصداقة المتبادل.");
  } catch (error) { report("social-status", "تعذر الحظر: " + error.message); }
});

async function refreshLudoState() {
  const id = byId("game-session-id").value.trim();
  if (!id) throw new Error("أدخل معرّف جلسة لودو");
  const state = await getLudoState(id);
  const root = byId("ludo-board");
  if (root) {
    root.replaceChildren();
    Object.entries(state.players || {}).forEach(([seat, player]) => {
      const row = document.createElement("p");
      row.textContent = "المقعد " + seat + ": " + (player.tokens || []).map((position, index) => "قطعة " + (index + 1) + "=" + position).join(" · ");
      root.append(row);
    });
  }
  report("game-session-status", "الدور: المقعد " + state.turn_seat + " · نتيجة النرد: " + (state.dice ?? "لم يُرمَ بعد") + " · الحالة: " + state.status);
}
const ludoRefresh = byId("ludo-refresh");
if (ludoRefresh) ludoRefresh.addEventListener("click", async () => {
  try { await refreshLudoState(); } catch (error) { report("game-session-status", error.message); }
});
const ludoStart = byId("ludo-start");
if (ludoStart) ludoStart.addEventListener("click", async () => {
  try {
    const id = byId("game-session-id").value.trim();
    if (!id) throw new Error("أنشئ جلسة لودو أولاً");
    await startLudoGame(id);
    await refreshLudoState();
  } catch (error) { report("game-session-status", "تعذر بدء لودو: " + error.message); }
});
const ludoRoll = byId("ludo-roll");
if (ludoRoll) ludoRoll.addEventListener("click", async () => {
  try {
    const id = byId("game-session-id").value.trim();
    if (!id) throw new Error("أدخل معرّف جلسة لودو");
    const value = await rollLudoDice(id);
    await refreshLudoState();
    report("game-session-status", "نتيجة النرد: " + value + ". اختر قطعة من 1 إلى 4.");
  } catch (error) { report("game-session-status", "تعذر رمي النرد: " + error.message); }
});
const ludoMove = byId("ludo-move");
if (ludoMove) ludoMove.addEventListener("click", async () => {
  try {
    const id = byId("game-session-id").value.trim();
    const index = Number(byId("ludo-token-index").value) - 1;
    if (!id) throw new Error("أدخل معرّف جلسة لودو");
    if (!Number.isInteger(index) || index < 0 || index > 3) throw new Error("اختر قطعة من 1 إلى 4");
    await moveLudoToken(id, index);
    await refreshLudoState();
  } catch (error) { report("game-session-status", "تعذر تحريك القطعة: " + error.message); }
});

async function refreshDominoBoard() {
  const id = byId("domino-session-id")?.value.trim();
  if (!id) throw new Error("أدخل معرّف جلسة الدومينو");
  const state = await getDominoState(id);
  const board = byId("domino-board");
  const hand = byId("domino-hand");
  if (board) board.textContent = (state.board || []).map(t => t.a + "|" + t.b).join("  ·  ") || "الطاولة فارغة";
  if (hand) {
    hand.replaceChildren();
    (state.your_hand || []).forEach((tile, index) => {
      const button = document.createElement("button");
      button.className = "tile";
      button.textContent = tile.a + " | " + tile.b;
      button.addEventListener("click", async () => {
        try {
          const updated = await playDominoTile(id, index, byId("domino-side").value, byId("domino-flip").checked);
          report("domino-status", updated.status === "finished" ? "انتهت اللعبة! الفائز بالمقعد " + updated.winner_seat : "تم وضع القطعة.");
          await refreshDominoBoard();
        } catch (error) { report("domino-status", error.message); }
      });
      hand.append(button);
    });
  }
  report("domino-status", "دور المقعد " + state.turn_seat + " · قطع السحب: " + state.boneyard + " · مقعدك: " + state.your_seat);
}
const dominoStart = byId("domino-start");
if (dominoStart) dominoStart.addEventListener("click", async () => {
  try {
    const id = byId("domino-session-id").value.trim();
    if (!id) throw new Error("أنشئ جلسة دومينو أولاً");
    await startDominoGame(id);
    await refreshDominoBoard();
  } catch (error) { report("domino-status", error.message); }
});
const dominoJoin = byId("domino-join");
if (dominoJoin) dominoJoin.addEventListener("click", async () => {
  try {
    const id = byId("domino-session-id").value.trim();
    if (!id) throw new Error("أدخل معرّف الجلسة");
    const seat = await joinGameSession(id);
    report("domino-status", "انضممت للمقعد " + seat);
  } catch (error) { report("domino-status", error.message); }
});
const dominoRefresh = byId("domino-refresh");
if (dominoRefresh) dominoRefresh.addEventListener("click", async () => {
  try { await refreshDominoBoard(); } catch (error) { report("domino-status", error.message); }
});
const dominoDraw = byId("domino-draw");
if (dominoDraw) dominoDraw.addEventListener("click", async () => {
  try {
    const id = byId("domino-session-id").value.trim();
    const state = await drawDominoTile(id);
    report("domino-status", state.result === "blocked" ? "اللعبة مغلقة بالتعادل." : "تم السحب أو تمرير الدور.");
    await refreshDominoBoard();
  } catch (error) { report("domino-status", error.message); }
});

const pkCreate = byId("pk-create");
if (pkCreate) pkCreate.addEventListener("click", async () => {
  try {
    const { data, error } = await supabase.rpc("create_pk_battle", { p_team_size: Number(byId("pk-team-size").value) });
    if (error) throw error;
    byId("pk-battle-id").value = data;
    report("pk-status", "تم إنشاء المنافسة. شارك هذا المعرّف مع اللاعبين: " + data);
  } catch (error) { report("pk-status", "تعذر إنشاء المنافسة: " + error.message); }
});
const pkJoin = byId("pk-join");
if (pkJoin) pkJoin.addEventListener("click", async () => {
  try {
    const battleId = byId("pk-battle-id").value.trim();
    if (!battleId) throw new Error("أدخل معرّف المنافسة");
    const { error } = await supabase.rpc("join_pk_battle", { p_battle_id: battleId, p_team: Number(byId("pk-team").value) });
    if (error) throw error;
    report("pk-status", "انضممت إلى الفريق بنجاح.");
  } catch (error) { report("pk-status", "تعذر الانضمام: " + error.message); }
});
const pkStart = byId("pk-start");
if (pkStart) pkStart.addEventListener("click", async () => {
  try {
    const battleId = byId("pk-battle-id").value.trim();
    if (!battleId) throw new Error("أدخل معرّف المنافسة");
    const { error } = await supabase.rpc("start_pk_battle", { p_battle_id: battleId });
    if (error) throw error;
    report("pk-status", "بدأت المنافسة. يتم تسجيل النقاط من الخادم الموثوق فقط.");
  } catch (error) { report("pk-status", "تعذر بدء المنافسة: " + error.message); }
});

const reportButton = byId("submit-report");
if (reportButton) reportButton.addEventListener("click", async () => {
  try {
    const target = byId("report-target-user").value.trim() || null;
    const room = byId("report-target-room").value.trim() || null;
    if (!target && !room) throw new Error("أدخل معرّف المستخدم أو الغرفة");
    const id = await submitReport(byId("report-category").value, byId("report-details").value.trim(), target, room);
    report("report-status", "تم إرسال البلاغ للمراجعة. رقم البلاغ: " + id);
  } catch (error) { report("report-status", "تعذر إرسال البلاغ: " + error.message); }
});
const agencyButton = byId("agency-apply");
if (agencyButton) agencyButton.addEventListener("click", async () => {
  try {
    const id = await applyForAgency(byId("agency-name").value.trim());
    report("agency-status", "تم استلام طلب الوكالة للمراجعة. الرقم: " + id);
  } catch (error) { report("agency-status", "تعذر تقديم الطلب: " + error.message); }
});


async function initializeStaffConsole() {
  const nav = byId("admin-nav");
  if (!nav) return;
  try {
    await adminSearchWalletTargets("lumora-access-check");
    nav.hidden = false;
  } catch {
    nav.hidden = true;
  }
}

const staffSearchButton = byId("admin-wallet-search");
if (staffSearchButton) staffSearchButton.addEventListener("click", async () => {
  const root = byId("admin-wallet-search-results");
  const query = byId("admin-wallet-search-query").value.trim();
  root.replaceChildren();
  try {
    const users = await adminSearchWalletTargets(query);
    if (!users.length) {
      root.textContent = "لا توجد حسابات مطابقة.";
      return;
    }
    for (const user of users) {
      const button = document.createElement("button");
      button.type = "button";
      button.className = "tile";
      button.style.width = "100%";
      const label = document.createElement("span");
      label.textContent = (user.display_name || user.username || "مستخدم") + " · @" + user.username + " · " + user.user_id;
      button.append(label);
      button.addEventListener("click", () => {
        byId("admin-wallet-user").value = user.user_id;
        report("admin-wallet-status", "تم اختيار الحساب: " + (user.display_name || user.username));
      });
      root.append(button);
    }
  } catch (error) {
    root.textContent = "تعذر البحث: " + error.message;
  }
});

const staffWalletButton = byId("admin-wallet-adjust");
if (staffWalletButton) staffWalletButton.addEventListener("click", async () => {
  try {
    const target = byId("admin-wallet-user").value.trim();
    const kind = byId("admin-wallet-kind").value;
    const action = byId("admin-wallet-action").value;
    const amount = Number(byId("admin-wallet-amount").value);
    const reason = byId("admin-wallet-reason").value.trim();
    if (!target) throw new Error("ابحث عن الحساب واختره أولاً");
    if (!Number.isSafeInteger(amount) || amount <= 0 || amount > 1000000000) throw new Error("أدخل كمية صحيحة أكبر من صفر");
    if (reason.length < 4) throw new Error("اكتب سبباً واضحاً للعملية");
    const signedAmount = action === "subtract" ? -amount : amount;
    const balance = await adminAdjustWallet(target, kind, signedAmount, reason);
    report("admin-wallet-status", "نجحت العملية. الرصيد بعد التعديل: " + balance);
    byId("admin-wallet-amount").value = "";
    byId("admin-wallet-reason").value = "";
  } catch (error) {
    report("admin-wallet-status", "تعذر تنفيذ العملية: " + error.message);
  }
});

initializeStaffConsole();
