package engine;

import android.Manifest;
import android.app.Activity;
import android.app.AlarmManager;
import android.app.AlertDialog;
import android.app.KeyguardManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.app.StatusBarManager;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.graphics.drawable.Icon;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.AudioRecordingConfiguration;
import android.media.MediaRecorder;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;
import android.util.Log;
import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.Arrays;
import java.util.concurrent.ThreadLocalRandom;

/** Android-only service and system affordances for the quickcapture engine package. */
public final class AudioQuick {
    private AudioQuick() {}

    private static final int AVAILABLE = 0, CAN_ADD = 1, START = 2, FINISH = 3,
        CANCEL = 4, ADD_TILE = 5, POLL = 6;
    static final int IDLE = 0, WAITING = 1, RECORDING = 2, RESULT = 3, ERROR = 4, RESTORING = 5, FINISHING = 6;
    private static final int OK = 0, UNSUPPORTED = 1, BUSY = 2, OPEN_SAVED = 3, LOCKED = 4,
        MIC_PERMISSION = 5, NOTIFICATIONS = 6, FOREGROUND = 7, MIC = 8, NO_AUDIO = 9,
        STORAGE = 10, INTERRUPTED = 11, TILE_FAILED = 12;
    static final int TILE_NONE = 0, TILE_PENDING = 1, TILE_ADDED = 2,
        TILE_ALREADY = 3, TILE_DECLINED = 4, TILE_ERROR = 5;
    static final int RUN = 0, SAVE = 1, ABORT = 2;
    static final long LIMIT_MS = 30000;
    private static final long KEEP_MS = 30 * 60 * 1000L;
    private static final long SHOW_TIMEOUT_MS = 10000;
    private static final int MAX_RATE = 48000;
    private static final int SMALL_ICON = android.R.drawable.ic_btn_speak_now;
    private static final int ACTIVE_NOTICE = 0x4b4301, READY_NOTICE = 0x4b4302;
    private static final String CHANNEL = "kontur_quick_capture";
    private static final String TOKEN = "kontur.capture.token";
    private static final String FROM_TILE = "kontur.capture.from_tile";
    private static final String STOP = "engine.quickcapture.FINISH";
    private static final String DISCARD = "engine.quickcapture.CANCEL";
    private static final String EXPIRE = "engine.quickcapture.EXPIRE";
    private static final String TAG = "KonturQuickCapture";
    private static final Object gate = new Object();
    private static final Handler main = new Handler(Looper.getMainLooper());
    private static Session current;
    private static Clip ready;
    private static int failure;
    private static final TileRequest tileRequest = new TileRequest();
    private static boolean cacheKnown, cacheLoading;
    private static long cacheRevision, claimUntil;

    public static final class Reply {
        public final int code;
        public int state, rate, count, error, tile, pinned;
        public long elapsed, token;
        public short[] samples;
        Reply(int code) { this.code = code; }

        // Recovery runs even on a first launch with an empty cache. Only a
        // user-initiated session may put the UI into microphone permission mode.
        static int captureState(Session session, boolean restoring) {
            if (session == null) return restoring ? RESTORING : IDLE;
            if (session.command != RUN) return FINISHING;
            return session.recording ? RECORDING : WAITING;
        }
    }

    // A request can be accepted by system_server while SystemUI is
    // restarting. The dialog and its callback may never reach the user.
    // Only bound the wait in the client. Android still owns the prompt.
    // Access under gate, using elapsedRealtime for the entire request.
    static final class TileRequest {
        private long started;
        private int serial, result;
        private boolean answered;
        private Boolean installed;

        // The system can add/remove a tile from the editor without a
        // request from the app. Keep that fact separate from dialog results.
        boolean known() { return installed != null; }
        boolean pinned() { return Boolean.TRUE.equals(installed); }
        void restore(boolean saved) {
            if (!known()) installed = saved;
        }

        boolean remember(boolean present) {
            if (!present) {
                // A delayed dialog callback must not resurrect a removed tile.
                answered = true;
                if (result == TILE_PENDING || result == TILE_ADDED || result == TILE_ALREADY) {
                    result = TILE_DECLINED;
                }
            }
            if (known() && pinned() == present) return false;
            installed = present;
            return true;
        }

        int start(long now) {
            if (result == TILE_PENDING && now - started < SHOW_TIMEOUT_MS) return 0;
            started = now;
            answered = false;
            result = TILE_PENDING;
            if (++serial == 0) ++serial;
            return serial;
        }

        int poll(long now) {
            if (result == TILE_PENDING && now - started >= SHOW_TIMEOUT_MS) result = TILE_ERROR;
            int value = result;
            if (value != TILE_PENDING) result = TILE_NONE;
            return value;
        }

        boolean answer(int token, int value) {
            if (token != serial || answered) return false;
            answered = true;
            // A delayed confirmation still matters, even if the fallback
            // instructions are already visible. Don't report failure twice.
            if (result == TILE_PENDING || value != TILE_ERROR) result = value;
            return value == TILE_ADDED || value == TILE_ALREADY;
        }
    }

    // Clock and stop order are independent of Android, so timeout and racing
    // stop/cancel paths can be checked without opening a microphone.
    static final class Session {
        final long token;
        volatile long started = -1, stopped = -1;
        volatile int command = RUN;
        volatile boolean shown, foreground, recording, launched;

        Session(long token) { this.token = token; }

        synchronized void signal(int next, long at) {
            if (command == ABORT || (command == SAVE && next == SAVE)) return;
            if (stopped < 0) stopped = at;
            command = next;
        }

        long elapsed(long now) {
            long beginning = started;
            long end = stopped >= 0 ? stopped : now;
            return beginning < 0 ? 0 : Math.max(0, Math.min(LIMIT_MS, end - beginning));
        }

        boolean timedOut(long now) {
            return started >= 0 && now - started >= LIMIT_MS;
        }

        // A system Chronometer keeps running while the last PCM block
        // is being saved or if the notification shade is slow to redraw.
        // Use the same bounded clock as the recorder and native view.
        String clock(long now) {
            return stamp(elapsed(now)) + " / " + stamp(LIMIT_MS);
        }

        private static String stamp(long millis) {
            long seconds = millis / 1000;
            return (seconds / 60) + (seconds % 60 < 10 ? ":0" : ":") + (seconds % 60);
        }
    }

    static final class Clip {
        final long token, created, elapsed;
        final int rate, count;
        final short[] samples;

        Clip(long token, long created, long elapsed, int rate, int count, short[] samples) {
            this.token = token;
            this.created = created;
            this.elapsed = elapsed;
            this.rate = rate;
            this.count = count;
            this.samples = samples;
        }

        // Some drivers return a full buffer of silence without reporting
        // a muted client. Do not retain that buffer or offer it for analysis.
        // If the host has a minimum usable peak, measure relative to DC,
        // not zero. An uneven waveform can have a peak near its full range.
        boolean hasSignal(float minimumPeak) {
            int low = Short.MAX_VALUE, high = Short.MIN_VALUE;
            long sum = 0;
            double threshold = minimumPeak > 0 && minimumPeak <= 1 ? minimumPeak * 32768.0 : 0;
            for (int i = 0; i < count; ++i) {
                int value = samples[i];
                low = Math.min(low, value);
                high = Math.max(high, value);
                sum += value;
                // The distance to one of the two extremes must reach at
                // least half their range regardless of the eventual mean.
                if (high - low > 1 && high - low >= 2 * threshold) return true;
            }
            if (high - low <= 1) return false;
            double mean = (double)sum / count;
            return Math.max(high - mean, mean - low) >= threshold;
        }

        boolean expired(long now) {
            // Discard if the wall clock was reset substantially, too.
            return created > now + 60000 || created <= now - KEEP_MS;
        }
    }

    private static final class Finished {
        final Clip clip;
        final File staged;
        final int reason;

        Finished(Clip clip, File staged, int reason) {
            this.clip = clip;
            this.staged = staged;
            this.reason = reason;
        }
    }

    static final class Labels {
        static boolean needsExplanation(String text, String accepted, boolean askPermission) {
            return text != null && (askPermission || !text.equals(accepted));
        }

        // Match the foreground music input. Voice recognition is an Android
        // microphone preset without automatic gain or speech noise reduction.
        // No speech recognizer or network service is involved.
        static int[] inputSources(boolean music, String unprocessed) {
            if (!music) return new int[]{MediaRecorder.AudioSource.MIC};
            if (Boolean.parseBoolean(unprocessed)) {
                return new int[]{MediaRecorder.AudioSource.UNPROCESSED,
                    MediaRecorder.AudioSource.VOICE_RECOGNITION, MediaRecorder.AudioSource.MIC};
            }
            return new int[]{MediaRecorder.AudioSource.VOICE_RECOGNITION, MediaRecorder.AudioSource.MIC};
        }

        final String title, channel, recording, finish, cancel, done, error, open, tile, listen, explanation, proceed, silent;
        final float minimumPeak;
        final boolean music;
        Labels(Context context) {
            Bundle data = null;
            ApplicationInfo info = context.getApplicationInfo();
            try {
                data = context.getPackageManager().getApplicationInfo(context.getPackageName(),
                    PackageManager.GET_META_DATA).metaData;
            } catch (PackageManager.NameNotFoundException ignored) {}
            title = text(context, data, "title", info.loadLabel(context.getPackageManager()).toString());
            channel = text(context, data, "channel", "Microphone capture");
            recording = text(context, data, "recording", "Recording audio");
            finish = text(context, data, "finish", "Finish");
            cancel = text(context, data, "cancel", "Cancel");
            done = text(context, data, "done", "Audio clip ready");
            error = text(context, data, "error", "Audio clip could not be recorded");
            open = text(context, data, "open", "Open");
            tile = text(context, data, "tile", "Record a clip");
            listen = text(context, data, "listen", null);
            silent = text(context, data, "silent", error);
            minimumPeak = data == null ? 0 : data.getFloat("engine.quickcapture.minimum_peak", 0);
            music = data != null && data.getBoolean("engine.quickcapture.music", false);
            explanation = text(context, data, "explanation", null);
            proceed = text(context, data, "proceed", context.getString(android.R.string.ok));
        }

        @SuppressWarnings("deprecation") // Manifest metadata can contain text or a resource ID.
        private static String text(Context context, Bundle data, String key, String fallback) {
            if (data == null) return fallback;
            Object value = data.get("engine.quickcapture." + key);
            if (value instanceof Integer) {
                try { value = context.getString((Integer)value); }
                catch (android.content.res.Resources.NotFoundException ignored) { value = null; }
            }
            return value instanceof String && !((String)value).isEmpty() ? (String)value : fallback;
        }
    }

    public static Reply request(Activity host, int operation) {
        if (host == null) return new Reply(UNSUPPORTED);
        Context context = host.getApplicationContext();
        try {
            switch (operation) {
                case AVAILABLE: return new Reply(available(context) ? OK : UNSUPPORTED);
                case CAN_ADD: return new Reply(canAdd(context) ? OK : UNSUPPORTED);
                case START: return new Reply(startFromApp(host));
                case FINISH:
                    stop(context, 0, false);
                    return new Reply(OK);
                case CANCEL:
                    stop(context, 0, true);
                    return new Reply(OK);
                case ADD_TILE: return new Reply(addTile(host));
                case POLL: return poll(context);
                default: return new Reply(UNSUPPORTED);
            }
        } catch (RuntimeException error) {
            Log.w(TAG, "Capture operation unavailable", error);
            return new Reply(FOREGROUND);
        }
    }

    private static boolean available(Context context) {
        if (Build.VERSION.SDK_INT < 29 ||
            !context.getPackageManager().hasSystemFeature(PackageManager.FEATURE_MICROPHONE)) return false;
        try {
            return context.getPackageManager().getServiceInfo(new ComponentName(context, MicService.class), 0).enabled;
        } catch (PackageManager.NameNotFoundException unavailable) {
            return false;
        }
    }

    private static boolean canAdd(Context context) {
        if (Build.VERSION.SDK_INT < 33 || !available(context)) return false;
        try {
            return context.getSystemService(StatusBarManager.class) != null &&
                context.getPackageManager().getServiceInfo(new ComponentName(context, CaptureTile.class), 0).enabled;
        } catch (PackageManager.NameNotFoundException unavailable) {
            return false;
        }
    }

    private static boolean locked(Context context) {
        KeyguardManager keyguard = context.getSystemService(KeyguardManager.class);
        return keyguard != null && (keyguard.isDeviceLocked() || keyguard.isKeyguardLocked());
    }

    private static boolean hasMic(Context context) {
        return context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
    }

    private static Intent starter(Context context, Session session) {
        return new Intent(context, StartCapture.class).putExtra(TOKEN, session.token);
    }

    private static Session session(long id) {
        synchronized (gate) {
            return current != null && current.token == id ? current : null;
        }
    }

    // A freshly tapped tile has the same gate as an in-app button. Only its
    // Activity may request permissions or start the microphone service.
    private static int reserve(Context context, Session[] offer) {
        synchronized (gate) {
            loadCache(context);
            expireIfOld(context);
            if (current != null) return BUSY;
            if (ready != null || Cache.hasFreshFile(cacheFolder(context))) return OPEN_SAVED;
            long token = ThreadLocalRandom.current().nextLong(1, Long.MAX_VALUE);
            Session candidate = new Session(token);
            current = candidate;
            failure = OK;
            offer[0] = candidate;
            main.postDelayed(() -> {
                if (!candidate.shown) fail(context, candidate, FOREGROUND);
            }, SHOW_TIMEOUT_MS);
            return OK;
        }
    }

    private static int startFromApp(Activity host) {
        Context context = host.getApplicationContext();
        if (!available(context)) return UNSUPPORTED;
        if (locked(context)) return LOCKED;
        Session[] offer = new Session[1];
        int state = reserve(context, offer);
        if (state != OK) return state;
        Session chosen = offer[0];
        host.runOnUiThread(() -> {
            if (session(chosen.token) == null) return;
            if (host.isFinishing() || host.isDestroyed() || !host.hasWindowFocus()) {
                fail(context, chosen, FOREGROUND);
                return;
            }
            try {
                host.startActivity(starter(host, chosen));
            } catch (RuntimeException rejected) {
                fail(context, chosen, FOREGROUND);
            }
        });
        refreshTile(context);
        return OK;
    }

    private static void loadCache(Context context) {
        // Call with gate held. Recovery is asynchronous and run once per process.
        if (cacheKnown || cacheLoading) return;
        cacheLoading = true;
        long version = cacheRevision;
        new Thread(() -> {
            Clip loaded = null;
            int loadError = OK;
            try {
                loaded = Cache.read(cacheFolder(context), System.currentTimeMillis());
            } catch (RuntimeException | OutOfMemoryError unavailable) {
                loadError = STORAGE;
            }
            synchronized (gate) {
                cacheKnown = true;
                cacheLoading = false;
                if (current == null && cacheRevision == version) {
                    ready = loaded;
                    if (loadError != OK) failure = loadError;
                } else if (loaded != null) {
                    Arrays.fill(loaded.samples, (short)0);
                }
            }
            refreshTile(context);
        }, "kontur-capture-cache").start();
    }

    private static void expireIfOld(Context context) {
        // Call with gate held.
        if (ready != null && ready.expired(System.currentTimeMillis())) {
            Arrays.fill(ready.samples, (short)0);
            ready = null;
            claimUntil = 0;
            ++cacheRevision;
            Cache.delete(cacheFolder(context));
            removeReadyNotice(context);
        }
    }

    private static Reply poll(Context context) {
        boolean observedError = false;
        Reply reply = new Reply(OK);
        synchronized (gate) {
            loadCache(context);
            expireIfOld(context);
            reply.tile = tileRequest.poll(SystemClock.elapsedRealtime());
            if (!tileRequest.known()) {
                try {
                    tileRequest.restore(context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE).getBoolean("pinned", false));
                } catch (IllegalStateException locked) {
                    // Credential storage will be available after unlock.
                }
            }
            reply.pinned = tileRequest.pinned() ? 1 : 0;
            reply.state = Reply.captureState(current, cacheLoading || ready != null);
            if (current != null) {
                reply.elapsed = current.elapsed(SystemClock.elapsedRealtime());
            } else if (ready != null) {
                long now = SystemClock.elapsedRealtime();
                if (now >= claimUntil) {
                    claimUntil = now + 5000;
                    reply.state = RESULT;
                    reply.elapsed = ready.elapsed;
                    reply.token = ready.token;
                    reply.samples = ready.samples;
                    reply.rate = ready.rate;
                    reply.count = ready.count;
                }
            } else if (failure != OK) {
                reply.state = ERROR;
                reply.error = failure;
                failure = OK;
                observedError = true;
            }
        }
        if (observedError) removeReadyNotice(context);
        return reply;
    }

    // JNI acknowledges only after moving the complete snapshot into native
    // memory. A failed allocation leaves the clip available for a later poll.
    public static boolean acknowledge(Activity host, long token, boolean accept) {
        Context context = host.getApplicationContext();
        synchronized (gate) {
            if (ready == null || ready.token != token || claimUntil == 0) return false;
            claimUntil = 0;
            if (!accept) return true;
            if (!Cache.delete(cacheFolder(context))) return false;
            Arrays.fill(ready.samples, (short)0);
            ready = null;
            ++cacheRevision;
            removeReadyNotice(context);
        }
        refreshTile(context);
        return true;
    }

    private static void stop(Context context, long id, boolean cancel) {
        boolean changed = false;
        synchronized (gate) {
            Session selected = current;
            if (selected != null && (id == 0 || id == selected.token)) {
                boolean neverStarted = !selected.launched;
                selected.signal(cancel || neverStarted ? ABORT : SAVE, SystemClock.elapsedRealtime());
                if (neverStarted) current = null;
                changed = true;
            } else if (cancel && (id == 0 || (ready != null && ready.token == id))) {
                if (ready != null) Arrays.fill(ready.samples, (short)0);
                ready = null;
                claimUntil = 0;
                failure = OK;
                ++cacheRevision;
                Cache.delete(cacheFolder(context));
                removeReadyNotice(context);
                changed = true;
            }
        }
        if (changed) refreshTile(context);
    }

    private static void fail(Context context, Session selected, int reason) {
        synchronized (gate) {
            if (current != selected) return;
            if (selected.command != ABORT) {
                failure = reason;
                if (selected.foreground) readyNotice(context, null, reason);
            }
            selected.signal(ABORT, SystemClock.elapsedRealtime());
            current = null;
        }
        refreshTile(context);
    }

    // The editor reads the service icon from the manifest. Android 13's
    // add dialog and an already pinned tile must display the same glyph.
    private static Icon tileIcon(Context context) {
        int id = 0;
        try {
            id = context.getPackageManager().getServiceInfo(new ComponentName(context, CaptureTile.class), 0).icon;
        } catch (PackageManager.NameNotFoundException ignored) {}
        return Icon.createWithResource(context, id != 0 ? id : SMALL_ICON);
    }

    private static int addTile(Activity host) {
        Context context = host.getApplicationContext();
        if (!canAdd(context)) return UNSUPPORTED;
        final int request;
        synchronized (gate) {
            request = tileRequest.start(SystemClock.elapsedRealtime());
            if (request == 0) return BUSY;
        }
        host.runOnUiThread(() -> {
            if (host.isFinishing() || host.isDestroyed() || !host.hasWindowFocus()) {
                tileAnswer(context, request, TILE_ERROR);
                return;
            }
            try {
                StatusBarManager status = host.getSystemService(StatusBarManager.class);
                if (status == null) {
                    tileAnswer(context, request, TILE_ERROR);
                    return;
                }
                status.requestAddTileService(new ComponentName(context, CaptureTile.class),
                    new Labels(context).tile, tileIcon(context), context.getMainExecutor(),
                    answer -> tileAnswer(context, request, addStatus(answer)));
            } catch (RuntimeException rejected) {
                tileAnswer(context, request, TILE_ERROR);
            }
        });
        return OK;
    }

    private static int addStatus(int result) {
        if (result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED) return TILE_ADDED;
        if (result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED) return TILE_ALREADY;
        if (result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED) return TILE_DECLINED;
        return TILE_ERROR;
    }

    private static void tileAnswer(Context context, int token, int result) {
        synchronized (gate) {
            if (tileRequest.answer(token, result)) rememberTile(context, true);
        }
    }

    private static void rememberTile(Context context, boolean present) {
        synchronized (gate) {
            if (!tileRequest.remember(present)) return;
            try {
                context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE).edit().putBoolean("pinned", present).apply();
            } catch (IllegalStateException locked) {
                // Keep the in-process indication even if storage is locked.
            }
        }
    }

    private static NotificationManager notifications(Context context) {
        return context.getSystemService(NotificationManager.class);
    }

    private static boolean visibleNotifications(Context context) {
        NotificationManager manager = notifications(context);
        if (manager == null || !manager.areNotificationsEnabled()) return false;
        NotificationChannel channel = manager.getNotificationChannel(CHANNEL);
        return channel != null && channel.getImportance() != NotificationManager.IMPORTANCE_NONE;
    }

    private static void prepareChannel(Context context, Labels labels) {
        NotificationManager manager = notifications(context);
        if (manager == null || manager.getNotificationChannel(CHANNEL) != null) return;
        NotificationChannel channel = new NotificationChannel(CHANNEL, labels.channel, NotificationManager.IMPORTANCE_LOW);
        channel.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
        manager.createNotificationChannel(channel);
    }

    private static Intent launchApp(Context context) {
        Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        if (launch != null) launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        return launch;
    }

    private static PendingIntent appIntent(Context context) {
        Intent launch = launchApp(context);
        return launch == null ? null : PendingIntent.getActivity(context, 0, launch,
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    private static PendingIntent action(Context context, String name, long token) {
        Intent intent = new Intent(context, NoticeAction.class).setAction(name).putExtra(TOKEN, token);
        return PendingIntent.getBroadcast(context, (int)(token & 0x7fffffff), intent,
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    private static Notification.Builder captureNotice(Context context, Labels labels, Session session) {
        Notification.Builder message = new Notification.Builder(context, CHANNEL).setSmallIcon(tileIcon(context))
            .setContentTitle(labels.title).setContentText(labels.recording).setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC).setOnlyAlertOnce(true).setOngoing(true)
            .setDeleteIntent(action(context, DISCARD, session.token))
            .setShowWhen(false).setSubText(session.clock(SystemClock.elapsedRealtime()))
            .addAction(new Notification.Action.Builder(Icon.createWithResource(context, android.R.drawable.ic_media_pause),
                labels.finish, action(context, STOP, session.token)).build())
            .addAction(new Notification.Action.Builder(Icon.createWithResource(context, android.R.drawable.ic_menu_close_clear_cancel),
                labels.cancel, action(context, DISCARD, session.token)).build());
        if (Build.VERSION.SDK_INT >= 31) message.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        PendingIntent open = appIntent(context);
        if (open != null) message.setContentIntent(open);
        return message;
    }

    private static void readyNotice(Context context, Clip clip, int reason) {
        NotificationManager manager = notifications(context);
        PendingIntent open = appIntent(context);
        if (manager == null || open == null || !visibleNotifications(context)) return;
        Labels labels = new Labels(context);
        Notification.Builder message = new Notification.Builder(context, CHANNEL).setSmallIcon(tileIcon(context))
            .setContentTitle(labels.title).setContentText(clip != null ? labels.done : reason == NO_AUDIO ? labels.silent : labels.error)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setAutoCancel(true).setTimeoutAfter(KEEP_MS).setContentIntent(open)
            .addAction(new Notification.Action.Builder(Icon.createWithResource(context, SMALL_ICON), labels.open, open).build());
        if (clip != null) {
            message.addAction(new Notification.Action.Builder(Icon.createWithResource(context, android.R.drawable.ic_menu_close_clear_cancel),
                labels.cancel, action(context, DISCARD, clip.token)).build());
        }
        try {
            manager.notify(READY_NOTICE, message.build());
        } catch (RuntimeException denied) {
            Log.w(TAG, "Cannot show finished capture");
        }
    }

    private static void removeReadyNotice(Context context) {
        NotificationManager manager = notifications(context);
        if (manager != null) manager.cancel(READY_NOTICE);
    }

    private static void scheduleExpiry(Context context, long token) {
        AlarmManager alarms = context.getSystemService(AlarmManager.class);
        if (alarms != null) {
            try {
                alarms.set(AlarmManager.ELAPSED_REALTIME, SystemClock.elapsedRealtime() + KEEP_MS,
                    action(context, EXPIRE, token));
            } catch (RuntimeException unavailable) {
                // Cache expiry is independently checked before reading.
            }
        }
    }

    private static void refreshTile(Context context) {
        try {
            TileService.requestListeningState(context, new ComponentName(context, CaptureTile.class));
        } catch (RuntimeException ignored) {
            // No quick-settings service on this device or in this package.
        }
    }

    public static final class NoticeAction extends BroadcastReceiver {
        @Override public void onReceive(Context context, Intent intent) {
            long token = intent.getLongExtra(TOKEN, 0);
            if (token == 0) return;
            String command = intent.getAction();
            if (EXPIRE.equals(command)) {
                synchronized (gate) {
                    if (ready != null && ready.token == token && ready.expired(System.currentTimeMillis())) {
                        expireIfOld(context);
                    } else if (Cache.deleteFinished(cacheFolder(context), token, System.currentTimeMillis(), true)) {
                        removeReadyNotice(context);
                    }
                }
                refreshTile(context);
            } else if (STOP.equals(command) || DISCARD.equals(command)) {
                if (DISCARD.equals(command)) {
                    // Works even when Android evicted the process after recording.
                    synchronized (gate) {
                        if (current == null && ready == null &&
                            Cache.deleteFinished(cacheFolder(context), token, System.currentTimeMillis(), false)) {
                            ++cacheRevision;
                            removeReadyNotice(context);
                        }
                    }
                }
                stop(context, token, DISCARD.equals(command));
                refreshTile(context);
            }
        }
    }

    public static final class CaptureTile extends TileService {
        @Override public void onTileAdded() {
            super.onTileAdded();
            rememberTile(this, true);
            refreshTile(this);
        }

        @Override public void onTileRemoved() {
            rememberTile(this, false);
            super.onTileRemoved();
        }

        @Override public void onStartListening() {
            super.onStartListening();
            Labels labels = new Labels(this);
            Tile tile = getQsTile();
            if (tile == null) return;
            tile.setIcon(tileIcon(this));
            synchronized (gate) {
                loadCache(getApplicationContext());
                expireIfOld(this);
                boolean active = current != null;
                boolean saved = ready != null || Cache.hasFreshFile(cacheFolder(this));
                tile.setState(available(this) ? (active ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE) : Tile.STATE_UNAVAILABLE);
                tile.setLabel(labels.tile);
                String action = active ? labels.finish : saved ? labels.open : labels.listen;
                tile.setSubtitle(action);
                tile.setContentDescription(action == null ? labels.tile : labels.tile + ", " + action);
            }
            tile.updateTile();
        }

        @Override public void onClick() {
            super.onClick();
            // Also recognise a tile carried over from an older install.
            rememberTile(this, true);
            Session active;
            synchronized (gate) {
                active = current;
            }
            if (active != null) {
                stop(this, active.token, false);
            } else if (isLocked() || locked(this)) {
                unlockAndRun(this::afterUnlock);
            } else {
                afterUnlock();
            }
        }

        private void afterUnlock() {
            if (locked(this) || !available(this)) return;
            Session[] offer = new Session[1];
            int status = reserve(getApplicationContext(), offer);
            if (status == OPEN_SAVED) {
                Intent launch = launchApp(this);
                if (launch != null) collapseTo(launch, 0);
                return;
            }
            if (status != OK) return;
            Session chosen = offer[0];
            Intent target = starter(this, chosen).putExtra(FROM_TILE, true).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            try {
                collapseTo(target, (int)(chosen.token & 0x7fffffff));
            } catch (RuntimeException rejected) {
                fail(getApplicationContext(), chosen, FOREGROUND);
            }
        }

        @SuppressWarnings("deprecation")
        private void collapseTo(Intent target, int id) {
            if (Build.VERSION.SDK_INT >= 34) {
                PendingIntent pending = PendingIntent.getActivity(this, id, target,
                    PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_ONE_SHOT);
                startActivityAndCollapse(pending);
            } else {
                startActivityAndCollapse(target);
            }
        }
    }

    public static final class StartCapture extends Activity {
        private static final int ASK_MIC = 1, ASK_NOTICES = 2;
        private Session selected;
        private boolean asking, submitted, informed;
        private AlertDialog rationale;

        @Override protected void onCreate(Bundle state) {
            super.onCreate(state);
            selected = session(getIntent().getLongExtra(TOKEN, 0));
            if (selected == null) {
                dismiss();
                return;
            }
            selected.shown = true;
            if (state != null) {
                asking = state.getBoolean("asking");
                submitted = state.getBoolean("submitted");
                informed = state.getBoolean("informed");
            }
            setTitle(new Labels(this).channel);
        }

        @Override protected void onSaveInstanceState(Bundle state) {
            super.onSaveInstanceState(state);
            state.putBoolean("asking", asking);
            state.putBoolean("submitted", submitted);
            state.putBoolean("informed", informed);
        }

        @Override public void onWindowFocusChanged(boolean focused) {
            super.onWindowFocusChanged(focused);
            if (focused) next();
        }

        private void next() {
            if (selected == null || session(selected.token) != selected || selected.command == ABORT) {
                dismiss();
                return;
            }
            if (asking || rationale != null || isFinishing() || !hasWindowFocus()) return;
            if (submitted) {
                if (selected.foreground) dismiss();
                return;
            }
            if (locked(this)) {
                reject(LOCKED);
                return;
            }
            boolean microphone = !hasMic(this);
            boolean notifications = Build.VERSION.SDK_INT >= 33 &&
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED;
            if (!informed) {
                Labels labels = new Labels(this);
                String accepted = getSharedPreferences(CHANNEL, MODE_PRIVATE).getString("explanation", null);
                if (Labels.needsExplanation(labels.explanation, accepted, microphone || notifications)) {
                    explain(labels);
                    return;
                }
            }
            if (microphone) {
                ask(Manifest.permission.RECORD_AUDIO, ASK_MIC, MIC_PERMISSION);
                return;
            }
            if (notifications) {
                ask(Manifest.permission.POST_NOTIFICATIONS, ASK_NOTICES, NOTIFICATIONS);
                return;
            }
            try {
                prepareChannel(this, new Labels(this));
            } catch (RuntimeException unavailable) {
                reject(NOTIFICATIONS);
                return;
            }
            if (!visibleNotifications(this)) {
                reject(NOTIFICATIONS);
                return;
            }
            submitted = true;
            selected.launched = true;
            try {
                startForegroundService(new Intent(this, MicService.class).putExtra(TOKEN, selected.token));
                main.postDelayed(new Runnable() {
                    private final long by = SystemClock.elapsedRealtime() + 5000;
                    @Override public void run() {
                        if (isDestroyed() || isFinishing()) return;
                        if (selected.foreground || session(selected.token) != selected) {
                            dismiss();
                        } else if (SystemClock.elapsedRealtime() >= by) {
                            reject(FOREGROUND);
                        } else {
                            main.postDelayed(this, 30);
                        }
                    }
                }, 30);
            } catch (RuntimeException rejected) {
                reject(FOREGROUND);
            }
        }

        // Tile launches can happen before any app screen has been shown.
        // The microphone may already be granted to a foreground-only feature.
        // Explain the first background use independently of that permission.
        private void explain(Labels labels) {
            rationale = new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
                .setTitle(labels.channel)
                .setMessage(labels.explanation)
                .setPositiveButton(labels.proceed, (dialog, which) -> {
                    informed = true;
                    getSharedPreferences(CHANNEL, MODE_PRIVATE).edit().putString("explanation", labels.explanation).apply();
                })
                .setNegativeButton(labels.cancel, (dialog, which) -> dismiss())
                .setOnCancelListener(dialog -> dismiss())
                .create();
            rationale.setOnDismissListener(dialog -> {
                rationale = null;
                if (informed && !isFinishing() && !isDestroyed()) next();
            });
            rationale.show();
        }

        @Override protected void onStop() {
            super.onStop();
            // Leaving the explanation without confirming must not leave a
            // reserved microphone session when Home hides the activity.
            if (rationale != null && !informed && !isChangingConfigurations() && !isFinishing()) dismiss();
        }

        private void ask(String permission, int requestCode, int rejectCode) {
            asking = true;
            try {
                requestPermissions(new String[]{permission}, requestCode);
            } catch (RuntimeException denied) {
                asking = false;
                reject(rejectCode);
            }
        }

        @Override public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grants) {
            super.onRequestPermissionsResult(requestCode, permissions, grants);
            asking = false;
            if (requestCode == ASK_MIC && !hasMic(this)) {
                reject(MIC_PERMISSION);
            } else if (requestCode == ASK_NOTICES &&
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                reject(NOTIFICATIONS);
            } else {
                next();
            }
        }

        private void reject(int reason) {
            if (selected != null) fail(getApplicationContext(), selected, reason);
            dismiss();
        }

        private void dismiss() {
            if (getIntent().getBooleanExtra(FROM_TILE, false) && isTaskRoot()) {
                finishAndRemoveTask();
            } else {
                finish();
            }
        }

        @Override protected void onDestroy() {
            if (rationale != null) {
                rationale.setOnDismissListener(null);
                rationale.dismiss();
                rationale = null;
            }
            if (isFinishing() && selected != null && !selected.foreground) stop(getApplicationContext(), selected.token, true);
            super.onDestroy();
        }
    }

    public static final class MicService extends Service {
        private Session owned;
        private Runnable watchdog, noticeTick;
        private PowerManager.WakeLock wake;

        @Override public IBinder onBind(Intent intent) { return null; }

        @Override public int onStartCommand(Intent intent, int flags, int startId) {
            Session selected = session(intent == null ? 0 : intent.getLongExtra(TOKEN, 0));
            if (selected == null || selected.command != RUN) {
                if (selected != null) fail(getApplicationContext(), selected, INTERRUPTED);
                if (owned == null) stopSelf(startId);
                return START_NOT_STICKY;
            }
            if (owned != null) return START_NOT_STICKY;
            if (!hasMic(this) || !visibleNotifications(this)) {
                fail(getApplicationContext(), selected, hasMic(this) ? NOTIFICATIONS : MIC_PERMISSION);
                stopSelf(startId);
                return START_NOT_STICKY;
            }
            final Notification.Builder message;
            final Labels labels;
            try {
                labels = new Labels(this);
                message = captureNotice(this, labels, selected);
                selected.started = SystemClock.elapsedRealtime();
                startForeground(ACTIVE_NOTICE, message.build(),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE);
                selected.foreground = true;
            } catch (RuntimeException rejected) {
                fail(getApplicationContext(), selected, FOREGROUND);
                stopSelf(startId);
                return START_NOT_STICKY;
            }
            owned = selected;
            keepCpu();
            watchdog = () -> selected.signal(SAVE, SystemClock.elapsedRealtime());
            main.postDelayed(watchdog, LIMIT_MS - selected.elapsed(SystemClock.elapsedRealtime()));
            trackNotice(selected, message);
            refreshTile(this);
            new Thread(() -> {
                Finished outcome;
                try {
                    outcome = capture(getApplicationContext(), selected, labels);
                } catch (RuntimeException failed) {
                    Log.w(TAG, "Capture finalization failed", failed);
                    outcome = new Finished(null, null, STORAGE);
                }
                Finished finished = outcome;
                main.post(() -> {
                    end(selected, startId);
                    commit(getApplicationContext(), selected, finished);
                });
            }, "kontur-capture-audio").start();
            return START_NOT_STICKY;
        }

        // Notification updates stay on the service thread. They never
        // block AudioRecord or extend the lifetime of the microphone.
        private void trackNotice(Session selected, Notification.Builder message) {
            NotificationManager manager = notifications(this);
            if (manager == null) return;
            noticeTick = new Runnable() {
                @Override public void run() {
                    if (owned != selected || selected.command == ABORT) return;
                    long now = SystemClock.elapsedRealtime();
                    try {
                        manager.notify(ACTIVE_NOTICE, message.setSubText(selected.clock(now)).build());
                    } catch (RuntimeException unavailable) {
                        Log.w(TAG, "Cannot update elapsed capture time", unavailable);
                        return;
                    }
                    long elapsed = selected.elapsed(SystemClock.elapsedRealtime());
                    if (selected.command == RUN && elapsed < LIMIT_MS) {
                        main.postDelayed(this, 1000 - elapsed % 1000);
                    }
                }
            };
            main.postDelayed(noticeTick, 1000);
        }

        private void keepCpu() {
            PowerManager power = getSystemService(PowerManager.class);
            if (power == null) return;
            try {
                wake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "kontur:quick-capture");
                wake.setReferenceCounted(false);
                wake.acquire(LIMIT_MS + 1000);
            } catch (SecurityException denied) {
                Log.w(TAG, "WAKE_LOCK unavailable for capture");
                wake = null;
            }
        }

        private void releaseResources() {
            if (noticeTick != null) main.removeCallbacks(noticeTick);
            noticeTick = null;
            if (watchdog != null) main.removeCallbacks(watchdog);
            watchdog = null;
            if (wake != null && wake.isHeld()) wake.release();
            wake = null;
        }

        private void end(Session selected, int startId) {
            if (owned != selected) return;
            owned = null;
            releaseResources();
            stopForeground(STOP_FOREGROUND_REMOVE);
            stopSelf(startId);
        }

        @Override public void onDestroy() {
            if (owned != null) fail(getApplicationContext(), owned, INTERRUPTED);
            releaseResources();
            super.onDestroy();
        }
    }

    private static AudioRecord recorder(Context context, Session selected, boolean music) {
        final int mono = AudioFormat.CHANNEL_IN_MONO;
        final int pcm = AudioFormat.ENCODING_PCM_16BIT;
        AudioManager manager = music ? context.getSystemService(AudioManager.class) : null;
        String raw = manager == null ? null : manager.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED);
        for (int source : Labels.inputSources(music, raw)) {
            for (int rate : new int[]{MAX_RATE, 44100, 16000}) {
                if (selected.command != RUN || selected.timedOut(SystemClock.elapsedRealtime())) return null;
                int minimum = AudioRecord.getMinBufferSize(rate, mono, pcm);
                if (minimum <= 0) continue;
                AudioRecord next = null;
                boolean started = false;
                try {
                    next = new AudioRecord.Builder().setAudioSource(source)
                        .setAudioFormat(new AudioFormat.Builder().setSampleRate(rate).setChannelMask(mono).setEncoding(pcm).build())
                        .setBufferSizeInBytes(Math.max(minimum, rate / 4)).build();
                    if (next.getState() != AudioRecord.STATE_INITIALIZED) continue;
                    if (selected.command != RUN || selected.timedOut(SystemClock.elapsedRealtime())) return null;
                    next.startRecording();
                    started = next.getRecordingState() == AudioRecord.RECORDSTATE_RECORDING;
                    if (started) return next;
                } catch (IllegalArgumentException | IllegalStateException | UnsupportedOperationException unsupported) {
                    // An external microphone may reject the advertised preset or rate.
                } finally {
                    if (next != null && !started) next.release();
                }
            }
        }
        return null;
    }

    private static int usable(Context context, AudioRecord input) {
        if (!hasMic(context)) return MIC_PERMISSION;
        if (!visibleNotifications(context)) return NOTIFICATIONS;
        AudioManager audio = context.getSystemService(AudioManager.class);
        AudioRecordingConfiguration configuration = input.getActiveRecordingConfiguration();
        if ((audio != null && audio.isMicrophoneMute()) || (configuration != null && configuration.isClientSilenced())) return MIC;
        return OK;
    }

    private static Finished capture(Context context, Session selected, Labels labels) {
        Clip excerpt = null;
        short[] samples = null;
        AudioRecord input = null;
        int error = OK;
        try {
            if (selected.command == RUN && !selected.timedOut(SystemClock.elapsedRealtime())) {
                input = recorder(context, selected, labels.music);
                if (input == null && selected.command == RUN) error = MIC;
            }
            if (input != null && selected.command == RUN && !selected.timedOut(SystemClock.elapsedRealtime())) {
                int rate = input.getSampleRate();
                if (rate <= 0 || rate > MAX_RATE) {
                    error = MIC;
                } else {
                    samples = new short[(int)(rate * LIMIT_MS / 1000)];
                    if (input.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
                        error = MIC;
                    } else {
                        selected.recording = true;
                        int count = 0;
                        long nextCheck = 0;
                        while (selected.command == RUN && count < samples.length) {
                            long now = SystemClock.elapsedRealtime();
                            if (selected.timedOut(now)) break;
                            if (now >= nextCheck) {
                                error = usable(context, input);
                                if (error != OK) break;
                                nextCheck = now + 400;
                            }
                            int received = input.read(samples, count, Math.min(1024, samples.length - count),
                                AudioRecord.READ_NON_BLOCKING);
                            if (received < 0) { error = MIC; break; }
                            if (selected.timedOut(SystemClock.elapsedRealtime())) break;
                            count += received;
                            if (received == 0) SystemClock.sleep(12);
                        }
                        selected.signal(SAVE, SystemClock.elapsedRealtime());
                        if (error == MIC && count > 0) error = OK;
                        if (error == OK && selected.command != ABORT && count > 0) {
                            excerpt = new Clip(selected.token, System.currentTimeMillis(),
                                selected.elapsed(SystemClock.elapsedRealtime()), rate, count, samples);
                        }
                    }
                }
            }
        } catch (SecurityException denied) {
            error = MIC_PERMISSION;
        } catch (RuntimeException failed) {
            Log.w(TAG, "AudioRecord failure", failed);
            error = MIC;
        } catch (OutOfMemoryError unavailable) {
            error = STORAGE;
        } finally {
            selected.recording = false;
            if (input != null) {
                try {
                    if (input.getRecordingState() == AudioRecord.RECORDSTATE_RECORDING) input.stop();
                } catch (RuntimeException ignored) {
                } finally {
                    input.release();
                }
            }
        }
        File staged = null;
        if (excerpt != null && selected.command != ABORT && !excerpt.hasSignal(labels.minimumPeak)) excerpt = null;
        if (excerpt == null && error == OK) error = NO_AUDIO;
        if (excerpt != null && selected.command != ABORT) {
            try {
                staged = Cache.prepare(cacheFolder(context), excerpt);
            } catch (IOException unavailable) {
                error = STORAGE;
            }
        }
        if (samples != null && staged == null) Arrays.fill(samples, (short)0);
        return new Finished(staged == null ? null : excerpt, staged, error);
    }

    private static void commit(Context context, Session selected, Finished finished) {
        boolean saved = false;
        synchronized (gate) {
            if (current == selected) {
                current = null;
                if (selected.command != ABORT) {
                    int error = finished.reason;
                    if (finished.staged != null && error == OK) {
                        try {
                            Cache.commit(cacheFolder(context), finished.staged);
                            ready = finished.clip;
                            ++cacheRevision;
                            saved = true;
                            readyNotice(context, ready, OK);
                            scheduleExpiry(context, ready.token);
                        } catch (IOException unavailable) {
                            error = STORAGE;
                        }
                    }
                    if (error != OK) {
                        failure = error;
                        Log.w(TAG, "Capture ended with status " + error);
                        if (selected.foreground) readyNotice(context, null, error);
                    }
                }
            }
        }
        if (finished.staged != null) finished.staged.delete();
        if (!saved && finished.clip != null) Arrays.fill(finished.clip.samples, (short)0);
        refreshTile(context);
    }

    // A single private cache entry contains only finalized microphone PCM.
    // The header identifies the owner of each old notification and alarm.
    private static File cacheFolder(Context context) {
        return new File(context.getCacheDir(), "engine-quickcapture");
    }

    static final class Cache {
        private static final int MAGIC = 0x4b514331, HEADER_BYTES = 36;

        static File result(File folder) {
            return new File(folder, "result.pcm");
        }

        static boolean hasFreshFile(File folder) {
            long stamp = result(folder).lastModified(), now = System.currentTimeMillis();
            return stamp > 0 && stamp <= now + 60000 && now - stamp < KEEP_MS;
        }

        static File prepare(File folder, Clip clip) throws IOException {
            if (!folder.isDirectory() && !folder.mkdirs()) throw new IOException("Cannot create capture cache");
            File staging = File.createTempFile("capture-", ".part", folder);
            boolean complete = false;
            try (FileOutputStream raw = new FileOutputStream(staging);
                 DataOutputStream out = new DataOutputStream(new BufferedOutputStream(raw, 65536))) {
                out.writeInt(MAGIC);
                out.writeLong(clip.token);
                out.writeLong(clip.created);
                out.writeLong(clip.elapsed);
                out.writeInt(clip.rate);
                out.writeInt(clip.count);
                for (int i = 0; i < clip.count; ++i) out.writeShort(clip.samples[i]);
                out.flush();
                raw.getFD().sync();
                complete = true;
            } finally {
                if (!complete) staging.delete();
            }
            return staging;
        }

        static synchronized void commit(File folder, File staging) throws IOException {
            Files.move(staging.toPath(), result(folder).toPath(),
                StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        }

        static synchronized Clip read(File folder, long now) {
            File file = result(folder);
            File[] pending = folder.listFiles();
            if (pending != null) {
                for (File old : pending) {
                    String name = old.getName();
                    if (name.startsWith("capture-") && name.endsWith(".part") && now - old.lastModified() >= KEEP_MS) old.delete();
                }
            }
            if (!file.isFile()) return null;
            try (DataInputStream in = new DataInputStream(new BufferedInputStream(new FileInputStream(file), 65536))) {
                int magic = in.readInt();
                long token = in.readLong(), created = in.readLong(), elapsed = in.readLong();
                int rate = in.readInt(), count = in.readInt();
                if (magic != MAGIC || token <= 0 || rate <= 0 || rate > MAX_RATE || count <= 0 ||
                    count > rate * LIMIT_MS / 1000 || elapsed < 0 || elapsed > LIMIT_MS ||
                    file.length() != HEADER_BYTES + count * 2L) throw new IOException("Invalid capture cache");
                Clip clip = new Clip(token, created, elapsed, rate, count, new short[count]);
                if (!clip.expired(now)) {
                    for (int i = 0; i < count; ++i) clip.samples[i] = in.readShort();
                    return clip;
                }
            } catch (IOException invalid) {}
            file.delete();
            return null;
        }

        static synchronized boolean delete(File folder) {
            File file = result(folder);
            return file.delete() || !file.exists();
        }

        static synchronized boolean deleteFinished(File folder, long token, long now, boolean expiredOnly) {
            File saved = result(folder);
            try (DataInputStream in = new DataInputStream(new FileInputStream(saved))) {
                if (in.readInt() != MAGIC || in.readLong() != token) return false;
                long created = in.readLong();
                if (expiredOnly && created > now - KEEP_MS) return false;
            } catch (IOException unavailable) {
                return false;
            }
            return saved.delete();
        }
    }
}
