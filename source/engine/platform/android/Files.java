// Files.java — the system's file picker (Storage Access Framework) for
// api.file_pick: a see-through activity of its own (a NativeActivity can't
// hear an activity's result), which copies the picked document into the
// app's folder (open) or the app's file out to it (save), writes
// <name>.done ("ok <document name>" or "cancel") for the game to find, and
// closes. Built into classes.dex with TextBox.
package engine;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.provider.DocumentsContract;
import android.content.ContentResolver;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;

public final class Files extends Activity {
    static final int OPEN = 0, SAVE = 1;

    // Opt-in per application. Reading cloud documents is otherwise possible
    // via a provider even when the caller has no network permissions.
    static void configurePicker(Activity host, Intent picker) {
        try {
            Bundle meta = host.getPackageManager().getApplicationInfo(
                host.getPackageName(), PackageManager.GET_META_DATA).metaData;
            if (meta != null && meta.getBoolean("engine.files.localOnly"))
                picker.putExtra(Intent.EXTRA_LOCAL_ONLY, true);
        } catch (PackageManager.NameNotFoundException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    public interface FolderResult {
        void complete(boolean success, String message);
    }

    public static File exportSource(Activity activity, String source) throws Exception {
        File folder = new File(source).getCanonicalFile();
        File privateRoot = activity.getFilesDir().getCanonicalFile();
        if (!folder.getPath().startsWith(privateRoot.getPath() + File.separator) || !folder.isDirectory())
            throw new IOException("Нет подготовленной папки архива");
        return folder;
    }

    public static String exportTitle(String name) {
        String title = name == null ? "" : name.replaceAll("[\\\\/\\p{Cntrl}<>:\"|?*]", "_").trim();
        if (title.isEmpty() || title.equals(".") || title.equals("..")) title = "Архив Контур";
        // A folder name is only a label; source member names remain unchanged.
        int points = title.codePointCount(0, title.length());
        return points <= 60 ? title : title.substring(0, title.offsetByCodePoints(0, 60));
    }

    /** Copy into a new child directory of the user's chosen SAF tree. The
     * source remains app-private and no existing destination is overwritten.
     */
    public static void exportFolder(Activity activity, File source, String title, Uri tree, FolderResult result) {
        new Thread(() -> {
            ArrayList<Uri> created = new ArrayList<>();
            try {
                FolderExportPlan plan = FolderExportPlan.read(source);
                ContentResolver resolver = activity.getContentResolver();
                Uri parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree));
                Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(parent));
                HashSet<String> names = new HashSet<>(), oldIds = new HashSet<>();
                try (Cursor cursor = resolver.query(children, new String[] {DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME}, null, null, null)) {
                    if (cursor == null) throw new IOException("Не удалось прочитать выбранную папку");
                    while (cursor.moveToNext()) { oldIds.add(cursor.getString(0)); names.add(cursor.getString(1)); }
                }
                String base = exportTitle(title), chosen = base;
                int suffix = 2;
                while (names.contains(chosen)) {
                    if (suffix > 10000) throw new IOException("Не удалось выбрать имя новой папки");
                    chosen = base + " (" + suffix++ + ")";
                }
                Uri target = DocumentsContract.createDocument(resolver, parent, DocumentsContract.Document.MIME_TYPE_DIR, chosen);
                if (target == null) throw new IOException("Не удалось создать папку");
                String newId = DocumentsContract.getDocumentId(target);
                if (oldIds.contains(newId) || newId.equals(DocumentsContract.getDocumentId(parent)))
                    throw new IOException("Провайдер не создал отдельную папку");
                created.add(target);
                HashMap<String, Uri> directories = new HashMap<>(); directories.put("", target);
                long written = 0;
                byte[] buffer = new byte[65536];
                for (FolderExportPlan.Entry entry : plan.entries) {
                    int split = entry.path.lastIndexOf('/');
                    String parentPath = split < 0 ? "" : entry.path.substring(0, split);
                    String member = split < 0 ? entry.path : entry.path.substring(split + 1);
                    Uri destination = DocumentsContract.createDocument(resolver, directories.get(parentPath),
                        entry.directory ? DocumentsContract.Document.MIME_TYPE_DIR : mime(member), member);
                    if (destination == null) throw new IOException("Не удалось создать файл: " + member);
                    created.add(destination);
                    try (Cursor cursor = resolver.query(destination, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null)) {
                        if (cursor == null || !cursor.moveToFirst() || !member.equals(cursor.getString(0)))
                            throw new IOException("Провайдер изменил имя файла: " + member);
                    }
                    if (entry.directory) { directories.put(entry.path, destination); continue; }
                    long copied = 0;
                    try (InputStream input = new FileInputStream(entry.file);
                         OutputStream output = resolver.openOutputStream(destination, "w")) {
                        if (output == null) throw new IOException("Папка недоступна для записи");
                        for (int count; (count = input.read(buffer)) != -1;) {
                            written += count; copied += count;
                            if (written > FolderExportPlan.MAX_BYTES || copied > entry.bytes)
                                throw new IOException("Подготовленные файлы архива изменились");
                            output.write(buffer, 0, count);
                        }
                        if (copied != entry.bytes) throw new IOException("Файл архива изменился во время копирования");
                    }
                }
                result.complete(true, "Извлечено в папку «" + chosen + "»");
            } catch (Exception error) {
                boolean removed = true;
                for (int index = created.size() - 1; index >= 0; index--) {
                    try { removed &= DocumentsContract.deleteDocument(activity.getContentResolver(), created.get(index)); }
                    catch (Exception ignored) { removed = false; }
                }
                String message = error.getMessage() == null ? "Не удалось извлечь файлы" : error.getMessage();
                if (!removed) message += "; в новой папке могли остаться неполные файлы";
                result.complete(false, message);
            }
        }, "kontur-extract-folder").start();
    }

    public static void start(final Activity a, final int mode, final String name, final String title) {
        start(a, mode, name, title, 0);
    }

    public static void start(final Activity a, final int mode, final String name, final String title, final int limit) {
        a.runOnUiThread(new Runnable() {
            public void run() {
                Intent i = new Intent(a, Files.class);
                i.putExtra("mode", mode);
                i.putExtra("name", name);
                i.putExtra("title", title);
                i.putExtra("limit", limit);
                try {
                    a.startActivity(i);
                } catch (RuntimeException e) {
                    if (new File(name).isAbsolute()) complete(new File(name), "error Не удалось открыть диалог");
                }
            }
        });
    }

    int mode;
    String name;

    // The engine's folder for the app's files (platform/os_native.odin's pref_dir).
    File dir() {
        File d = new File(new File(getFilesDir(), "engine"), "game");
        d.mkdirs();
        return d;
    }

    // The file `name` says: a whole path as it is (what the game passes: its
    // files_dir and the name), else a name in the engine's folder.
    File file() {
        File f = name.startsWith("/") ? new File(name) : new File(dir(), name);
        File parent = f.getParentFile();
        if (parent != null)
            parent.mkdirs();
        return f;
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        mode = getIntent().getIntExtra("mode", OPEN);
        name = getIntent().getStringExtra("name");
        if (state != null)
            return; // (turned: the picker is already up)
        new File(file().getPath() + ".done").delete();
        Intent i;
        if (mode == SAVE) {
            i = new Intent(Intent.ACTION_CREATE_DOCUMENT);
            String title = getIntent().getStringExtra("title");
            i.setType(mime(title));
            i.putExtra(Intent.EXTRA_TITLE, getIntent().getStringExtra("title"));
        } else {
            i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            i.setType("*/*");
        }
        i.addCategory(Intent.CATEGORY_OPENABLE);
        configurePicker(this, i);
        try {
            startActivityForResult(i, 1);
        } catch (Exception e) {
            done("cancel");
            finish();
        }
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        Uri uri = data != null ? data.getData() : null;
        if (result != RESULT_OK || uri == null) {
            done("cancel");
            finish();
            return;
        }
        final int limit = getIntent().getIntExtra("limit", 0);
        final File local = file();
        new Thread(() -> {
            File pending = null;
            try {
                if (!"content".equals(uri.getScheme())) throw new IOException("Ожидался документ Android");
                if (limit > 0 && (!local.getCanonicalFile().getParentFile().equals(getFilesDir().getCanonicalFile())
                        || java.nio.file.Files.isSymbolicLink(local.toPath()))) {
                    throw new IOException("Недопустимый путь передачи");
                }
                if (mode == SAVE) {
                    if (limit > 0 && local.length() > limit) throw new IOException("Превышен размер файла");
                    try (InputStream in = new FileInputStream(local);
                         OutputStream out = getContentResolver().openOutputStream(uri, "wt")) {
                        transfer(in, out, limit);
                    }
                } else {
                    pending = File.createTempFile("pick-", ".tmp", local.getParentFile());
                    try (InputStream in = getContentResolver().openInputStream(uri);
                         OutputStream out = new FileOutputStream(pending)) {
                        transfer(in, out, limit);
                    }
                    if (!pending.renameTo(local)) throw new IOException("Не удалось завершить импорт");
                }
                complete(local, "ok " + displayName(uri));
            } catch (Exception e) {
                complete(local, "error " + (e.getMessage() == null ? "Ошибка передачи" : e.getMessage()));
            } finally {
                if (pending != null) pending.delete();
                runOnUiThread(() -> {
                    finish();
                    overridePendingTransition(0, 0);
                });
            }
        }, "kontur-document").start();
    }

    String displayName(Uri uri) {
        try (Cursor c = getContentResolver().query(uri, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst())
                return c.getString(0);
        } catch (Exception e) {
        }
        String s = uri.getLastPathSegment();
        return s != null ? s : "";
    }

    void done(String answer) {
        complete(file(), answer);
    }

    // A poll must never observe the marker between creation and the last byte.
    static void complete(File local, String answer) {
        File pending = null;
        try {
            pending = File.createTempFile("result-", ".tmp", local.getParentFile());
            try (OutputStream out = new FileOutputStream(pending)) {
                out.write(answer.getBytes("UTF-8"));
            }
            if (!pending.renameTo(new File(local.getPath() + ".done")))
                throw new IOException("Не удалось подтвердить передачу");
        } catch (IOException e) {
            android.util.Log.w("Kontur", "Could not write picker result");
        } finally {
            if (pending != null) pending.delete();
        }
    }

    static void copy(InputStream in, OutputStream out) throws Exception {
        try (InputStream source = in; OutputStream destination = out) {
            transfer(source, destination, 0);
        }
    }

    static void transfer(InputStream in, OutputStream out, int limit) throws IOException {
        if (in == null || out == null) throw new IOException("Документ недоступен");
        byte[] buf = new byte[65536];
        long count = 0;
        for (int n; (n = in.read(buf)) != -1;) {
            count += n;
            if (limit > 0 && count > limit) throw new IOException("Превышен размер файла");
            out.write(buf, 0, n);
        }
    }

    // A saved file's type, by its name's ending (the picker offers the right apps and folders).
    static String mime(String title) {
        String t = title == null ? "" : title.toLowerCase(Locale.ROOT);
        if (t.endsWith(".pdf"))
            return "application/pdf";
        if (t.endsWith(".png"))
            return "image/png";
        if (t.endsWith(".apng")) return "image/apng";
        if (t.endsWith(".wav")) return "audio/wav";
        if (t.endsWith(".ogg")) return "audio/ogg";
        if (t.endsWith(".dxf"))
            return "image/vnd.dxf";
        if (t.endsWith(".glb"))
            return "model/gltf-binary";
        if (t.endsWith(".stl"))
            return "model/stl";
        if (t.endsWith(".svg")) return "image/svg+xml";
        if (t.endsWith(".step") || t.endsWith(".stp")) return "model/step";
        if (t.endsWith(".fcstd")) return "application/x-freecad";
        if (t.endsWith(".ifc")) return "application/x-ifc";
        if (t.endsWith(".obj")) return "model/obj";
        if (t.endsWith(".gltf")) return "model/gltf+json";
        if (t.endsWith(".qet")) return "application/x-qet-project";
        if (t.endsWith(".shcm")) return "application/vnd.kontur.project";
        if (t.endsWith(".zip")) return "application/zip";
        if (t.endsWith(".xz")) return "application/x-xz";
        if (t.endsWith(".tar")) return "application/x-tar";
        if (t.endsWith(".txz")) return "application/x-xz-compressed-tar";
        int dot = t.lastIndexOf('.');
        String guessed = dot >= 0 ? android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(t.substring(dot + 1)) : null;
        return guessed == null ? "application/octet-stream" : guessed;
    }
}

// Host-testable preflight, shared by the real SAF copy. No source symlink or
// special file may make an archive export leave the materialized directory.
final class FolderExportPlan {
    static final long MAX_BYTES = 64L * 1024 * 1024;
    static final int MAX_ENTRIES = 4096, MAX_DEPTH = 64;
    static final class Entry {
        final File file; final String path; final boolean directory; final long bytes;
        Entry(File file, String path, boolean directory, long bytes) {
            this.file = file; this.path = path; this.directory = directory; this.bytes = bytes;
        }
    }
    final ArrayList<Entry> entries = new ArrayList<>();
    private long total;
    static FolderExportPlan read(File folder) throws Exception {
        if (java.nio.file.Files.isSymbolicLink(folder.toPath()) || !folder.isDirectory())
            throw new IOException("Нет подготовленной папки архива");
        FolderExportPlan plan = new FolderExportPlan();
        plan.walk(folder.getCanonicalFile(), "", 0);
        return plan;
    }
    private void walk(File directory, String prefix, int depth) throws Exception {
        if (depth > MAX_DEPTH) throw new IOException("Слишком много вложенных папок");
        File[] children = directory.listFiles();
        if (children == null) throw new IOException("Не удалось прочитать подготовленные файлы");
        java.util.Arrays.sort(children, (a, b) -> a.getName().compareTo(b.getName()));
        for (File child : children) {
            if (entries.size() >= MAX_ENTRIES) throw new IOException("В архиве слишком много файлов");
            String name = child.getName();
            boolean control = false;
            for (int i = 0; i < name.length(); i++) control |= name.charAt(i) < 32 || name.charAt(i) == 127;
            if (name.isEmpty() || name.equals(".") || name.equals("..") || name.indexOf('\\') >= 0 || name.indexOf('/') >= 0 || control)
                throw new IOException("Недопустимое имя файла архива");
            if (java.nio.file.Files.isSymbolicLink(child.toPath()) || !child.getCanonicalFile().equals(child.getAbsoluteFile()))
                throw new IOException("Символические ссылки не извлекаются");
            boolean directoryEntry = child.isDirectory();
            if (!directoryEntry && !child.isFile()) throw new IOException("Неподдерживаемая запись архива");
            long bytes = directoryEntry ? 0 : child.length();
            if (bytes > MAX_BYTES - total) throw new IOException("Распакованные файлы больше64МиБ");
            total += bytes;
            String path = prefix.isEmpty() ? name : prefix + "/" + name;
            entries.add(new Entry(child, path, directoryEntry, bytes));
            if (directoryEntry) walk(child, path, depth + 1);
        }
    }
}
