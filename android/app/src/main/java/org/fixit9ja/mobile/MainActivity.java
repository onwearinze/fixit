package org.fixit9ja.mobile;

import android.graphics.Color;
import android.os.Bundle;
import android.view.View;
import android.view.Window;

import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;

import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        Window window = getWindow();

        // Explicitly manage system-bar insets.
        WindowCompat.setDecorFitsSystemWindows(window, false);

        window.setStatusBarColor(Color.WHITE);
        window.setNavigationBarColor(Color.WHITE);

        WindowInsetsControllerCompat controller =
            WindowCompat.getInsetsController(
                window,
                window.getDecorView()
            );

        controller.setAppearanceLightStatusBars(true);
        controller.setAppearanceLightNavigationBars(true);

        if (android.os.Build.VERSION.SDK_INT >= 29) {
            window.setStatusBarContrastEnforced(false);
            window.setNavigationBarContrastEnforced(false);
        }

        View content = findViewById(android.R.id.content);

        if (content != null) {
            content.setBackgroundColor(Color.WHITE);

            final int left = content.getPaddingLeft();
            final int top = content.getPaddingTop();
            final int right = content.getPaddingRight();
            final int bottom = content.getPaddingBottom();

            final int systemTypes =
                WindowInsetsCompat.Type.systemBars()
                | WindowInsetsCompat.Type.displayCutout();

            ViewCompat.setOnApplyWindowInsetsListener(
                content,
                (view, windowInsets) -> {

                    Insets insets =
                        windowInsets.getInsets(systemTypes);

                    view.setPadding(
                        left + insets.left,
                        top + insets.top,
                        right + insets.right,
                        bottom + insets.bottom
                    );

                    // Prevent duplicate system-bar padding in children,
                    // while preserving keyboard and other insets.
                    return new WindowInsetsCompat.Builder(windowInsets)
                        .setInsets(systemTypes, Insets.NONE)
                        .build();
                }
            );

            ViewCompat.requestApplyInsets(content);
        }
    }
}
