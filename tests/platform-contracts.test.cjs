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
