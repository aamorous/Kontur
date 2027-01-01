// Device.java — what Android says about the device beyond jni.c's few
// questions (engine:system's system.device): asked from the game's thread
// through JNI, at most once a second. Built into classes.dex with TextBox.
package engine;

import android.app.Activity;
import android.app.ActivityManager;
import android.graphics.Insets;
import android.graphics.Color;
import android.graphics.Rect;
import android.graphics.drawable.ColorDrawable;
import android.os.Build;
import android.view.DisplayCutout;
import android.view.RoundedCorner;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsAnimation;
import android.view.WindowManager;
import android.view.Window;
import android.view.WindowInsetsController;
import android.view.accessibility.AccessibilityManager;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.WeakHashMap;
import java.lang.ref.WeakReference;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.media.AudioManager;
import android.net.Uri;
import android.os.PowerManager;
import android.util.DisplayMetrics;
import android.view.Display;
import android.widget.Toast;
import java.nio.charset.StandardCharsets;
import java.util.Locale;

public final class Device {
    // A NativeActivity can have a project-specific launcher. Keep permission
    // callbacks in a transient, headless fragment owned by the current Activity.
    private static volatile int micRequest = -1;
    private static volatile WeakReference<Activity> micOwner = new WeakReference<>(null);

    public static final class MicPermission extends android.app.Fragment {
        @Override public void onRequestPermissionsResult(int code, String[] permissions, int[] grants) {
            if (code != 7302) return;
            Activity owner = getActivity();
            if (owner != null && micOwner.get() == owner) {
                micRequest = grants.length > 0 && grants[0] == android.content.pm.PackageManager.PERMISSION_GRANTED ? 1 : -1;
            }
            if (isAdded()) getFragmentManager().beginTransaction().remove(this).commitAllowingStateLoss();
        }
    }

    /** 1 granted, 0 waiting for Android, -1 unavailable/denied. Querying never prompts. */
    public static int microphonePermission(Activity activity, boolean ask) {
        String permission = android.Manifest.permission.RECORD_AUDIO;
        if (activity.checkSelfPermission(permission) == android.content.pm.PackageManager.PERMISSION_GRANTED)
            return 1;
        if (micOwner.get() == activity && micRequest == 0) return 0;
        if (!ask) return -1;
        micOwner = new WeakReference<>(activity);
        micRequest = 0;
        activity.runOnUiThread(() -> {
            try {
                if (activity.isFinishing() || activity.isDestroyed()) {
                    micRequest = -1;
                    return;
                }
                MicPermission fragment = new MicPermission();
                activity.getFragmentManager().beginTransaction().add(fragment, "kontur-mic").commitNow();
                fragment.requestPermissions(new String[]{permission}, 7302);
            } catch (RuntimeException e) {
                micRequest = -1;
            }
        });
        return micRequest;
    }

    private static native void nativeScreenEdges(float[] values);
    private static WeakReference<Activity> screenActivity = new WeakReference<>(null);
    private static float[] screenGeometry;
    private static NavigationReserve navigationReserve;
    private static int headerGestureHeightDp;
    private static Rect headerGestureExclusion;
    private static final WeakHashMap<Window, Boolean> inputStatusWindows = new WeakHashMap<>();
    private static InputBars inputBars;

    public static void showStatusDuringTextInput(Activity activity) {
        inputStatusWindows.put(activity.getWindow(), true);
    }

    private static boolean showsInputStatus(Window window) {
        if (inputBarsAppearance(window) < 0) return false;
        Activity activity = inputBars.activity.get();
        if (activity == null || !inputStatusWindows.containsKey(activity.getWindow())) return false;
        Window editor = inputBars.editor.get();
        if (editor != activity.getWindow() || Build.VERSION.SDK_INT < 30) return true;
        WindowInsets insets = editor.getDecorView().getRootWindowInsets();
        return insets != null && insets.isVisible(WindowInsets.Type.ime());
    }
    private static ImeBarsTransition imeBarsTransition;
    private static final WeakHashMap<Window, Integer> navigationColors = new WeakHashMap<>();
    private static final WeakHashMap<Window, Integer> systemBarIcons = new WeakHashMap<>();
    private static final WeakHashMap<Window, Boolean> stableStatusWindows = new WeakHashMap<>();
    private static final WeakHashMap<Window, Boolean> systemBarsWindows = new WeakHashMap<>();
    private static final WeakHashMap<Window, Boolean> deferredKeyboardWindows = new WeakHashMap<>();

    private static final class InputBars {
        final WeakReference<Activity> activity;
        final WeakReference<Window> editor;
        final int appearance;

        InputBars(Activity activity, Window editor, boolean light) {
            this.activity = new WeakReference<>(activity);
            this.editor = new WeakReference<>(editor);
            appearance = light ? WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS : 0;
        }
    }

    @android.annotation.TargetApi(30)
    private static final class ImeBarsTransition extends WindowInsetsAnimation.Callback {
        private final WeakReference<Activity> owner;
        private final Runnable restore = this::finishTransition;
        private WindowInsetsAnimation animation;
        private InputBars deferred;

        ImeBarsTransition(Activity activity) {
            super(DISPATCH_MODE_CONTINUE_ON_SUBTREE);
            owner = new WeakReference<>(activity);
        }

        private View decor() {
            Activity activity = owner.get();
            return activity == null || activity.isDestroyed() ? null : activity.getWindow().getDecorView();
        }

        private boolean keyboardVisible(View view) {
            WindowInsets insets = view.getRootWindowInsets();
            return insets != null && (insets.isVisible(WindowInsets.Type.ime()) ||
                insets.getInsets(WindowInsets.Type.ime()).bottom > 0);
        }

        boolean activeFor(WindowInsetsController controller) {
            View view = decor();
            return animation != null && view != null && view.getWindowInsetsController() == controller;
        }

        void cancelRestore() {
            deferred = null;
            View view = decor();
            if (view != null) {
                view.removeCallbacks(restore);
                if (animation != null) scheduleRestore(view);
            }
        }

        boolean deferRestore(InputBars input) {
            View view = decor();
            if (view == null || !view.isAttachedToWindow() || (animation == null && !keyboardVisible(view)))
                return false;
            deferred = input;
            scheduleRestore(view);
            return true;
        }

        private void scheduleRestore(View view) {
            view.removeCallbacks(restore);
            long duration = animation == null ? 0 : animation.getDurationMillis();
            view.postDelayed(restore, Math.max(650, duration + 150));
        }

        private void finishTransition() {
            if (imeBarsTransition != this) return;
            InputBars input = deferred;
            animation = null;
            cancelRestore();
            if (input != null) {
                restoreInputBars(input);
            } else {
                Activity activity = owner.get();
                View view = decor();
                if (activity != null && view != null && view.isAttachedToWindow() && view.hasWindowFocus())
                    keepFullscreen(activity.getWindow());
            }
        }

        @Override public void onPrepare(WindowInsetsAnimation motion) {
            if ((motion.getTypeMask() & WindowInsets.Type.ime()) == 0) return;
            Activity activity = owner.get();
            if (activity != null && systemBarsWindows.containsKey(activity.getWindow())) return;
            animation = motion;
            View view = decor();
            // An interrupted IME animation need not deliver onEnd. Bound the
            // period during which it can suppress a fullscreen request.
            if (view != null) scheduleRestore(view);
        }

        @Override public WindowInsets onProgress(WindowInsets insets, List<WindowInsetsAnimation> running) {
            return insets;
        }

        @Override public void onEnd(WindowInsetsAnimation motion) {
            if (motion != animation) return;
            animation = null;
            View view = decor();
            if (view != null && (deferred == null || !keyboardVisible(view))) finishTransition();
        }
    }

    public static void setWindowPalette(Activity activity, int background, int navigation) {
        activity.runOnUiThread(() -> {
            if (activity.isDestroyed() || activity.isFinishing()) return;
            Window window = activity.getWindow();
            navigationColors.put(window, navigation);
            window.setBackgroundDrawable(new ColorDrawable(background));
            keepFullscreen(window);
        });
    }

    public static void setSystemBarIcons(Activity activity, boolean darkStatus, boolean darkNavigation) {
        activity.runOnUiThread(() -> {
            if (activity.isDestroyed() || activity.isFinishing()) return;
            Window window = activity.getWindow();
            systemBarIcons.put(window, (darkStatus ? 1 : 0) | (darkNavigation ? 2 : 0));
            applySystemBarIcons(window);
        });
    }

    @SuppressWarnings("deprecation")
    private static void applySystemBarIcons(Window window) {
        Integer appearance = systemBarIcons.get(window);
        if (appearance == null) return;
        View view = window.getDecorView();
        // Android owns the navigation controls during text input. The top bar
        // is still over this window's app surface.
        boolean navigation = inputBarsAppearance(window) < 0 &&
            (Build.VERSION.SDK_INT < 30 || view.getRootWindowInsets() == null ||
                !view.getRootWindowInsets().isVisible(WindowInsets.Type.ime()));
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController controller = view.getWindowInsetsController();
            if (controller == null) return;
            int status = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS;
            int nav = navigation ? WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS : 0;
            int mask = status | nav;
            int value = ((appearance & 1) != 0 ? status : 0) | ((appearance & 2) != 0 ? nav : 0);
            if ((controller.getSystemBarsAppearance() & mask) != value)
                controller.setSystemBarsAppearance(value, mask);
        } else {
            int status = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            int nav = navigation ? View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR : 0;
            int before = view.getSystemUiVisibility();
            int after = (before & ~(status | nav)) | ((appearance & 1) != 0 ? status : 0) |
                ((appearance & 2) != 0 ? nav : 0);
            if (before != after) view.setSystemUiVisibility(after);
        }
    }

    public static void stabilizeStatusBar(Activity activity) {
        activity.runOnUiThread(() -> {
            if (activity.isDestroyed() || activity.isFinishing()) return;
            Window window = activity.getWindow();
            // Some HyperOS builds repaint the cutout when the status bar and
            // keyboard animate together. Use one status-bar mode for the window.
            stableStatusWindows.put(window, true);
            keepFullscreen(window);
        });
    }

    /** Keeps the normal system bars available over an edge-to-edge native surface. */
    public static void showSystemBars(Activity activity) {
        setSystemBarsVisible(activity, true);
    }

    /** Switch a running window between normal menus and an immersive surface.
     * The window keeps the selected mode across focus and orientation changes. */
    public static void setSystemBarsVisible(Activity activity, boolean visible) {
        activity.runOnUiThread(() -> {
            if (activity.isDestroyed() || activity.isFinishing()) return;
            Window window = activity.getWindow();
            if (visible) systemBarsWindows.put(window, true);
            else systemBarsWindows.remove(window);
            keepFullscreen(window);
            if (screenActivity.get() == activity) window.getDecorView().requestApplyInsets();
        });
    }

    /** A floating window can open over an existing IME without becoming its input target. */
    public static boolean deferKeyboardUntilTextInput(Window window, boolean defer) {
        int flag = WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM;
        if (defer) {
            deferredKeyboardWindows.put(window, true);
            window.addFlags(flag);
        } else if (deferredKeyboardWindows.remove(window) != null) {
            window.clearFlags(flag);
            return true;
        }
        return false;
    }

    /** Rasterize a single missing symbol locally. Does not need a window,
     * an Activity reference, storage permissions or a download. */
    public static int[] glyph(int code, int side) {
        if (!Character.isValidCodePoint(code) || (code >= 0xd800 && code <= 0xdfff)
                || side < 8 || side > 128) return null;
        String value = new String(Character.toChars(code));
        android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
        paint.setColor(Color.WHITE);
        paint.setTextSize(side);
        if (!paint.hasGlyph(value)) return null;
        Rect bounds = new Rect();
        paint.getTextBounds(value, 0, value.length(), bounds);
        int extent = Math.max(bounds.width(), bounds.height());
        if (extent < 1) return null;
        paint.setTextSize(side * (side - 4f) / extent);
        paint.getTextBounds(value, 0, value.length(), bounds);
        android.graphics.Bitmap tile = android.graphics.Bitmap.createBitmap(side, side, android.graphics.Bitmap.Config.ARGB_8888);
        try {
            android.graphics.Canvas canvas = new android.graphics.Canvas(tile);
            canvas.drawText(value, Math.round(side * 0.5f - bounds.exactCenterX()),
                    Math.round(side * 0.5f - bounds.exactCenterY()), paint);
            int[] colors = new int[side * side];
            tile.getPixels(colors, 0, side, 0, 0, side, side);
            return colors;
        } finally {
            tile.recycle();
        }
    }

    public static boolean setClipboard(Activity activity, byte[] utf8) {
        ClipboardManager clipboard = activity.getSystemService(ClipboardManager.class);
        if (clipboard == null)
            return false;
        String text = new String(utf8, StandardCharsets.UTF_8);
        // Cut can delete its source only after Android accepted the text.
        try {
            clipboard.setPrimaryClip(ClipData.newPlainText("Text", text));
            ClipData actual = clipboard.getPrimaryClip();
            if (actual == null || actual.getItemCount() != 1)
                return false;
            CharSequence copied = actual.getItemAt(0).getText();
            return copied != null && text.contentEquals(copied);
        } catch (RuntimeException error) {
            return false;
        }
    }

    public static String getClipboard(Activity activity) {
        ClipboardManager clipboard = activity.getSystemService(ClipboardManager.class);
        ClipData clip = clipboard == null ? null : clipboard.getPrimaryClip();
        if (clip == null || clip.getItemCount() == 0)
            return "";
        CharSequence text = clip.getItemAt(0).getText();
        if (text == null)
            return "";
        String value = text.toString();
        // Native consumers expect a complete NUL-terminated UTF-8 string.
        if (value.indexOf(0) >= 0 || value.length() > 65535 ||
            value.length() > 65535 / 3 && value.getBytes(StandardCharsets.UTF_8).length > 65535)
            return "";
        return value;
    }

    public static boolean openHttps(Activity activity, byte[] bytes) {
        if (bytes == null || bytes.length == 0 || bytes.length > 8192 ||
            activity.isFinishing() || activity.isDestroyed())
            return false;
        Uri uri = Uri.parse(new String(bytes, StandardCharsets.UTF_8));
        String host = uri.getHost();
        if (!"https".equals(uri.getScheme()) || host == null || host.isEmpty() || uri.getUserInfo() != null)
            return false;
        Intent intent = new Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE);
        activity.runOnUiThread(() -> {
            if (activity.isFinishing() || activity.isDestroyed())
                return;
            try {
                // Launch the implicit intent directly so Android's package visibility
                // rules do not hide an otherwise available browser.
                activity.startActivity(intent);
            } catch (android.content.ActivityNotFoundException | SecurityException error) {
                Toast.makeText(activity, "Не удалось открыть ссылку в браузере", Toast.LENGTH_SHORT).show();
            }
        });
        return true;
    }

    // Android reports physical horizontal DPI separately from its user-scaled
    // density. Some devices omit or corrupt it; fall back to Android's 160dpi
    // density baseline instead of treating NaN/infinity as a window dimension.
    private static float horizontalPixelsPerMillimetre(float xdpi, float density) {
        float dpi = xdpi;
        if (Float.isNaN(dpi) || Float.isInfinite(dpi) || dpi < 50 || dpi > 1600) {
            float scale = density;
            if (Float.isNaN(scale) || Float.isInfinite(scale) || scale < 0.25f || scale > 10)
                scale = 1;
            dpi = scale * DisplayMetrics.DENSITY_DEFAULT;
        }
        return dpi / 25.4f;
    }

    /** Give a compact app header priority over overridable system gestures.
     * Android keeps mandatory gestures, including its notification-shade edge.
     * This is not kiosk mode and cannot disable the system notification panel.
     */
    public static void protectHeaderGestures(Activity activity, int heightDp) {
        activity.runOnUiThread(() -> {
            watchScreen(activity);
            headerGestureHeightDp = Math.max(0, heightDp);
            View decor = activity.getWindow().getDecorView();
            updateHeaderGestureExclusion(decor, decor.getRootWindowInsets());
        });
    }

    // HyperOS on POCO F7 can leave a transient overlay on screen while the
    // window still sees hidden insets. Use an observable swipe reveal here.
    private static boolean timedSwipeBars() {
        return Build.VERSION.SDK_INT >= 35 && (("onyx".equalsIgnoreCase(Build.DEVICE) && usesXiaomiInputBars()) ||
            "25053PC47G".equalsIgnoreCase(Build.MODEL) || "25053PC47I".equalsIgnoreCase(Build.MODEL) ||
            "POCO F7".equalsIgnoreCase(Build.MODEL));
    }

    private static final class TransientStatusRestore implements Runnable {
        private final Activity activity;
        private final View decor;
        private int attempts;

        TransientStatusRestore(Activity activity, View decor) {
            this.activity = activity;
            this.decor = decor;
        }

        void schedule() {
            decor.removeCallbacks(this);
            attempts = 0;
            int delay = 1500;
            if (timedSwipeBars()) {
                AccessibilityManager manager =
                    activity.getSystemService(AccessibilityManager.class);
                delay = manager == null ? 2250 : manager.getRecommendedTimeoutMillis(2250,
                    AccessibilityManager.FLAG_CONTENT_CONTROLS);
            }
            decor.postDelayed(this, delay);
        }

        @Override public void run() {
            if (screenActivity.get() != activity || activity.isDestroyed() || !decor.isAttachedToWindow() ||
                !decor.hasWindowFocus()) return;
            Window window = activity.getWindow();
            if (showsInputStatus(window) || systemBarsWindows.containsKey(window)) return;
            if (Build.VERSION.SDK_INT >= 30) {
                WindowInsets insets = decor.getRootWindowInsets();
                if (insets == null || !revealed(insets) ||
                    hasStableStatusBar(window) || (insets.isVisible(WindowInsets.Type.ime()) &&
                    inputBarsAppearance(window) < 0)) return;
            } else if ((decor.getSystemUiVisibility() & View.SYSTEM_UI_FLAG_FULLSCREEN) != 0) {
                return;
            }
            // Some system UIs return focus before handing back control of the
            // bar. An ignored hide can leave it visible without another inset event.
            keepFullscreen(window);
            decor.requestApplyInsets();
            if (++attempts < 3) decor.postDelayed(this, 1500);
        }

        static boolean revealed(WindowInsets insets) {
            return insets.isVisible(WindowInsets.Type.statusBars()) ||
                (timedSwipeBars() && !insets.isVisible(WindowInsets.Type.ime()) &&
                    insets.isVisible(WindowInsets.Type.navigationBars()));
        }
    }

    /** Observe physical window geometry once; no Java calls during rendering. */
    public static void watchScreen(Activity activity) {
        watchScreen(activity, false);
    }

    public static void watchScreen(Activity activity, boolean stableNavigation) {
        activity.runOnUiThread(() -> {
            if (screenActivity.get() == activity)
                return;
            screenActivity = new WeakReference<>(activity);
            screenGeometry = null;
            navigationReserve = stableNavigation ? new NavigationReserve() : null;
            headerGestureHeightDp = 0;
            headerGestureExclusion = null;
            View decor = activity.getWindow().getDecorView();
            if (Build.VERSION.SDK_INT >= 30) {
                imeBarsTransition = new ImeBarsTransition(activity);
                decor.setWindowInsetsAnimationCallback(imeBarsTransition);
            }
            TransientStatusRestore restoreStatusBar = new TransientStatusRestore(activity, decor);
            if (Build.VERSION.SDK_INT < 30) {
                decor.setOnSystemUiVisibilityChangeListener(flags -> {
                    decor.removeCallbacks(restoreStatusBar);
                    if ((flags & View.SYSTEM_UI_FLAG_FULLSCREEN) == 0)
                        restoreStatusBar.schedule();
                });
            }
            keepFullscreen(activity.getWindow());
            decor.getViewTreeObserver().addOnWindowFocusChangeListener(focused -> {
                KeyboardDiagnostics.onWindowChanged(activity);
                decor.removeCallbacks(restoreStatusBar);
                if (focused && screenActivity.get() == activity) {
                    keepFullscreen(activity.getWindow());
                    decor.requestApplyInsets();
                    restoreStatusBar.schedule();
                }
            });
            decor.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
                private boolean keyboardVisible;
                private boolean statusVisible;

                @Override public WindowInsets onApplyWindowInsets(View view, WindowInsets insets) {
                    publishScreen(view, insets);
                    KeyboardDiagnostics.onWindowChanged(activity);
                    if (Build.VERSION.SDK_INT >= 30) {
                        boolean keyboard = insets.isVisible(WindowInsets.Type.ime());
                        boolean status = TransientStatusRestore.revealed(insets);
                        // IME can change the window's layout as well as bar visibility.
                        // Restore the whole window policy after the inset dispatch.
                        if (!systemBarsWindows.containsKey(activity.getWindow()) &&
                            (keyboard != keyboardVisible || (keyboard && status && !statusVisible))) {
                            view.post(() -> {
                                if (screenActivity.get() == activity && view.isAttachedToWindow() && view.hasWindowFocus())
                                    keepFullscreen(activity.getWindow());
                            });
                        }
                        boolean transientStatus = !keyboard || inputBarsAppearance(activity.getWindow()) >= 0;
                        if (status && transientStatus && (!statusVisible || keyboard != keyboardVisible)) {
                            // Let transient bars and IME transitions settle before
                            // retrying a status bar left visible by the system.
                            restoreStatusBar.schedule();
                        } else if (!transientStatus || !status) {
                            view.removeCallbacks(restoreStatusBar);
                        }
                        if (keyboard != keyboardVisible && systemBarsWindows.containsKey(activity.getWindow())) {
                            view.post(() -> {
                                if (screenActivity.get() == activity && view.isAttachedToWindow())
                                    applySystemBarIcons(activity.getWindow());
                            });
                        }
                        keyboardVisible = keyboard;
                        statusVisible = status;
                    }
                    return view.onApplyWindowInsets(insets);
                }
            });
            decor.addOnLayoutChangeListener((view, l, t, r, b, ol, ot, oright, ob) -> {
                publishScreen(view, view.getRootWindowInsets());
                KeyboardDiagnostics.onWindowChanged(activity);
            });
            publishScreen(decor, decor.getRootWindowInsets());
            decor.requestApplyInsets();
        });
    }

    @SuppressWarnings("deprecation")
    private static void updateHeaderGestureExclusion(View view, WindowInsets insets) {
        if (Build.VERSION.SDK_INT < 29 || !view.isAttachedToWindow() ||
            view.getWidth() <= 0 || view.getHeight() <= 0)
            return;
        Insets mandatory = insets == null ? Insets.NONE : insets.getMandatorySystemGestureInsets();
        int left = Math.min(view.getWidth(), Math.max(0, mandatory.left));
        int top = Math.min(view.getHeight(), Math.max(0, mandatory.top));
        int right = Math.max(left, view.getWidth() - Math.max(0, mandatory.right));
        int bottom = Math.min(view.getHeight() - Math.max(0, mandatory.bottom),
            Math.round(headerGestureHeightDp * view.getResources().getDisplayMetrics().density));
        Rect next = right > left && bottom > top ? new Rect(left, top, right, bottom) : null;
        if (next == null ? headerGestureExclusion == null : next.equals(headerGestureExclusion))
            return;
        headerGestureExclusion = next;
        // A 48dp header stays below Android's 200dp-per-side exclusion budget.
        // Never cover the whole screen or its mandatory navigation regions.
        view.setSystemGestureExclusionRects(next == null ? Collections.emptyList() : Collections.singletonList(next));
    }

    private static final class ImmersiveBars {
        private static final int TYPES = WindowInsets.Type.statusBars() | WindowInsets.Type.navigationBars();
        private static final int STATUS_APPEARANCE = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS;
        private static final WeakHashMap<WindowInsetsController, Boolean> OBSERVED = new WeakHashMap<>();
        private static final WeakHashMap<WindowInsetsController, Integer> PREVIOUS_APPEARANCE = new WeakHashMap<>();
        private static final WeakHashMap<WindowInsetsController, Boolean> STABLE_STATUS = new WeakHashMap<>();
        private static final WindowInsetsController.OnControllableInsetsChangedListener ON_CONTROL = (controller, types) -> {
            int bars = types & TYPES;
            if (bars != 0) setVisible(controller, bars);
        };

        private static void setVisible(WindowInsetsController controller, int bars) {
            if (PREVIOUS_APPEARANCE.containsKey(controller)) {
                // The IME owns the navigation controls while text is being entered.
                int navigation = bars & WindowInsets.Type.navigationBars();
                if (navigation != 0) controller.show(navigation);
                bars &= ~navigation;
            }
            int status = bars & WindowInsets.Type.statusBars();
            if (status != 0 && STABLE_STATUS.containsKey(controller)) {
                controller.show(status);
                bars &= ~status;
            }
            if (bars != 0 && (imeBarsTransition == null || !imeBarsTransition.activeFor(controller)))
                controller.hide(bars);
        }

        static void restore(WindowInsetsController controller) {
            if (OBSERVED.remove(controller) == null) return;
            controller.removeOnControllableInsetsChangedListener(ON_CONTROL);
            STABLE_STATUS.remove(controller);
            Integer previous = PREVIOUS_APPEARANCE.remove(controller);
            if (previous != null) controller.setSystemBarsAppearance(previous, STATUS_APPEARANCE);
            controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_BARS_BY_SWIPE);
            controller.show(TYPES);
        }

        static void apply(WindowInsetsController controller, int inputAppearance, boolean stableStatus) {
            if (stableStatus) STABLE_STATUS.put(controller, true);
            else STABLE_STATUS.remove(controller);
            if (inputAppearance >= 0) {
                PREVIOUS_APPEARANCE.putIfAbsent(controller, controller.getSystemBarsAppearance() & STATUS_APPEARANCE);
                controller.setSystemBarsAppearance(inputAppearance, STATUS_APPEARANCE);
            } else {
                Integer previous = PREVIOUS_APPEARANCE.remove(controller);
                if (previous != null) controller.setSystemBarsAppearance(previous, STATUS_APPEARANCE);
            }
            controller.setSystemBarsBehavior(timedSwipeBars() && !stableStatus && inputAppearance < 0
                ? WindowInsetsController.BEHAVIOR_SHOW_BARS_BY_SWIPE
                : WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            // Android can hand control of a bar back to the window after an IME transition.
            if (OBSERVED.put(controller, true) == null)
                controller.addOnControllableInsetsChangedListener(ON_CONTROL);
            setVisible(controller, TYPES);
        }
    }

    static int inputBarsAppearance(Window window) {
        InputBars input = inputBars;
        Activity activity = input == null ? null : input.activity.get();
        return activity != null && (window == activity.getWindow() || window == input.editor.get()) ? input.appearance : -1;
    }

    public static void beginTextInput(Activity activity, Window editor, boolean light) {
        if (activity.isDestroyed()) return;
        Window owner = activity.getWindow();
        if (owner == editor && systemBarsWindows.containsKey(owner)) return;
        if (Build.VERSION.SDK_INT >= 30 && imeBarsTransition != null && imeBarsTransition.owner.get() == activity)
            imeBarsTransition.cancelRestore();
        View decor = owner.getDecorView();
        WindowInsets insets = decor.getRootWindowInsets();
        if (inputStatusWindows.containsKey(owner) || (screenActivity.get() == activity && !hasStableStatusBar(owner) && inputCutoutTop(insets) > 0)) {
            // Reserve the cutout and prepare IME navigation before the keyboard animates.
            Integer palette = navigationColors.get(owner);
            boolean lightIconsBackground = editor == owner && palette != null ? Color.luminance(palette) > 0.5f : light;
            inputBars = new InputBars(activity, editor, lightIconsBackground);
            keepFullscreen(owner);
            publishScreen(decor, insets);
        } else if (owner == editor) {
            keepFullscreen(owner);
        }
    }

    public static void endTextInput(Activity activity, Window editor) {
        InputBars input = inputBars;
        if (input == null || input.activity.get() != activity || input.editor.get() != editor) return;
        if (Build.VERSION.SDK_INT >= 30 && imeBarsTransition != null && imeBarsTransition.owner.get() == activity &&
            imeBarsTransition.deferRestore(input))
            return;
        restoreInputBars(input);
    }

    private static void restoreInputBars(InputBars input) {
        if (inputBars != input) return;
        inputBars = null;
        Activity activity = input.activity.get();
        Window editor = input.editor.get();
        if (activity == null || activity.isDestroyed()) return;
        Window owner = activity.getWindow();
        if (editor != null && editor != owner && editor.peekDecorView() != null && editor.peekDecorView().isAttachedToWindow())
            keepFullscreen(editor);
        keepFullscreen(owner);
        View decor = owner.getDecorView();
        publishScreen(decor, decor.getRootWindowInsets());
    }

    @SuppressWarnings("deprecation")
    public static void keepFullscreen(Window window) {
        View decor = window.getDecorView();
        WindowManager.LayoutParams attributes = window.getAttributes();
        // ALWAYS on Android 11+ keeps the cutout area in the window even when
        // the keyboard restores the status bar. With SHORT_EDGES, the system
        // could paint a light background over the header next to the camera.
        int cutoutMode = Build.VERSION.SDK_INT >= 30 ? WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS :
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        boolean normalBars = systemBarsWindows.containsKey(window);
        // Before Android 11, ADJUST_NOTHING removes the keyboard from the
        // visible display frame too. With normal bars, request the legacy
        // inset and keep the surface edge-to-edge via the layout flags below.
        // Modern windows use Type.ime() and don't need a layout adjustment.
        int adjust = Build.VERSION.SDK_INT < 30 && normalBars ?
            WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE : WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING;
        int softInputMode = (attributes.softInputMode & ~WindowManager.LayoutParams.SOFT_INPUT_MASK_ADJUST) |
            adjust;
        int flags = (attributes.flags & ~(WindowManager.LayoutParams.FLAG_FORCE_NOT_FULLSCREEN |
            WindowManager.LayoutParams.FLAG_TRANSLUCENT_STATUS | WindowManager.LayoutParams.FLAG_TRANSLUCENT_NAVIGATION |
            WindowManager.LayoutParams.FLAG_FULLSCREEN)) | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN |
            WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS;
        boolean inputStatus = showsInputStatus(window);
        if (Build.VERSION.SDK_INT < 30 && !inputStatus && !normalBars)
            flags |= WindowManager.LayoutParams.FLAG_FULLSCREEN;
        boolean fitInsets = Build.VERSION.SDK_INT >= 30 && (attributes.getFitInsetsTypes() != 0 || attributes.getFitInsetsSides() != 0);
        boolean changeCutout = Build.VERSION.SDK_INT >= 28 && cutoutMode != attributes.layoutInDisplayCutoutMode;
        if (flags != attributes.flags || changeCutout || softInputMode != attributes.softInputMode || fitInsets) {
            attributes.flags = flags;
            if (changeCutout) attributes.layoutInDisplayCutoutMode = cutoutMode;
            attributes.softInputMode = softInputMode;
            if (Build.VERSION.SDK_INT >= 30) {
                attributes.setFitInsetsTypes(0);
                attributes.setFitInsetsSides(0);
            }
            window.setAttributes(attributes);
        }
        // PhoneWindow's screen_simple root still has fitsSystemWindows=true.
        // An IME/status inset can pad that system container and expose its
        // theme background above an otherwise edge-to-edge native surface.
        // Clear only the content container and its system ancestors; app views
        // (including the editor card's safe padding) remain responsible for
        // their own insets. Apply to the owner and editor windows alike.
        View content = window.findViewById(android.R.id.content);
        while (content != null && content != decor) {
            content.setFitsSystemWindows(false);
            content.setPadding(0, 0, 0, 0);
            android.view.ViewParent parent = content.getParent();
            content = parent instanceof View ? (View)parent : null;
        }
        decor.setPadding(0, 0, 0, 0);
        Integer navigation = navigationColors.get(window);
        // On edge-to-edge Android the native surface shows through the top bar.
        // Older releases can paint a matching color through the Window API.
        window.setStatusBarColor(navigation == null || !stableStatusWindows.containsKey(window) ? Color.TRANSPARENT : navigation);
        window.setNavigationBarColor(navigation == null ? Color.TRANSPARENT : navigation);
        if (navigation != null && Build.VERSION.SDK_INT >= 28) window.setNavigationBarDividerColor(navigation);
        boolean lightNavigation = navigation != null && Color.luminance(navigation) > 0.5f;
        // Keep the configured colors when the IME takes control. The default
        // contrast scrim can form a bright band around the navigation area.
        if (Build.VERSION.SDK_INT >= 29) {
            window.setStatusBarContrastEnforced(false);
            window.setNavigationBarContrastEnforced(false);
        }
        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false);
            WindowInsetsController controller = decor.getWindowInsetsController();
            if (controller != null) {
                boolean stableStatus = hasStableStatusBar(window);
                if (navigation != null) {
                    int mask = WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    if (stableStatus) mask |= WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS;
                    controller.setSystemBarsAppearance(lightNavigation ? mask : 0, mask);
                }
                // Normal windows already request visible bars. Reissuing show() when they
                // gain focus or regain inset control can restart the system bar transition.
                if (normalBars) ImmersiveBars.restore(controller);
                else ImmersiveBars.apply(controller, inputBarsAppearance(window), stableStatus || inputStatus);
            }
        } else {
            decor.setSystemUiVisibility(View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN |
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | (inputStatus ?
                    (inputBarsAppearance(window) != 0 ? View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR : 0) :
                    (normalBars ? 0 : View.SYSTEM_UI_FLAG_FULLSCREEN |
                        View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY)) |
                (lightNavigation ? View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR : 0));
        }
        applySystemBarIcons(window);
    }

    static int keyboardTopInset(WindowInsets insets) {
        if (insets == null || Build.VERSION.SDK_INT < 30)
            return 0;
        int type = WindowInsets.Type.ime();
        Insets keyboard = insets.getInsets(type);
        if (!insets.isVisible(type) && keyboard.bottom == 0 && keyboard.top == 0)
            return 0;
        int top = keyboard.top;
        if (Build.VERSION.SDK_INT >= 34)
            top = Math.max(top, insets.getInsets(WindowInsets.Type.systemOverlays()).top);
        return Math.max(top, inputCutoutTop(insets));
    }

    private static boolean usesXiaomiInputBars() {
        String maker = Build.MANUFACTURER;
        return Build.VERSION.SDK_INT >= 35 && ("Xiaomi".equalsIgnoreCase(maker) ||
            "POCO".equalsIgnoreCase(maker) || "Redmi".equalsIgnoreCase(maker));
    }

    private static boolean hasStableStatusBar(Window window) {
        return usesXiaomiInputBars() && stableStatusWindows.containsKey(window);
    }

    private static int inputCutoutTop(WindowInsets insets) {
        if (insets == null || !usesXiaomiInputBars()) return 0;
        DisplayCutout cutout = insets.getDisplayCutout();
        return cutout == null ? 0 : cutout.getSafeInsetTop();
    }

    static int publishedKeyboardTop(Activity activity) {
        return screenActivity.get() == activity && screenGeometry != null ? (int)screenGeometry[24] : 0;
    }

    private static int keyboardTopForScreen(Window window, WindowInsets insets) {
        int top = keyboardTopInset(insets);
        if (showsInputStatus(window)) top = Math.max(top, statusTop(insets));
        if (Build.VERSION.SDK_INT >= 30 && insets != null && inputBarsAppearance(window) >= 0 &&
            (!inputStatusWindows.containsKey(window) || inputBars.editor.get() != window || insets.isVisible(WindowInsets.Type.ime()))) {
            // Reserve the band even if the unfocused Activity never receives
            // a dispatch for the dialog's IME insets.
            top = Math.max(top, Math.max(inputCutoutTop(insets), insets.getInsets(WindowInsets.Type.statusBars()).top));
        }
        return top;
    }

    @SuppressWarnings("deprecation")
    private static int statusTop(WindowInsets insets) {
        if (insets == null) return 0;
        if (Build.VERSION.SDK_INT >= 30)
            return insets.getInsets(WindowInsets.Type.statusBars()).top;
        return insets.getSystemWindowInsetTop();
    }

    @SuppressWarnings("deprecation")
    private static int reservedStatusTop(View view, WindowInsets insets) {
        if (insets == null) {
            int height = view.getResources().getIdentifier("status_bar_height", "dimen", "android");
            return height == 0 ? 0 : view.getResources().getDimensionPixelSize(height);
        }
        if (Build.VERSION.SDK_INT >= 30) {
            int types = WindowInsets.Type.statusBars();
            if (Build.VERSION.SDK_INT >= 34)
                types |= WindowInsets.Type.systemOverlays();
            return insets.getInsetsIgnoringVisibility(types).top;
        }
        return insets.getStableInsetTop();
    }

    private static int legacyCornerRadius(View view) {
        android.content.res.Resources resources = view.getResources();
        int radius = 0;
        for (String dimension : new String[]{"rounded_corner_radius", "rounded_corner_radius_top", "rounded_corner_radius_bottom"}) {
            int resource = resources.getIdentifier(dimension, "dimen", "android");
            if (resource != 0)
                radius = Math.max(radius, resources.getDimensionPixelSize(resource));
        }
        return radius;
    }

    // Before Android 11 the display frame includes both keyboard and
    // navigation overlap. The first layout of a new editor can receive
    // already consumed insets. A navigation-only frame must never become
    // a keyboard opening followed by a dismissal on the next layout.
    static int legacyKeyboardBottom(int overlap, int editorStable, int windowStable) {
        return overlap > Math.max(editorStable, windowStable) ? overlap : 0;
    }

    // Some releases keep the full three-button frame in the mandatory gesture
    // and tappable sources even when the navigation window is hidden. A gesture
    // handle has no matching button area. Do not guess its size from density.
    static int navigationBottom(int visible, int stable, int mandatory, int tappable, boolean reserve) {
        if (reserve) return Math.max(stable, mandatory);
        if (visible == 0 && stable > 0 && tappable == stable && mandatory == stable) return 0;
        return Math.max(visible, mandatory);
    }

    // When System UI recreates its navigation window, even the insets that
    // ignore visibility can momentarily be empty. Only windows that opted
    // into a stable reservation keep the measured row, and only at this size.
    static final class NavigationReserve {
        private int width, height;
        private final float[] last = new float[3];

        void apply(int w, int h, float[] edges) {
            if (width == w && height == h && edges[1] == 0 && edges[2] == 0 && edges[3] == 0) {
                System.arraycopy(last, 0, edges, 1, 3);
            } else {
                width = w;
                height = h;
                System.arraycopy(edges, 1, last, 0, 3);
            }
        }
    }

    @SuppressWarnings("deprecation")
    private static void publishScreen(View view, WindowInsets insets) {
        // Rotation briefly detaches/resizes the decor. Do not replace the last
        // usable safe area with a transient empty layout or old Activity data.
        Activity activity = screenActivity.get();
        if (activity == null || view != activity.getWindow().getDecorView() ||
            !view.isAttachedToWindow() || view.getWidth() <= 0 || view.getHeight() <= 0) return;
        updateHeaderGestureExclusion(view, insets);
        float[] next = new float[29]; next[6] = 1;
        DisplayMetrics metrics = view.getResources().getDisplayMetrics();
        next[7] = horizontalPixelsPerMillimetre(metrics.xdpi, metrics.density);
        next[24] = keyboardTopForScreen(activity.getWindow(), insets);
        next[26] = reservedStatusTop(view, insets);
        int status = statusTop(insets);
        next[25] = hasStableStatusBar(activity.getWindow()) || systemBarsWindows.containsKey(activity.getWindow())
            ? Math.max(status, next[26]) : status;
        if (insets != null) {
            boolean reserveNavigation = navigationReserve != null;
            // Reserve visible navigation bars and mandatory gestures, not IME:
            // the native viewport stays fixed while the keyboard covers it.
            if (Build.VERSION.SDK_INT >= 29) {
                Insets gesture = Build.VERSION.SDK_INT >= 30 ? insets.getInsets(WindowInsets.Type.mandatorySystemGestures()) : insets.getMandatorySystemGestureInsets();
                if (Build.VERSION.SDK_INT >= 30) {
                    Insets visible = insets.getInsets(WindowInsets.Type.navigationBars());
                    Insets stable = insets.getInsetsIgnoringVisibility(WindowInsets.Type.navigationBars());
                    int tappable = insets.getInsetsIgnoringVisibility(WindowInsets.Type.tappableElement()).bottom;
                    Insets navigation = reserveNavigation ? stable : visible;
                    next[1] = Math.max(gesture.right, navigation.right);
                    next[2] = navigationBottom(visible.bottom, stable.bottom, gesture.bottom, tappable, reserveNavigation);
                    next[3] = Math.max(gesture.left, navigation.left);
                } else {
                    int stable = insets.getStableInsetBottom();
                    // Android 10 includes the keyboard in the system window inset.
                    int visible = Math.min(stable, insets.getSystemWindowInsetBottom());
                    next[1] = gesture.right;
                    next[2] = navigationBottom(visible, stable, gesture.bottom, insets.getTappableElementInsets().bottom, reserveNavigation);
                    next[3] = gesture.left;
                }
            } else {
                next[1] = insets.getStableInsetRight();
                next[2] = insets.getStableInsetBottom();
                next[3] = insets.getStableInsetLeft();
            }
        }
        if (navigationReserve != null)
            navigationReserve.apply(view.getWidth(), view.getHeight(), next);
        // Keep lateral system controls separate from the display cutout.
        // A floating window can reach the bezel outside the camera's bounds.
        next[27] = next[3];
        next[28] = next[1];
        if (insets != null) {
            DisplayCutout cutout = Build.VERSION.SDK_INT >= 28 ? insets.getDisplayCutout() : null;
            if (cutout != null) {
                next[0] = cutout.getSafeInsetTop();
                next[1] = Math.max(next[1], cutout.getSafeInsetRight());
                next[2] = Math.max(next[2], cutout.getSafeInsetBottom());
                next[3] = Math.max(next[3], cutout.getSafeInsetLeft());
                for (Rect r : cutout.getBoundingRects()) {
                    if (next[5] >= 4 || r.isEmpty())
                        continue;
                    int at = 8 + (int)next[5] * 4;
                    next[at] = r.left;
                    next[at + 1] = r.top;
                    next[at + 2] = r.width();
                    next[at + 3] = r.height();
                    next[5]++;
                }
            }
            if (Build.VERSION.SDK_INT >= 31) {
                for (int position = 0; position < 4; position++) {
                    RoundedCorner corner = insets.getRoundedCorner(position);
                    if (corner != null)
                        next[4] = Math.max(next[4], corner.getRadius());
                }
            }
        }
        if (Build.VERSION.SDK_INT >= 24 && Build.VERSION.SDK_INT < 31 && !activity.isInMultiWindowMode())
            next[4] = legacyCornerRadius(view);
        if (!Arrays.equals(next, screenGeometry)) {
            screenGeometry = next;
            nativeScreenEdges(next);
        }
    }

    // "ru-RU": the language and region the phone is set to.
    public static String language() {
        return Locale.getDefault().toLanguageTag();
    }

    // {dark, inches, refresh Hz, power save, heat, RAM MB, low-RAM device,
    // volume 0..1, silent, screen width, height (pixels, the whole screen)}
    // — -1 (0 for inches, Hz, RAM, the screen) where it can't tell.
    @SuppressWarnings("deprecation")
    public static float[] info(Activity a) {
        float[] v = {-1, 0, 0, -1, -1, 0, -1, -1, -1, 0, 0};
        try {
            int night = a.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK;
            v[0] = night == Configuration.UI_MODE_NIGHT_YES ? 1 : night == Configuration.UI_MODE_NIGHT_NO ? 0
                                                                                                          : -1;
        } catch (Exception e) {
        }
        try {
            Display display = a.getWindowManager().getDefaultDisplay();
            DisplayMetrics m = new DisplayMetrics();
            display.getRealMetrics(m);
            if (m.xdpi > 0 && m.ydpi > 0) {
                double w = m.widthPixels / m.xdpi, h = m.heightPixels / m.ydpi;
                v[1] = (float)Math.sqrt(w * w + h * h);
            }
            v[2] = display.getRefreshRate();
            v[9] = m.widthPixels;
            v[10] = m.heightPixels;
        } catch (Exception e) {
        }
        try {
            PowerManager pm = (PowerManager)a.getSystemService(Context.POWER_SERVICE);
            v[3] = pm.isPowerSaveMode() ? 1 : 0;
            // NONE 0, LIGHT 1, MODERATE 2, SEVERE 3, CRITICAL 4, EMERGENCY 5,
            // SHUTDOWN 6 -> the engine's fine 0, warm 1, hot 2, critical 3
            int t = Build.VERSION.SDK_INT >= 29 ? pm.getCurrentThermalStatus() : 0;
            v[4] = t <= 0 ? 0 : t == 1 ? 1
                            : t <= 3   ? 2
                                       : 3;
        } catch (Exception e) {
        }
        try {
            ActivityManager am = (ActivityManager)a.getSystemService(Context.ACTIVITY_SERVICE);
            ActivityManager.MemoryInfo mi = new ActivityManager.MemoryInfo();
            am.getMemoryInfo(mi);
            v[5] = mi.totalMem / (1024f * 1024f);
            if (am.isLowRamDevice())
                v[6] = 1; // (else the engine judges by the RAM)
        } catch (Exception e) {
        }
        try {
            AudioManager au = (AudioManager)a.getSystemService(Context.AUDIO_SERVICE);
            int max = au.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
            if (max > 0)
                v[7] = au.getStreamVolume(AudioManager.STREAM_MUSIC) / (float)max;
            v[8] = au.getRingerMode() != AudioManager.RINGER_MODE_NORMAL ? 1 : 0;
        } catch (Exception e) {
        }
        return v;
    }
}
