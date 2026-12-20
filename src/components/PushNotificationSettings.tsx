import { useEffect, useState } from "react";
import { Capacitor } from "@capacitor/core";
import { PushNotifications } from "@capacitor/push-notifications";
import { supabase } from "../lib/supabase";
import {
  NATIVE_PUSH_OPT_IN_KEY,
  NATIVE_PUSH_TOKEN_KEY,
  NATIVE_PUSH_SAVED_EVENT,
} from "./NativePushLifecycle";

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
  const [supported, setSupported] = useState(false);
  const [permission, setPermission] = useState("default");
  const [busy, setBusy] = useState(false);
  const [enabled, setEnabled] = useState(false);
  const [message, setMessage] = useState("");
  const [nativeToken, setNativeToken] = useState("");

  const publicKey = import.meta.env.VITE_VAPID_PUBLIC_KEY as string | undefined;

  useEffect(() => {
    let live = true;

    if (native) {
      setSupported(true);

      const refreshNativeStatus = async () => {
        try {
          const result = await PushNotifications.checkPermissions();
          if (!live) return;

          setPermission(result.receive);

          const token = localStorage.getItem(NATIVE_PUSH_TOKEN_KEY) || "";
          setNativeToken(token);

          if (result.receive !== "granted" || !token) {
            setEnabled(false);
            return;
          }

          const { data, error } = await supabase!
            .from("native_push_tokens")
            .select("token")
            .eq("user_id", userId)
            .eq("token", token)
            .maybeSingle();

          if (!live) return;
          if (error) throw error;

          const optedOut =
            localStorage.getItem(NATIVE_PUSH_OPT_IN_KEY) === "disabled";

          setEnabled(!!data && !optedOut);
        } catch (error) {
          if (live) {
            console.error("FixIt native notification status:", error);
            setEnabled(false);
          }
        }
      };

      const handleSaved = (event: Event) => {
        const detail = (event as CustomEvent).detail;
        if (detail?.userId !== userId || !detail?.token) return;

        setNativeToken(detail.token);
        setEnabled(true);
        setPermission("granted");
        setMessage("Native push notifications are enabled on this device.");
      };

      window.addEventListener(NATIVE_PUSH_SAVED_EVENT, handleSaved);
      void refreshNativeStatus();

      return () => {
        live = false;
        window.removeEventListener(NATIVE_PUSH_SAVED_EVENT, handleSaved);
      };
    }

    const ok =
      "serviceWorker" in navigator &&
      "PushManager" in window &&
      "Notification" in window;

    setSupported(ok);

    if (ok) setPermission(Notification.permission);

    if (!ok || !supabase) {
      return () => {
        live = false;
      };
    }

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

            if (!error && live) setEnabled(true);
          }
        } else if (live) {
          setEnabled(false);
        }
      } catch {
        if (live) setEnabled(false);
      }
    })();

    return () => {
      live = false;
    };
  }, [userId, native]);

  async function enable() {
    if (!supabase) {
      setMessage("Notifications are unavailable because the service is not configured.");
      return;
    }

    setBusy(true);
    setMessage("");

    try {
      if (native) {
        let result = await PushNotifications.checkPermissions();

        if (result.receive !== "granted") {
          result = await PushNotifications.requestPermissions();
        }

        setPermission(result.receive);

        if (result.receive !== "granted") {
          throw new Error(
            "Notification permission was not granted. Enable notifications for FixIt in Android settings.",
          );
        }

        // Clear the opt-out before asking the global lifecycle to register.
        localStorage.setItem(NATIVE_PUSH_OPT_IN_KEY, "enabled");

        await PushNotifications.register();

        setMessage("Connecting this device to FixIt notifications…");
        return;
      }

      if (!publicKey) {
        throw new Error("Web push notifications are not configured.");
      }

      const p = await Notification.requestPermission();
      setPermission(p);

      if (p !== "granted") {
        throw new Error(
          "Notification permission was not granted. You can enable it in your browser settings.",
        );
      }

      const reg = await navigator.serviceWorker.ready;
      let sub = await reg.pushManager.getSubscription();

      if (!sub) {
        sub = await reg.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: decodeKey(publicKey),
        });
      }

      const json = sub.toJSON();

      if (!json.endpoint || !json.keys?.p256dh || !json.keys?.auth) {
        throw new Error("The browser did not provide a complete push subscription.");
      }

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
    setMessage("");

    try {
      if (native) {
        // Set opt-out first so the lifecycle cannot immediately re-register.
        localStorage.setItem(NATIVE_PUSH_OPT_IN_KEY, "disabled");

        const token =
          nativeToken || localStorage.getItem(NATIVE_PUSH_TOKEN_KEY) || "";

        if (token) {
          const { error } = await supabase
            .from("native_push_tokens")
            .delete()
            .eq("user_id", userId)
            .eq("token", token);

          if (error) throw error;
        }

        setNativeToken("");
        setEnabled(false);

        setMessage(
          "FixIt notifications are disabled on this device. Android notification permission remains unchanged.",
        );
      } else {
        const reg = await navigator.serviceWorker.ready;
        const sub = await reg.pushManager.getSubscription();

        if (sub) {
          const { error } = await supabase
            .from("push_subscriptions")
            .delete()
            .eq("endpoint", sub.endpoint);

          if (error) throw error;
          await sub.unsubscribe();
        }

        setEnabled(false);
        setMessage("Push reminders are disabled on this device.");
      }
    } catch (e) {
      setMessage(
        e instanceof Error ? e.message : "Could not disable push notifications.",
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
          Notifications are blocked. Enable them in your device or browser settings.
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
