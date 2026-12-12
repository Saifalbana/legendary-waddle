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
    .select('id, username, display_name, avatar_url, coins')
    .eq('id', userId)
    .single();

  if (error) throw error;
  return data;
}
export async function testLiveKitToken() {
  const { data, error } = await supabase.functions.invoke(
    'livekit-token',
    {
      body: { roomName: 'lumora-test' }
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
    tokenReceived: Boolean(data.token)
  };
}

