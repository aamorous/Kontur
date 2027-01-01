// Opener.java — a file opened from another app (a file manager's "Open
// with", a messenger's "Share"): the manifest's ANDROID_OPENS puts this
// see-through activity in the system's list for those files. It copies the
// document into the app's folder as incoming.bin, writes incoming.bin.done
// ("ok <document name>", as Files.java does for the picker) for the game to
// find, brings the game up (its task as it was, or a new one) and closes.
// Built into classes.dex with Files.
package engine;

import android.app.Activity;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;

public final class Opener extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        Intent in = getIntent();
        Uri uri = in.getData();
        if (uri == null && Intent.ACTION_SEND.equals(in.getAction()))
            uri = in.getParcelableExtra(Intent.EXTRA_STREAM);
        if (uri != null) {
            File dir = new File(new File(getFilesDir(), "engine"), "game");
            dir.mkdirs();
            File file = new File(dir, "incoming.bin");
            String answer;
            try {
                Files.copy(getContentResolver().openInputStream(uri), new FileOutputStream(file));
                answer = "ok " + displayName(uri);
            } catch (Exception e) {
                answer = "error " + e.getMessage();
            }
            try (OutputStream o = new FileOutputStream(file.getPath() + ".done")) {
                o.write(answer.getBytes("UTF-8"));
            } catch (Exception e) {
            }
        }
        // the game: its task brought up as the launcher does (a new one if none)
        Intent game = getPackageManager().getLaunchIntentForPackage(getPackageName());
        if (game != null) {
            game.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED);
            startActivity(game);
        }
        finish();
        overridePendingTransition(0, 0);
    }

    String displayName(Uri uri) {
        try (Cursor c = getContentResolver().query(uri, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst())
                return c.getString(0);
        } catch (Exception e) {
        }
        String s = uri.getLastPathSegment();
        if (s == null)
            return "";
        int i = s.lastIndexOf('/');
        return i >= 0 ? s.substring(i + 1) : s;
    }
}
