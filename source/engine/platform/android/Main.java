package org.kontur.qet.kengine;

import android.app.AlertDialog;
import android.app.NativeActivity;
import android.content.pm.ActivityInfo;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.ViewTreeObserver;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;
import engine.Device;
import engine.TextBox;
import java.nio.charset.StandardCharsets;

/** Default launcher for apps that use the engine's native lifecycle. */
public final class Main extends NativeActivity {
    static { System.loadLibrary("main"); }

    private boolean engineBack;
    private Runnable unregisterBack;
    private volatile boolean presented;

    // Keep Android's starting window while NativeActivity owns the main
    // surface. Surface callbacks still run during layout. The first
    // submitted native frame releases the draw from the render thread.
    private void waitForFirstFrame() {
        View decor = getWindow().getDecorView();
        decor.getViewTreeObserver().addOnPreDrawListener(new ViewTreeObserver.OnPreDrawListener() {
            @Override public boolean onPreDraw() {
                if (!presented) return false;
                decor.getViewTreeObserver().removeOnPreDrawListener(this);
                return true;
            }
        });
    }

    private native void nativeBack();
    private native void nativeText(byte[] text);
    private native void nativeEdited(int request, boolean accepted, byte[] text);

    // platform.edit_value / edit_text are also available to games without
    // a custom Activity. Keep modal requests separate from the inline IME.
    private AlertDialog prompt;

    public void requestText() {
        requestValue(new byte[0], new byte[0], 0, 4095, 0);
    }

    public void requestValue(byte[] initial, byte[] caption, int flags, int maxUtf8Bytes, int request) {
        runOnUiThread(() -> {
            if (isFinishing() || isDestroyed()) return;
            if (prompt != null) {
                prompt.dismiss();
                prompt = null;
            }
            try {
                prompt = TextBox.prompt(this, initial, caption, flags, maxUtf8Bytes, (dialog, value) -> {
                    if (dialog != prompt || isFinishing() || isDestroyed()) return;
                    prompt = null;
                    if (request != 0)
                        nativeEdited(request, value != null, value);
                    else if (value != null)
                        nativeText(value);
                });
                prompt.show();
            } catch (RuntimeException failure) {
                if (prompt != null) prompt.dismiss();
                prompt = null;
                if (request != 0) nativeEdited(request, false, null);
            }
        });
    }

    @Override protected void onCreate(Bundle state) {
        boolean waitForFrame = false;
        // Select visible bars before NativeActivity starts the window thread.
        // Requesting them again after each focus event restarts their animation.
        try {
            ApplicationInfo info = getPackageManager().getApplicationInfo(
                getPackageName(), PackageManager.GET_META_DATA);
            if (info.metaData != null && info.metaData.getBoolean("org.kontur.showSystemBars", false))
                Device.showSystemBars(this);
            if (info.metaData != null)
                waitForFrame = info.metaData.getBoolean("org.kontur.waitForFirstFrame", false);
        } catch (PackageManager.NameNotFoundException unavailable) {
            // Keep the launcher's default window policy.
        }
        super.onCreate(state);
        if (waitForFrame) waitForFirstFrame();
        try {
            ActivityInfo info = getPackageManager().getActivityInfo(getComponentName(), PackageManager.GET_META_DATA);
            engineBack = info.metaData != null && info.metaData.getBoolean("org.kontur.backNavigation", false);
        } catch (PackageManager.NameNotFoundException unavailable) {
            // Leave Back to Android when the launcher metadata is unavailable.
        }
        if (engineBack && Build.VERSION.SDK_INT >= 33) registerBack();
    }

    @android.annotation.TargetApi(33)
    private void registerBack() {
        OnBackInvokedDispatcher dispatcher = getOnBackInvokedDispatcher();
        OnBackInvokedCallback callback = this::onBackPressed;
        dispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
        unregisterBack = () -> dispatcher.unregisterOnBackInvokedCallback(callback);
    }

    @Override @SuppressWarnings("deprecation")
    public void onBackPressed() {
        if (!engineBack) {
            super.onBackPressed();
        } else if (!TextBox.dismissForBack(this)) {
            nativeBack();
        }
    }

    @Override protected void onDestroy() {
        if (unregisterBack != null) {
            unregisterBack.run();
            unregisterBack = null;
        }
        if (prompt != null) {
            prompt.dismiss();
            prompt = null;
        }
        super.onDestroy();
    }

    public void startupComplete() {
        presented = true;
    }

    public void showStartupError(byte[] message) {
        startupComplete();
        final String text = new String(message, StandardCharsets.UTF_8);
        runOnUiThread(() -> new AlertDialog.Builder(this)
            .setTitle(getApplicationInfo().loadLabel(getPackageManager()))
            .setMessage(text)
            .setPositiveButton(android.R.string.ok, (dialog, which) -> finish())
            .show());
    }
}
