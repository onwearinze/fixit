import { App as NativeApp } from '@capacitor/app';
import { Browser } from '@capacitor/browser';
import { Capacitor } from '@capacitor/core';
import { supabase } from './supabase';

const CALLBACK_PROTOCOL = 'org.fixit9ja.mobile:';
const CALLBACK_HOST = 'auth';
const CALLBACK_PATH = '/callback';

export async function registerNativeAuthCallback(): Promise<void> {
  if (!Capacitor.isNativePlatform() || !supabase) return;
  const client = supabase;

  await NativeApp.addListener('appUrlOpen', async ({ url }) => {
    let callback: URL;
    try {
      callback = new URL(url);
    } catch {
      return;
    }

    if (
      callback.protocol !== CALLBACK_PROTOCOL ||
      callback.hostname !== CALLBACK_HOST ||
      callback.pathname !== CALLBACK_PATH
    ) return;

    const oauthError =
      callback.searchParams.get('error_description') ||
      callback.searchParams.get('error');

    if (oauthError) {
      console.error('Native OAuth callback failed:', oauthError);
      await Browser.close().catch(() => undefined);
      return;
    }

    const code = callback.searchParams.get('code');
    if (!code) {
      console.error('Native OAuth callback did not include an authorization code.');
      await Browser.close().catch(() => undefined);
      return;
    }

    const { error } = await client.auth.exchangeCodeForSession(code);
    if (error) {
      console.error('Could not complete native OAuth sign-in:', error.message);
    }

    await Browser.close().catch(() => undefined);
  });
}
