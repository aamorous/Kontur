// engine:pay Android transport. The selected [stores].android SDK adapter
// is compiled into the APK; callbacks are queued for the Kontur game thread.
package engine;

import android.app.Activity;
import android.content.Intent;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ConcurrentLinkedQueue;

public final class Pay {
    // A store's side (PayGoogle, PayRuStore), always called on the UI thread.
    interface Store {
        void start(Activity a);
        void products(List<String> ids);
        void buy(Activity a, String id);
        void finish(String token, boolean consume);
        void restore();

        default void newIntent(Intent intent) {
        }

        default void activityResult(Activity a, int request, int result, Intent data) {
        }
    }

    interface GoogleStore extends Store {
        void buyFor(Activity a, String id, String account);
    }

    private static final ConcurrentLinkedQueue<String> lines = new ConcurrentLinkedQueue<>();
    private static volatile Store store;

    // A line for the game: the kind, then the fields, tab-separated (a
    // field's own tabs and line breaks made spaces; null: "").
    static void push(Object... fields) {
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < fields.length; i++) {
            if (i > 0)
                b.append('\t');
            if (fields[i] != null)
                b.append(fields[i].toString().replace('\t', ' ').replace('\n', ' ').replace('\r', ' '));
        }
        lines.add(b.toString());
    }

    // The JNI transport entry: op 0 connect (arg: GOOGLE / RUSTORE / HUAWEI), 1 products
    // (ids, one per line), 2 buy (id), 3 finish (token; flag: consume),
    // 4 restore, 5 the next line (null: none), 6 buy for account (id + tab + account).
    public static String call(final Activity a, int op, final String arg, final boolean flag) {
        if (op == 5)
            return lines.poll();
        if (op == 0) {
            if (store != null)
                return "";
            try {
                String name = "GOOGLE".equals(arg) ? "engine.PayGoogle" : "RUSTORE".equals(arg) ? "engine.PayRuStore"
                                                                      : "HUAWEI".equals(arg)    ? "engine.PayHuawei"
                                                                                                : "";
                store = (Store)Class.forName(name).getDeclaredConstructor().newInstance();
            } catch (Throwable e) {
                push("UNAVAILABLE", "no " + arg + " store in the APK: " + e);
                return "";
            }
        }
        final Store s = store;
        if (op == 6) {
            if (!(s instanceof GoogleStore) || arg == null)
                return null;
            int separator = arg.indexOf('\t');
            if (separator <= 0 || separator > 1024 || arg.length() - separator != 65)
                return null;
            String id = arg.substring(0, separator);
            String account = arg.substring(separator + 1);
            if (!id.matches("[a-z0-9._]+") || !account.matches("[a-f0-9]{64}"))
                return null;
            a.runOnUiThread(() -> {
                try {
                    ((GoogleStore)s).buyFor(a, id, account);
                } catch (Throwable e) {
                    push("FAILED", id, "Google Play account-bound purchase failed");
                }
            });
            return "";
        }
        if (s == null)
            return "";
        a.runOnUiThread(() -> {
            try {
                switch (op) {
                case 0:
                    s.start(a);
                    break;
                case 1:
                    s.products(split(arg));
                    break;
                case 2:
                    s.buy(a, arg);
                    break;
                case 3:
                    s.finish(arg, flag);
                    break;
                case 4:
                    s.restore();
                    break;
                }
            } catch (Throwable e) {
                if (op == 0)
                    push("UNAVAILABLE", e.toString());
                else
                    push("FAILED", op == 2 ? arg : "", op == 3 ? "store finish failed" : e.toString());
            }
        });
        return "";
    }

    // The activity got an intent (engine.Game: a payment app sends the
    // player back with one).
    static void newIntent(Intent intent) {
        Store s = store;
        if (s != null)
            s.newIntent(intent);
    }

    // A window the store opened came back with this (engine.Game: HMS's
    // purchase window, its HUAWEI ID sign-in).
    static void activityResult(Activity a, int request, int result, Intent data) {
        Store s = store;
        if (s != null)
            s.activityResult(a, request, result, data);
    }

    private static List<String> split(String ids) {
        List<String> list = new ArrayList<>();
        for (String id : ids.split("\n"))
            if (!id.isEmpty())
                list.add(id);
        return list;
    }
}
