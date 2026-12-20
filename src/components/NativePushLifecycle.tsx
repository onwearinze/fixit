import { useEffect } from 'react';
import { Capacitor } from '@capacitor/core';
import { PushNotifications, type Token } from '@capacitor/push-notifications';
import { LocalNotifications } from '@capacitor/local-notifications';
import { supabase } from '../lib/supabase';

export const NATIVE_PUSH_OPT_IN_KEY = 'fixit_native_push_opt_in';
export const NATIVE_PUSH_TOKEN_KEY = 'fixit_native_push_token';
export const NATIVE_PUSH_SAVED_EVENT = 'fixit-native-push-token-saved';

const CHANNEL_ID = 'fixit_updates';

export function NativePushLifecycle() {
  useEffect(() => {
    if (!Capacitor.isNativePlatform() || !supabase) return;

    let active = true;
    let currentUserId: string | null = null;
    let pendingToken: string | null = null;

    const optedOut = () =>
      localStorage.getItem(NATIVE_PUSH_OPT_IN_KEY) === 'disabled';

    const saveToken = async (token: string) => {
      pendingToken = token;

      if (!active || !currentUserId || !supabase || optedOut()) return;

      const { error } = await supabase
        .from('native_push_tokens')
        .upsert(
          {
            user_id: currentUserId,
            token,
            platform: Capacitor.getPlatform(),
          },
          { onConflict: 'token' },
        );

      if (error) {
        console.error('FixIt FCM token save failed:', error);
        return;
      }

      localStorage.setItem(NATIVE_PUSH_TOKEN_KEY, token);

      window.dispatchEvent(
        new CustomEvent(NATIVE_PUSH_SAVED_EVENT, {
          detail: { userId: currentUserId, token },
        }),
      );
    };

    const initialize = async () => {
      try {
        await PushNotifications.createChannel({
          id: CHANNEL_ID,
          name: 'FixIt updates',
          description: 'Important FixIt community notifications',
          importance: 5,
          visibility: 1,
          sound: 'default',
          vibration: true,
        });

        await LocalNotifications.createChannel({
          id: CHANNEL_ID,
          name: 'FixIt updates',
          description: 'Important FixIt community notifications',
          importance: 5,
          sound: 'default',
          vibration: true,
        });
      } catch (error) {
        console.warn('FixIt notification channel setup:', error);
      }

      const registration = await PushNotifications.addListener(
        'registration',
        (token: Token) => {
          void saveToken(token.value);
        },
      );

      const registrationError = await PushNotifications.addListener(
        'registrationError',
        (error) => {
          console.error('FixIt FCM registration failed:', error);
        },
      );

      const received = await PushNotifications.addListener(
        'pushNotificationReceived',
        async (notification) => {
          if (!active) return;

          try {
            const permission = await LocalNotifications.checkPermissions();
            if (permission.display !== 'granted') return;

            await LocalNotifications.schedule({
              notifications: [{
                id: Math.floor(Date.now() % 2147483647),
                title: notification.title || 'FixIt',
                body: notification.body || 'You have a new FixIt update.',
                channelId: CHANNEL_ID,
                schedule: { at: new Date(Date.now() + 250) },
                extra: notification.data,
              }],
            });
          } catch (error) {
            console.error('FixIt foreground notification display failed:', error);
          }
        },
      );

      const action = await PushNotifications.addListener(
        'pushNotificationActionPerformed',
        (event) => {
          const target = event.notification.data?.url;

          if (
            typeof target === 'string' &&
            target.startsWith('https://fixit9ja.org')
          ) {
            window.location.href = target;
          }
        },
      );

      const { data: { session } } = await supabase!.auth.getSession();
      currentUserId = session?.user?.id ?? null;

      const auth = supabase!.auth.onAuthStateChange((_event, session) => {
        currentUserId = session?.user?.id ?? null;
        if (pendingToken && !optedOut()) void saveToken(pendingToken);
      });

      if (pendingToken && !optedOut()) void saveToken(pendingToken);

      try {
        const permission = await PushNotifications.checkPermissions();

        // Preserve existing behaviour for users who already granted permission.
        // An explicit in-app opt-out always takes precedence.
        if (permission.receive === 'granted' && !optedOut()) {
          await PushNotifications.register();
        }
      } catch (error) {
        console.error('FixIt native push startup registration:', error);
      }

      return () => {
        void registration.remove();
        void registrationError.remove();
        void received.remove();
        void action.remove();
        auth.data.subscription.unsubscribe();
      };
    };

    let cleanup: (() => void) | undefined;

    void initialize().then((stop) => {
      cleanup = stop;
      if (!active) stop();
    }).catch((error) => {
      console.error('FixIt native push initialization failed:', error);
    });

    return () => {
      active = false;
      cleanup?.();
    };
  }, []);

  return null;
}
