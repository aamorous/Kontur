package engine;

import android.app.Activity;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.graphics.Insets;
import android.graphics.Point;
import android.graphics.Rect;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.view.DisplayCutout;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import java.lang.ref.WeakReference;
import java.util.ArrayDeque;

/** UI-thread snapshots of the last input session's window geometry. */
public final class KeyboardDiagnostics {
    private static final Handler UI = new Handler(Looper.getMainLooper());
    private static final int HISTORY_LIMIT = 8;
    private static Session latest;
    private static WeakReference<Activity> surfaceOwner = new WeakReference<>(null);
    private static int surfaceWidth, surfaceHeight, surfaceFormat;

    private KeyboardDiagnostics() { }

    public static void surfaceChanged(Activity owner, int width, int height, int format) {
        if (surfaceOwner.get() != owner) surfaceOwner = new WeakReference<>(owner);
        surfaceWidth = width;
        surfaceHeight = height;
        surfaceFormat = format;
        onWindowChanged(owner);
    }

    public static void begin(Activity owner, Window editor) {
        Session session = new Session(owner, editor);
        latest = session;
        session.capture("before", true);
        for (int delay : new int[] {180, 650, 1400}) {
            UI.postDelayed(() -> {
                if (latest == session && !session.closed) session.capture("opening", false);
            }, delay);
        }
    }

    public static void onWindowChanged(Activity owner) {
        Session session = latest;
        if (session == null || session.closed || session.pending || session.owner.get() != owner) return;
        session.pending = true;
        UI.post(() -> {
            session.pending = false;
            if (latest == session && !session.closed) session.capture("window", false);
        });
    }

    public static void end(Activity owner, Window editor) {
        Session session = latest;
        if (session == null || session.closed || session.owner.get() != owner || session.editor.get() != editor) return;
        session.capture("closing", true);
        session.closed = true;
        UI.postDelayed(() -> {
            if (latest == session) session.capture("closed", true);
        }, 450);
    }

    /** A local report for explicit clipboard export; no field values are read. */
    public static String report(Activity owner) {
        Session session = latest;
        if (session == null) return null;
        StringBuilder out = new StringBuilder("Android keyboard window report v1\n");
        try {
            PackageInfo info = owner.getPackageManager().getPackageInfo(owner.getPackageName(), 0);
            out.append("app=").append(info.versionName).append(" (").append(Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode).append(")\n");
        } catch (PackageManager.NameNotFoundException ignored) { }
        out.append("device=").append(Build.MANUFACTURER).append(' ').append(Build.MODEL)
            .append(" Android=").append(Build.VERSION.RELEASE).append(" sdk=").append(Build.VERSION.SDK_INT)
            .append(" target=").append(owner.getApplicationInfo().targetSdkVersion).append('\n');
        try {
            String ime = Settings.Secure.getString(owner.getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD);
            if (ime != null) out.append("keyboard=").append(ime).append('\n');
        } catch (SecurityException ignored) { }
        out.append("input=").append(session.separateWindow ? "dialog" : "in-window").append(" units=physical pixels\n");
        out.append(session.before);
        for (String sample : session.history) out.append(sample);
        return out.toString();
    }

    private static final class Session {
        final WeakReference<Activity> owner;
        final WeakReference<Window> editor;
        final boolean separateWindow;
        final long start = SystemClock.uptimeMillis();
        final ArrayDeque<String> history = new ArrayDeque<>(HISTORY_LIMIT);
        String before = "", previous = "";
        boolean pending, closed;

        Session(Activity activity, Window input) {
            owner = new WeakReference<>(activity);
            editor = new WeakReference<>(input);
            separateWindow = input != activity.getWindow();
        }

        void capture(String phase, boolean force) {
            Activity activity = owner.get();
            if (activity == null || activity.isDestroyed()) return;
            StringBuilder detail = new StringBuilder();
            appendDisplay(detail, activity);
            appendWindow(detail, "owner", activity.getWindow());
            if (separateWindow) appendWindow(detail, "editor", editor.get());
            String snapshot = detail.toString();
            if (!force && snapshot.equals(previous)) return;
            previous = snapshot;
            String entry = "[+" + (SystemClock.uptimeMillis() - start) + "ms " + phase + "]\n" + snapshot;
            if (before.isEmpty()) {
                before = entry;
            } else {
                if (history.size() == HISTORY_LIMIT) history.removeFirst();
                history.addLast(entry);
            }
        }
    }

    @SuppressWarnings("deprecation")
    private static void appendDisplay(StringBuilder out, Activity owner) {
        WindowManager manager = owner.getWindowManager();
        if (Build.VERSION.SDK_INT >= 30) {
            out.append("windowBounds=").append(manager.getCurrentWindowMetrics().getBounds().toShortString())
                .append(" displayBounds=").append(manager.getMaximumWindowMetrics().getBounds().toShortString());
        } else {
            Point size = new Point();
            manager.getDefaultDisplay().getRealSize(size);
            out.append("display=").append(size.x).append('x').append(size.y);
        }
        out.append(" dpi=").append(owner.getResources().getDisplayMetrics().densityDpi)
            .append(" multiWindow=").append(owner.isInMultiWindowMode()).append(" surface=");
        if (surfaceOwner.get() == owner) {
            out.append(surfaceWidth).append('x').append(surfaceHeight).append(" fmt=").append(surfaceFormat);
        } else {
            out.append("unknown");
        }
        out.append(" imeTopPublished=").append(Device.publishedKeyboardTop(owner)).append('\n');
    }

    @SuppressWarnings("deprecation")
    private static void appendWindow(StringBuilder out, String name, Window window) {
        out.append(name);
        View decor = window == null ? null : window.peekDecorView();
        if (decor == null || !decor.isAttachedToWindow()) {
            out.append(" detached\n");
            return;
        }
        Rect visible = new Rect();
        decor.getWindowVisibleDisplayFrame(visible);
        WindowManager.LayoutParams attrs = window.getAttributes();
        out.append(" decor=");
        appendView(out, decor);
        out.append(" content=");
        appendView(out, decor.findViewById(android.R.id.content));
        out.append(" visible=").append(visible.toShortString()).append(" focus=").append(decor.hasWindowFocus())
            .append(" flags=").append(hex(attrs.flags)).append(" soft=").append(hex(attrs.softInputMode))
            .append(" cutoutMode=").append(Build.VERSION.SDK_INT >= 28 ? attrs.layoutInDisplayCutoutMode : 0)
            .append(" statusColor=").append(hex(window.getStatusBarColor())).append(" statusView=");
        appendView(out, decor.findViewById(android.R.id.statusBarBackground));
        WindowInsets insets = decor.getRootWindowInsets();
        if (insets == null) {
            out.append(" insets=unavailable\n");
            return;
        }
        if (Build.VERSION.SDK_INT >= 30) {
            int status = WindowInsets.Type.statusBars();
            int ime = WindowInsets.Type.ime();
            out.append(" fit=").append(attrs.getFitInsetsTypes()).append('/').append(attrs.getFitInsetsSides())
                .append(" status=").append(insets.isVisible(status)).append('/').append(insets.getInsets(status).top)
                .append('/').append(insets.getInsetsIgnoringVisibility(status).top)
                .append(" caption=").append(insets.getInsets(WindowInsets.Type.captionBar()).top)
                .append(" nav=").append(insets.getInsets(WindowInsets.Type.navigationBars()).bottom)
                .append(" ime=").append(insets.isVisible(ime)).append('/').append(insets.getInsets(ime).bottom)
                .append(" imeTopReserve=").append(Device.keyboardTopInset(insets));
            if (Build.VERSION.SDK_INT >= 34)
                out.append(" systemOverlayTop=").append(insets.getInsets(WindowInsets.Type.systemOverlays()).top);
            WindowInsetsController controller = decor.getWindowInsetsController();
            if (controller != null) out.append(" barsAppearance=").append(hex(controller.getSystemBarsAppearance()));
        } else {
            out.append(" legacyInsets=").append(insets.getSystemWindowInsetTop()).append('/').append(insets.getSystemWindowInsetBottom())
                .append(" stable=").append(insets.getStableInsetTop()).append('/').append(insets.getStableInsetBottom())
                .append(" systemUi=").append(hex(decor.getSystemUiVisibility()));
        }
        DisplayCutout cutout = Build.VERSION.SDK_INT >= 28 ? insets.getDisplayCutout() : null;
        if (cutout != null) {
            out.append(" cutoutTop=").append(cutout.getSafeInsetTop());
            for (Rect rect : cutout.getBoundingRects()) out.append(' ').append(rect.toShortString());
        }
        if (Build.VERSION.SDK_INT >= 29) {
            Insets gesture = insets.getMandatorySystemGestureInsets();
            out.append(" gesture=").append(gesture.top).append('/').append(gesture.bottom);
        }
        out.append('\n');
    }

    private static void appendView(StringBuilder out, View view) {
        if (view == null) {
            out.append('-');
            return;
        }
        int[] at = new int[2];
        view.getLocationOnScreen(at);
        out.append(at[0]).append(',').append(at[1]).append('/').append(view.getWidth()).append('x').append(view.getHeight())
            .append("/pt").append(view.getPaddingTop()).append("/v").append(view.getVisibility());
        Drawable background = view.getBackground();
        if (background instanceof ColorDrawable) out.append('/').append(hex(((ColorDrawable)background).getColor()));
        else if (background != null) out.append('/').append(background.getClass().getSimpleName());
    }

    private static String hex(int value) {
        return "0x" + Integer.toHexString(value);
    }
}
