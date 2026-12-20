import { Capacitor } from '@capacitor/core';
import { createClient } from '@supabase/supabase-js';

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const key = (
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
  import.meta.env.VITE_SUPABASE_ANON_KEY
) as string | undefined;

const native = Capacitor.isNativePlatform();

const validUrl = Boolean(
  url &&
  url.startsWith('https://') &&
  url.endsWith('.supabase.co')
);

export const configured = Boolean(
  validUrl &&
  key &&
  !key.includes('YOUR_PROJECT') &&
  !key.includes('YOUR_SUPABASE')
);

export const supabase = configured
  ? createClient(url!, key!, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: !native,
        ...(native ? { flowType: 'pkce' as const } : {})
      }
    })
  : null;
