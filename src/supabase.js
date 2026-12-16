import { createClient } from '@supabase/supabase-js';

const configuredUrl = import.meta.env.VITE_SUPABASE_URL;
const supabaseKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;

if (!configuredUrl || !supabaseKey) {
  throw new Error('إعدادات Supabase غير مكتملة: تحقق من VITE_SUPABASE_URL و VITE_SUPABASE_PUBLISHABLE_KEY');
}

let supabaseUrl;
try {
  // Supabase JS expects the project root URL, not /rest/v1 or another API path.
  // Normalize accidental pasted API paths to the project origin to avoid
  // requests such as /rest/v1/rest/v1/rooms.
  const parsed = new URL(configuredUrl.trim());
  if (!['https:', 'http:'].includes(parsed.protocol) || !parsed.hostname) {
    throw new Error('رابط Supabase يجب أن يبدأ بـ https://');
  }
  supabaseUrl = parsed.origin;
} catch (error) {
  throw new Error('رابط Supabase غير صالح. استخدم رابط المشروع فقط مثل https://PROJECT_REF.supabase.co');
}

export const supabase = createClient(supabaseUrl, supabaseKey);
