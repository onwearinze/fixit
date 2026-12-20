import React from 'react';
import ReactDOM from 'react-dom/client';
import { Capacitor, SystemBars, SystemBarsStyle } from '@capacitor/core';
import { SplashScreen } from '@capacitor/splash-screen';
import { registerNativeAuthCallback } from './lib/nativeAuth';
import { NativePushLifecycle } from './components/NativePushLifecycle';
import App from './App';
import './styles.css';

void registerNativeAuthCallback().catch((error) => {
  console.error('Native authentication callback setup failed:', error);
});

if (
  !Capacitor.isNativePlatform() &&
  'serviceWorker' in navigator &&
  import.meta.env.PROD
) {
  window.addEventListener('load', () => {
    navigator.serviceWorker
      .register(`${import.meta.env.BASE_URL}sw.js`)
      .catch(console.error);
  });
}

function NativeStartup() {
  React.useEffect(() => {
    if (!Capacitor.isNativePlatform()) return;

    let active = true;

    const initialize = async () => {
      try {
        await SystemBars.setStyle({ style: SystemBarsStyle.Light });
        await SystemBars.show();
      } catch (error) {
        console.error('FixIt native system bar initialization:', error);
      }

      window.setTimeout(() => {
        if (active) {
          void SplashScreen.hide().catch(error =>
            console.error('FixIt splash screen dismissal:', error)
          );
        }
      }, 1000);
    };

    void initialize();

    return () => {
      active = false;
    };
  }, []);

  return <><NativePushLifecycle /><App /></>;
}

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <NativeStartup />
  </React.StrictMode>
);
