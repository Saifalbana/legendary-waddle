import { requireSupabase } from './supabase.js';

export async function signUp(email, password, username) {
  const client = requireSupabase();
  const { data, error } = await client.auth.signUp({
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
  const client = requireSupabase();
  const { data, error } = await client.auth.signInWithPassword({
    email,
    password
  });

  if (error) throw error;
  return data;
}

export async function signOut() {
  const client = requireSupabase();
  const { error } = await client.auth.signOut();
  if (error) throw error;
}

export async function getCurrentUser() {
  const client = requireSupabase();
  const { data, error } = await client.auth.getSession();
  if (error) throw error;
  return data.session?.user ?? null;
}

export async function getProfile(userId) {
  const client = requireSupabase();
  const { data, error } = await client
    .from('profiles')
    .select('id, username, display_name, avatar_url, coins')
    .eq('id', userId)
    .maybeSingle();

  if (error) throw error;
  return data;
}

export async function testLiveKitToken(roomName = 'lumora-test') {
  const client = requireSupabase();
  const { data, error } = await client.functions.invoke('livekit-token', {
    body: { roomName }
  });

  if (error) throw error;
  if (!data?.token || !data?.url) {
    throw new Error('لم يتم استلام بيانات LiveKit كاملة');
  }

  return {
    connected: true,
    roomName: data.roomName || roomName,
    url: data.url,
    token: data.token
  };
}
