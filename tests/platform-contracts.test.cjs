const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');

test('foundation migration uses valid dollar-quoted SQL function bodies', () => {
  const sql = read('supabase/migrations/202612120001_lumora_platform_foundation.sql');
  assert.doesNotMatch(sql, /as \$(?!\$)/);
  assert.doesNotMatch(sql, /\n\$;\n/);
  assert.match(sql, /create table public\.wallets/);
  assert.match(sql, /'paid_coins'.*'ludo_coins'.*'domino_coins'/s);
});

test('room security migration creates owner membership and guarded room RPCs', () => {
  const sql = read('supabase/migrations/202612120002_lumora_room_security.sql');
  assert.match(sql, /add_room_owner_membership/);
  assert.match(sql, /set_room_status/);
  assert.match(sql, /manage_room_member/);
  assert.match(sql, /join_public_room/);
  assert.match(sql, /drop policy if exists "join room as listener only"/);
});

test('profile client query only requests columns present in the schema', () => {
  const auth = read('src/auth.js');
  assert.match(auth, /select\('id, username, display_name, avatar_url, bio, level, xp'\)/);
  assert.doesNotMatch(auth, /select\([^\n]*coins/);
});

test('room client helpers call the protected database RPCs', () => {
  const auth = read('src/auth.js');
  assert.match(auth, /rpc\("join_public_room"/);
  assert.match(auth, /rpc\("set_room_status"/);
  assert.match(auth, /rpc\("manage_room_member"/);
  assert.match(auth, /from\("rooms"\)/);
});

test('LiveKit token helper returns the short-lived token required by the SDK', () => {
  const auth = read('src/auth.js');
  assert.match(auth, /token: data\.token/);
  assert.match(auth, /data\.url/);
});

test('transaction migration protects chat, gifts and game membership', () => {
  const sql = read('supabase/migrations/202612120003_lumora_transactions_chat_games.sql');
  assert.match(sql, /create_direct_conversation/);
  assert.match(sql, /values\(false,auth\.uid\(\)\)/);
  assert.match(sql, /create or replace function public\.send_gift/);
  assert.match(sql, /kind='paid_coins'/);
  assert.match(sql, /create or replace function public\.create_game_session/);
  assert.match(sql, /create or replace function public\.join_game_session/);
});

test('access hardening keeps the three wallet types separate', () => {
  const sql = read('supabase/migrations/202612120004_lumora_access_hardening.sql');
  assert.match(sql, /revoke insert, update, delete on public\.game_sessions/);
  assert.match(sql, /respond_friend_request/);
  assert.match(sql, /'ludo_coins',100/);
  assert.match(sql, /'domino_coins',100/);
  assert.match(sql, /'paid_coins',0/);
});

test('platform UI connects to actual service helpers rather than demo room cards', () => {
  const html = read('src/index.html');
  const platform = read('src/platform.js');
  assert.match(html, /id="create-live-room"/);
  assert.match(html, /id="chat-create"/);
  assert.match(platform, /requestLiveKitToken/);
  assert.match(platform, /createDirectConversation/);
  assert.match(platform, /sendPaidGift/);
});

test('gift seed migration provides a starter catalogue without touching wallet balances', () => {
  const sql = read('supabase/migrations/202612120005_seed_gift_catalog.sql');
  assert.match(sql, /وردة لومورا/);
  assert.match(sql, /تاج ملكي/);
  assert.match(sql, /coin_price/);
  assert.doesNotMatch(sql, /wallets|wallet_transactions/);
});

test('access policies prevent client-side approval and privileged initial states', () => {
  const sql = read('supabase/migrations/202612120004_lumora_access_hardening.sql');
  assert.match(sql, /status='pending'/);
  assert.match(sql, /grant insert\(owner_id,title,description,max_seats,is_private\)/);
  assert.match(sql, /grant insert\(name,owner_id\)/);
  assert.match(sql, /kind<>'system'/);
});

test('gift transaction repair uses valid PL/pgSQL declarations and no escaped newline tokens', () => {
  const sql = read('supabase/migrations/202612120006_lumora_gift_transaction_repair.sql');
  assert.match(sql, /declare\s+gift_row[\s\S]*total_cost bigint[\s\S]*new_balance bigint[\s\S]*transfer_id uuid;/);
  assert.doesNotMatch(sql, /\\n/);
  assert.match(sql, /kind = 'paid_coins'/);
  assert.match(sql, /for share/);
  assert.match(sql, /grant execute on function public\.send_gift/);
});

test('social graph migration exposes follow and block RPCs with message blocking', () => {
  const sql = read('supabase/migrations/202612120007_lumora_social_graph.sql');
  assert.match(sql, /create table public\.user_follows/);
  assert.match(sql, /create table public\.user_blocks/);
  assert.match(sql, /create or replace function public\.follow_user/);
  assert.match(sql, /create or replace function public\.block_user/);
  assert.match(sql, /as restrictive for insert/);
});
test('Ludo engine validates turns, dice and token movement on the server', () => {
  const sql = read('supabase/migrations/202612120008_lumora_ludo_engine.sql');
  assert.match(sql, /create or replace function public\.start_ludo_game/);
  assert.match(sql, /create or replace function public\.roll_ludo_dice/);
  assert.match(sql, /create or replace function public\.move_ludo_token/);
  assert.match(sql, /not your turn/);
  assert.match(sql, /a six is required to leave the yard/);
  assert.match(sql, /status = 'finished'/);
});

test('block enforcement bypasses member RLS safely and prevents blocked direct chats', () => {
  const sql = read('supabase/migrations/202612120009_lumora_block_enforcement_fix.sql');
  assert.match(sql, /conversation_has_blocked_peer/);
  assert.match(sql, /security definer/);
  assert.match(sql, /is_blocked_between\(auth\.uid\(\), p_other_user\)/);
});

test('Domino engine stores private hands and validates server-side moves', () => {
  const sql = read('supabase/migrations/202612120010_lumora_domino_engine.sql');
  assert.match(sql, /create table public\.domino_private_hands/);
  assert.match(sql, /using \(user_id = auth\.uid\(\)\)/);
  assert.match(sql, /create or replace function public\.start_domino_game/);
  assert.match(sql, /create or replace function public\.play_domino_tile/);
  assert.match(sql, /tile does not match right end/);
  assert.match(sql, /create or replace function public\.draw_domino_tile/);
});

test('report and agency workflows enforce staff-only moderation and approval', () => {
  const sql = read('supabase/migrations/202612120011_lumora_reports_agencies_admin.sql');
  assert.match(sql, /create or replace function public\.submit_report/);
  assert.match(sql, /create or replace function public\.review_report/);
  assert.match(sql, /not public\.has_staff_role\(\)/);
  assert.match(sql, /create or replace function public\.apply_for_agency/);
  assert.match(sql, /create or replace function public\.review_agency_application/);
});

test('agency approval queue is restricted to staff', () => {
  const sql = read('supabase/migrations/202612120011_lumora_reports_agencies_admin.sql');
  assert.match(sql, /create or replace function public\.list_pending_agency_applications/);
  assert.match(sql, /if auth\.uid\(\) is null or not public\.has_staff_role\(\)/);
});

test('Ludo board state is readable only by authenticated session players', () => {
  const sql = read('supabase/migrations/202612120008_lumora_ludo_engine.sql');
  assert.match(sql, /create or replace function public\.get_ludo_state/);
  assert.match(sql, /not a player in this game/);
});


test('media storage migration separates public avatars from private conversation media', () => {
  const sql = read('supabase/migrations/202612120012_lumora_media_storage.sql');
  assert.match(sql, /lumora-avatars/);
  assert.match(sql, /lumora-chat-media/);
  assert.match(sql, /conversation members read chat media/);
  assert.match(sql, /members upload chat media as themselves/);
  assert.match(sql, /conversation_has_blocked_peer/);
  assert.match(sql, /storage\.foldername\(name\)/);
});

test('client media helpers validate file type and size and use signed URLs for private chat media', () => {
  const auth = read('src/auth.js');
  assert.match(auth, /export async function uploadProfileAvatar/);
  assert.match(auth, /export async function uploadConversationMedia/);
  assert.match(auth, /15 \* 1024 \* 1024/);
  assert.match(auth, /createSignedUrl\(path, ttl\)/);
  assert.match(auth, /contentType: file\.type/);
});


test('initial transaction migration is syntactically prepared before later gift repair', () => {
  const sql = read('supabase/migrations/202612120003_lumora_transactions_chat_games.sql');
  const giftFunction = sql.slice(sql.indexOf('create or replace function public.send_gift'));
  assert.match(giftFunction, /declare\s+gift_row public\.gifts%rowtype;\s+total_cost bigint;/);
  assert.doesNotMatch(giftFunction, /\\\\n/);
  assert.doesNotMatch(giftFunction, /declare\s+gift_row[^;]*;\s*declare\s+total_cost/);
});


test('conversation media is uploaded and persisted as a private message attachment', () => {
  const auth = read('src/auth.js');
  const platform = read('src/platform.js');
  const html = read('src/index.html');
  assert.match(auth, /sendConversationMediaMessage/);
  assert.match(auth, /media_path: uploaded\.path/);
  assert.match(auth, /select\("id,sender_id,kind,body,media_path,created_at"\)/);
  assert.match(platform, /createConversationMediaUrl/);
  assert.match(platform, /chat-media-send/);
  assert.match(html, /id="chat-media-file"/);
  assert.match(html, /id="chat-media-send"/);
});

test('initial transaction migration contains a real line break before idempotency validation', () => {
  const sql = read('supabase/migrations/202612120003_lumora_transactions_chat_games.sql');
  assert.doesNotMatch(sql, /\\\\n  if p_idempotency_key/);
  assert.match(sql, /p_quantity>100 then raise exception 'invalid quantity'; end if;\n  if p_idempotency_key/);
});


test('profile avatar upload is available from the authenticated account screen', () => {
  const auth = read('src/auth.js');
  const html = read('src/index.html');
  assert.match(auth, /export async function uploadProfileAvatar/);
  assert.match(html, /id="profile-avatar-file"/);
  assert.match(html, /id="profile-avatar-upload"/);
  assert.match(html, /uploadProfileAvatar\(file\)/);
  assert.match(html, /profile\.avatar_url/);
});


test('PK battles, progression and payment settlement are server-authoritative', () => {
  const sql = read('supabase/migrations/202612120013_lumora_pk_progression_payments.sql');
  assert.match(sql, /create table public\.pk_battles/);
  assert.match(sql, /create table public\.pk_battle_members/);
  assert.match(sql, /p_team_size not in \(4,8\)/);
  assert.match(sql, /create or replace function public\.award_user_xp/);
  assert.match(sql, /create table public\.progression_events/);
  assert.match(sql, /create table public\.payment_orders/);
  assert.match(sql, /auth\.role\(\)<>'service_role'/);
  assert.match(sql, /public\.apply_wallet_delta/);
  assert.match(sql, /revoke all on function public\.settle_payment_order/);
});


test('PK UI is connected to authenticated server-side battle RPCs', () => {
  const html = read('src/index.html');
  const platform = read('src/platform.js');
  const sql = read('supabase/migrations/202612120013_lumora_pk_progression_payments.sql');
  assert.match(html, /id="pk-create"/);
  assert.match(html, /id="pk-join"/);
  assert.match(html, /id="pk-start"/);
  assert.match(platform, /rpc\("create_pk_battle"/);
  assert.match(platform, /rpc\("join_pk_battle"/);
  assert.match(platform, /rpc\("start_pk_battle"/);
  assert.match(sql, /both teams must be full before start/);
});


test('PK and payment migration has balanced PL/pgSQL dollar delimiters', () => {
  const sql = read('supabase/migrations/202612120013_lumora_pk_progression_payments.sql');
  assert.doesNotMatch(sql, /as \$(?:\r?\n)declare/);
  assert.doesNotMatch(sql, /end \$;/);
  assert.equal((sql.match(/\$\$/g) || []).length % 2, 0);
  assert.match(sql, /create or replace function public\.start_pk_battle[\s\S]*?end \$\$;/);
  assert.match(sql, /alter table public\.memberships add column grant_reference text unique/);
});

test('payment and membership operations reject idempotency-key reuse with changed data', () => {
  const sql = read('supabase/migrations/202612120013_lumora_pk_progression_payments.sql');
  assert.match(sql, /idempotency key already used with different order details/);
  assert.match(sql, /membership reference already used/);
  assert.match(sql, /order already settled with a different provider payment/);
  assert.match(sql, /verified provider payment id is required/);
  assert.match(sql, /score idempotency key reused with different event/);
  assert.match(sql, /XP idempotency key reused with different event/);
});


test('Domino migration prevents drawing while the opening board is empty', () => {
  const sql = read('supabase/migrations/202612120014_lumora_domino_draw_validation.sql');
  assert.match(sql, /jsonb_array_length\(board\)=0/);
  assert.match(sql, /play any tile to open the board before drawing/);
  assert.match(sql, /you must play a matching tile before drawing/);
  assert.match(sql, /for update/);
  assert.match(sql, /revoke all on function public\.draw_domino_tile\(uuid\) from public,anon/);
});


test('PK settlement is service-role only, locks the battle and settles from server scores', () => {
  const sql = read('supabase/migrations/202612120015_lumora_pk_settlement.sql');
  assert.match(sql, /auth\.role\(\)<>'service_role'/);
  assert.match(sql, /for update/);
  assert.match(sql, /team_a_score>battle_row\.team_b_score/);
  assert.match(sql, /team_b_score>battle_row\.team_a_score/);
  assert.match(sql, /status='settled'/);
  assert.match(sql, /if battle_row\.status='settled' then[\s\S]*?return battle_row\.winner_team/);
  assert.match(sql, /revoke all on function public\.settle_pk_battle\(uuid\) from public,anon,authenticated/);
});


test('Admin wallet controls support any user wallet with staff-only audited grants and deductions', () => {
  const sql = read('supabase/migrations/202612120016_lumora_admin_wallet_controls.sql');
  const auth = read('src/auth.js');
  const platform = read('src/platform.js');
  const html = read('src/index.html');
  assert.match(sql, /not public\.has_staff_role\(\)/);
  assert.match(sql, /public\.apply_wallet_delta/);
  assert.match(sql, /wallet\.admin_adjusted/);
  assert.match(sql, /idempotency key already used with different adjustment details/);
  assert.match(sql, /revoke all on function public\.admin_adjust_wallet[\s\S]*?from public, anon/);
  assert.match(sql, /grant execute on function public\.admin_adjust_wallet[\s\S]*?to authenticated/);
  assert.match(auth, /rpc\("admin_adjust_wallet"/);
  assert.match(platform, /adminAdjustWallet/);
  assert.match(html, /id="admin-wallet-user"/);
  assert.match(html, /id="admin-wallet-kind"/);
  assert.match(html, /id="admin-wallet-action"/);
  assert.match(html, /id="admin-wallet-adjust"/);
});


test('Staff wallet account search is permission-gated and connected to account selection UI', () => {
  const sql = read('supabase/migrations/202612120017_lumora_admin_account_search.sql');
  const auth = read('src/auth.js');
  const platform = read('src/platform.js');
  const html = read('src/index.html');
  assert.match(sql, /not public\.has_staff_role\(\)/);
  assert.match(sql, /p\.username ilike/);
  assert.match(sql, /p\.display_name ilike/);
  assert.match(sql, /limit 20/);
  assert.match(sql, /revoke all on function public\.admin_search_wallet_targets[\s\S]*?from public, anon/);
  assert.match(auth, /rpc\("admin_search_wallet_targets"/);
  assert.match(platform, /adminSearchWalletTargets/);
  assert.match(html, /id="admin-wallet-search-query"/);
  assert.match(html, /id="admin-wallet-search-results"/);
});


test('LiveKit token endpoint requires secure transport, configured secrets, UUID rooms and exact app origin', () => {
  const edge = read('supabase/functions/livekit-token/index.ts');
  assert.match(edge, /APP_ORIGIN/);
  assert.match(edge, /Origin not allowed/);
  assert.match(edge, /LIVEKIT_API_SECRET/);
  assert.match(edge, /protocol !== "wss:"/);
  assert.match(edge, /Invalid room id/);
  assert.match(edge, /room\.status !== "live"/);
  assert.match(edge, /membershipError \|\| !membership/);
  assert.match(edge, /ttl: "15m"/);
  assert.match(edge, /canPublish: \["host", "moderator", "speaker"\]/);
  assert.match(edge, /Request body too large/);
});


test('new-user provisioning generates valid unique usernames and creates default wallets safely', () => {
  const sql = read('supabase/migrations/202612120018_lumora_safe_user_provisioning.sql');
  assert.match(sql, /create or replace function public\.handle_new_user/);
  assert.match(sql, /regexp_replace/);
  assert.match(sql, /char_length\(requested_username\) < 3/);
  assert.match(sql, /substr\(replace\(new\.id::text, '-', ''\), 1, 16\)/);
  assert.match(sql, /on conflict \(id\) do nothing/);
  assert.match(sql, /'paid_coins', 0/);
  assert.match(sql, /'ludo_coins', 100/);
  assert.match(sql, /'domino_coins', 100/);
});


test('block relationship helper cannot be used to probe another account', () => {
  const sql = read('supabase/migrations/202612120019_lumora_block_probe_guard.sql');
  assert.ok(sql.includes('auth.uid() is null or p_user_id is distinct from auth.uid()'));
  assert.ok(sql.includes('then false'));
  assert.ok(sql.includes('cm.user_id <> auth.uid()'));
  assert.ok(sql.includes('revoke all on function public.conversation_has_blocked_peer(uuid, uuid) from public, anon'));
  assert.ok(sql.includes('grant execute on function public.conversation_has_blocked_peer(uuid, uuid) to authenticated'));
});


test('block-check helper requires caller membership before inspecting conversation peers', () => {
  const sql = read('supabase/migrations/202612120020_lumora_block_probe_membership_guard.sql');
  assert.match(sql, /p_user_id is distinct from auth\.uid\(\)/);
  assert.match(sql, /caller_membership\.conversation_id = p_conversation_id/);
  assert.match(sql, /caller_membership\.user_id = auth\.uid\(\)/);
  assert.match(sql, /peer_membership\.user_id <> auth\.uid\(\)/);
  assert.match(sql, /security definer[\s\S]*?set search_path = public/);
});


test('LiveKit Edge Function source contains valid line breaks and enforces origin configuration', () => {
  const edge = read('supabase/functions/livekit-token/index.ts');
  assert.doesNotMatch(edge, /\\\\n/);
  assert.match(edge, /if \(origin && !configuredOrigin\) \{\n    return response/);
  assert.match(edge, /const allowedOrigins = new Set\(\[configuredOrigin, "https:\/\/localhost"\]/);
  assert.match(edge, /!allowedOrigins\.has\(origin\)/);
});


test('Supabase client normalizes project URLs and rejects missing credentials', () => {
  const source = read('src/supabase.js');
  assert.match(source, /new URL\(configuredUrl\.trim\(\)\)/);
  assert.match(source, /supabaseUrl = parsed\.origin/);
  assert.match(source, /Supabase JS expects the project root URL/);
  assert.match(source, /VITE_SUPABASE_PUBLISHABLE_KEY/);
});
