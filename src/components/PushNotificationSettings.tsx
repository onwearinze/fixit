import { useEffect, useState } from "react";
import { Capacitor } from "@capacitor/core";
import { PushNotifications, type Token } from "@capacitor/push-notifications";
import { supabase } from "../lib/supabase";

function decodeKey(value: string) {
  const padding = "=".repeat((4 - (value.length % 4)) % 4);
  const raw = atob((value + padding).replace(/-/g, "+").replace(/_/g, "/"));
  return Uint8Array.from(raw, (c) => c.charCodeAt(0));
}

export function PushNotificationSettings({
  userId,
  verified,
}: {
  userId: string;
  verified: boolean;
}) {
  const native = Capacitor.isNativePlatform();
  const [supported, setSupported] = useState(false),
    [permission, setPermission] = useState("default"),
    [busy, setBusy] = useState(false),
    [enabled, setEnabled] = useState(false),
    [message, setMessage] = useState(""),
    [nativeToken, setNativeToken] = useState("");
  const publicKey = import.meta.env.VITE_VAPID_PUBLIC_KEY as string | undefined;
  useEffect(() => {
    let live = true;
    if (native) {
      setSupported(true);
      const registration = PushNotifications.addListener(
        "registration",
        async (token: Token) => {
          if (!live || !supabase) return;
          try {
            setNativeToken(token.value);
            const { error } = await supabase
              .from("native_push_tokens")
              .upsert(
                {
                  user_id: userId,
                  token: token.value,
                  platform: Capacitor.getPlatform(),
                },
                { onConflict: "token" },
              );
            if (error) throw error;
            setEnabled(true);
            setPermission("granted");
            setMessage("Native push notifications are enabled on this device.");
          } catch (e) {
            setMessage(
              e instanceof Error
                ? e.message
                : "Could not save this device notification token.",
            );
          }
        },
      );
      const registrationError = PushNotifications.addListener(
        "registrationError",
        (error) => {
          if (live)
            setMessage(
              typeof error === "string"
                ? error
                : "Firebase registration failed. Check the Android Firebase configuration.",
            );
        },
      );
      void Promise.all([registration, registrationError])
        .then(() => PushNotifications.checkPermissions())
        .then((result) => {
          if (live) setPermission(result.receive);
        })
        .catch(() => {});
      return () => {
        live = false;
        void registration.then((l) => l.remove());
        void registrationError.then((l) => l.remove());
      };
    }
    const ok =
      "serviceWorker" in navigator &&
      "PushManager" in window &&
      "Notification" in window;
    setSupported(ok);
    if (ok) setPermission(Notification.permission);
    if (!ok || !supabase)
      return () => {
        live = false;
      };
    (async () => {
      try {
        const reg = await navigator.serviceWorker.ready;
        const sub = await reg.pushManager.getSubscription();
        if (!live) return;
        if (sub) {
          const json = sub.toJSON();
          if (json.endpoint && json.keys?.p256dh && json.keys?.auth) {
            const { error } = await supabase
              .from("push_subscriptions")
              .upsert(
                {
                  user_id: userId,
                  endpoint: json.endpoint,
                  p256dh: json.keys.p256dh,
                  auth: json.keys.auth,
                },
                { onConflict: "endpoint" },
              );
            if (!error) setEnabled(true);
          }
        }
      } catch {}
    })();
    return () => {
      live = false;
    };
  }, [userId, native]);
  async function enable() {
    if (!supabase) {
      setMessage(
        "Notifications are unavailable because the service is not configured.",
      );
      return;
    }
    setBusy(true);
    setMessage("");
    try {
      if (native) {
        let result = await PushNotifications.checkPermissions();
        if (result.receive !== "granted")
          result = await PushNotifications.requestPermissions();
        setPermission(result.receive);
        if (result.receive !== "granted")
          throw new Error(
            "Notification permission was not granted. Enable notifications for FixIt in Android settings.",
          );
        await PushNotifications.register();
        setMessage("Connecting this device to Firebase notifications…");
        return;
      }
      if (!publicKey)
        throw new Error("Web push notifications are not configured.");
      const p = await Notification.requestPermission();
      setPermission(p);
      if (p !== "granted")
        throw new Error(
          "Notification permission was not granted. You can enable it in your browser settings.",
        );
      const reg = await navigator.serviceWorker.ready;
      let sub = await reg.pushManager.getSubscription();
      if (!sub)
        sub = await reg.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: decodeKey(publicKey),
        });
      const json = sub.toJSON();
      if (!json.endpoint || !json.keys?.p256dh || !json.keys?.auth)
        throw new Error(
          "The browser did not provide a complete push subscription.",
        );
      const { error } = await supabase
        .from("push_subscriptions")
        .upsert(
          {
            user_id: userId,
            endpoint: json.endpoint,
            p256dh: json.keys.p256dh,
            auth: json.keys.auth,
          },
          { onConflict: "endpoint" },
        );
      if (error) throw error;
      setEnabled(true);
      const { error: welcomeError } =
        await supabase.functions.invoke("welcome-push");
      setMessage(
        welcomeError
          ? "Push notifications are enabled. Your welcome notification could not be delivered just now."
          : "Push notifications are enabled. Welcome to FixIt 9ja!",
      );
    } catch (e) {
      setMessage(
        e instanceof Error ? e.message : "Could not enable push notifications.",
      );
    } finally {
      setBusy(false);
    }
  }
  async function disable() {
    if (!supabase) return;
    setBusy(true);
    try {
      if (native) {
        if (nativeToken) {
          const { error } = await supabase
            .from("native_push_tokens")
            .delete()
            .eq("user_id", userId)
            .eq("token", nativeToken);
          if (error) throw error;
        }
        setNativeToken("");
        setEnabled(false);
        setMessage(
          "Native push notifications have been disabled for this FixIt account on this device.",
        );
      } else {
        const reg = await navigator.serviceWorker.ready;
        const sub = await reg.pushManager.getSubscription();
        if (sub) {
          await supabase
            .from("push_subscriptions")
            .delete()
            .eq("endpoint", sub.endpoint);
          await sub.unsubscribe();
        }
        setEnabled(false);
        setMessage("Push reminders are disabled on this device.");
      }
    } catch (e) {
      setMessage(
        e instanceof Error
          ? e.message
          : "Could not disable push notifications.",
      );
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="profile-account-card">
      <h4>Push notifications</h4>
      <p>
        {verified
          ? "Receive important FixIt community updates on this device."
          : "Enable reminders so FixIt can notify you to complete locality verification and explain how to do it."}
      </p>
      {!supported ? (
        <small className="muted">
          This device does not support push notifications.
        </small>
      ) : permission === "denied" ? (
        <small className="muted">
          Notifications are blocked. Enable them in your device or browser
          settings.
        </small>
      ) : (
        <button
          className={
            enabled ? "btn btn-outline btn-small" : "btn btn-primary btn-small"
          }
          disabled={busy || (!enabled && !native && !publicKey)}
          onClick={() => void (enabled ? disable() : enable())}
        >
          {busy
            ? "Please wait…"
            : enabled
              ? "Disable push reminders"
              : "Enable push reminders"}
        </button>
      )}
      {message && (
        <small className="muted" role="status">
          {message}
        </small>
      )}
    </div>
  );
}
