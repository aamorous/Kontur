// Notify.java — notifications the game asks for (engine:system's
// system.notify): an alarm wakes Notify.Receiver when the time comes, the
// game running or not, and it shows the notification; a tap on it opens the
// game. Android 13+ asks the player first (POST_NOTIFICATIONS). Alarms don't
// outlive a restart of the phone. Built into classes.dex with TextBox.
package engine;

import android.app.Activity;
import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;

public final class Notify {
    private static final String CHANNEL = "game";
    private static final String PERMISSION = "android.permission.POST_NOTIFICATIONS";

    // 1 allowed, 0 not (the player said no, or wasn't asked yet).
    public static int allowed(Activity a) {
        NotificationManager nm = (NotificationManager)a.getSystemService(Context.NOTIFICATION_SERVICE);
        return nm != null && nm.areNotificationsEnabled() ? 1 : 0;
    }

    // The system's question, where it has one (Android 13+) and it wasn't
    // answered yet; the answer shows in allowed().
    public static void ask(final Activity a) {
        if (Build.VERSION.SDK_INT < 33 || a.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED)
            return;
        a.runOnUiThread(() -> a.requestPermissions(new String[] {PERMISSION}, 7301));
    }

    // Notification `id` in `seconds` (one with the same id is replaced).
    public static boolean schedule(Activity a, int id, String title, String text, float seconds) {
        if (allowed(a) == 0)
            return false;
        try {
            channel(a);
            Intent i = new Intent(a, Receiver.class).putExtra("id", id).putExtra("title", title).putExtra("text", text);
            PendingIntent pi = PendingIntent.getBroadcast(a, id, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            AlarmManager am = (AlarmManager)a.getSystemService(Context.ALARM_SERVICE);
            // (not exact to the second: exact alarms need a permission of their own)
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, System.currentTimeMillis() + (long)(Math.max(0f, seconds) * 1000), pi);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    public static void cancel(Activity a, int id) {
        try {
            PendingIntent pi = PendingIntent.getBroadcast(a, id, new Intent(a, Receiver.class), PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE);
            if (pi != null) {
                ((AlarmManager)a.getSystemService(Context.ALARM_SERVICE)).cancel(pi);
                pi.cancel();
            }
            ((NotificationManager)a.getSystemService(Context.NOTIFICATION_SERVICE)).cancel(id);
        } catch (Exception e) {
        }
    }

    // The game's one channel (Android 8+ files every notification under one),
    // named as the game.
    private static void channel(Context c) {
        NotificationManager nm = (NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE);
        CharSequence name = c.getApplicationInfo().loadLabel(c.getPackageManager());
        nm.createNotificationChannel(new NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_DEFAULT));
    }

    // The alarm went off: the notification (AndroidManifest.xml names it).
    public static final class Receiver extends BroadcastReceiver {
        @Override
        public void onReceive(Context c, Intent i) {
            channel(c);
            // a tap opens the game as its icon would (the running one, if it is)
            Intent open = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
            PendingIntent tap = null;
            if (open != null) {
                open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED);
                tap = PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            }
            int icon = c.getApplicationInfo().icon;
            Notification n = new Notification.Builder(c, CHANNEL)
                                 .setSmallIcon(icon != 0 ? icon : android.R.drawable.ic_dialog_info)
                                 .setContentTitle(i.getStringExtra("title"))
                                 .setContentText(i.getStringExtra("text"))
                                 .setAutoCancel(true)
                                 .setContentIntent(tap)
                                 .build();
            ((NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE)).notify(i.getIntExtra("id", 0), n);
        }
    }
}
