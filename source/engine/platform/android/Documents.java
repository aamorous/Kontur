package engine;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.Intent;
import android.content.UriPermission;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.ImageDecoder;
import android.net.Uri;
import android.os.Bundle;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.util.Base64;
import android.util.Size;
import java.io.ByteArrayOutputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Storage Access Framework transport. The client controls navigation and mutations. */
public final class Documents extends Activity {
    private static final int PICK = 1;
    private static final int READ = Intent.FLAG_GRANT_READ_URI_PERMISSION;
    private static final int WRITE = Intent.FLAG_GRANT_WRITE_URI_PERMISSION;
    private static final int MAX_CHILDREN = 16000;
    private static final int MAX_TEXT = 16384;
    private static final String[] COLUMNS = {
        Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
        Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED, Document.COLUMN_FLAGS
    };
    private static final AtomicBoolean picking = new AtomicBoolean();
    private static final AtomicReference<JSONObject> selection = new AtomicReference<>();

    /** Called by the engine from a worker, apart from pick and poll. */
    public static byte[] request(Activity host, byte[] input) {
        try {
            JSONObject request = new JSONObject(new String(input, StandardCharsets.UTF_8));
            JSONObject result = dispatch(host, request);
            return encode(result);
        } catch (Exception exception) {
            return encode(error(exception));
        }
    }

    private static JSONObject dispatch(Activity host, JSONObject request) throws Exception {
        ContentResolver resolver = host.getContentResolver();
        switch (request.getString("op")) {
            case "pick": {
                if (!picking.compareAndSet(false, true)) return status("busy");
                selection.set(null);
                String initial = request.optString("uri");
                host.runOnUiThread(() -> {
                    try {
                        host.startActivity(new Intent(host, Documents.class).putExtra("initial", initial));
                    } catch (RuntimeException exception) {
                        publish(error(exception));
                    }
                });
                return status("ok");
            }
            case "poll": {
                JSONObject result = selection.getAndSet(null);
                return result == null ? status("pending") : result;
            }
            case "roots":
                return roots(resolver);
            case "release": {
                Uri tree = requiredTree(request.getString("uri"));
                for (UriPermission permission : resolver.getPersistedUriPermissions()) {
                    if (tree.equals(permission.getUri())) {
                        resolver.releasePersistableUriPermission(tree, grantFlags(permission));
                        break;
                    }
                }
                return status("ok");
            }
        }

        Uri uri = requiredDocument(request.getString("uri"));
        switch (request.getString("op")) {
            case "stat":
                return status("ok").put("item", stat(resolver, uri));
            case "children":
                return children(resolver, uri);
            case "create": {
                Uri created = DocumentsContract.createDocument(resolver, uri,
                    request.getString("mime"), request.getString("name"));
                if (created != null && uri.getAuthority().equals(created.getAuthority())
                        && documentKey(uri).equals(documentKey(created))) return status("invalid");
                return documentResult(uri, created);
            }
            case "rename":
                return documentResult(uri, DocumentsContract.renameDocument(resolver, uri, request.getString("name")));
            case "move": {
                Uri parent = requiredDocument(request.getString("parent"));
                Uri target = requiredDocument(request.getString("target"));
                if (!uri.getAuthority().equals(target.getAuthority()))
                    return status("different_provider");
                if (!uri.getAuthority().equals(parent.getAuthority()) ||
                        documentKey(uri).equals(documentKey(target)) ||
                        documentKey(parent).equals(documentKey(target))) return status("invalid");
                return documentResult(target, DocumentsContract.moveDocument(resolver, uri, parent, target));
            }
            case "delete":
                return status(DocumentsContract.deleteDocument(resolver, uri) ? "ok" : "failed");
            case "copy_bytes": {
                Uri target = requiredDocument(request.getString("target"));
                JSONObject current = stat(resolver, target);
                if (!documentKey(target).equals(current.getString("key"))
                        || current.getLong("size") != 0
                        || !request.getString("name").equals(current.getString("name"))
                        || request.getLong("modified") != current.getLong("modified")
                        || Document.MIME_TYPE_DIR.equals(current.getString("mime"))) return status("changed");
                return transfer(resolver, uri, target, request.optLong("limit"));
            }
            case "hash":
                return transfer(resolver, uri, null, request.optLong("limit"));
            case "thumbnail":
                return thumbnail(resolver, uri, request.optInt("edge", 144));
            case "preview":
                return bitmapResult(decodeImage(resolver, uri, 1440));
            case "open":
            case "share":
                return send(host, resolver, uri, request.getString("op").equals("share"));
            default:
                return status("unsupported");
        }
    }

    private static JSONObject roots(ContentResolver resolver) throws JSONException {
        JSONArray entries = new JSONArray();
        for (UriPermission grant : resolver.getPersistedUriPermissions()) {
            Uri tree = grant.getUri();
            if (!grant.isReadPermission() || !DocumentsContract.isTreeUri(tree)) continue;
            Uri document = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree));
            JSONObject metadata;
            try {
                metadata = stat(resolver, document).put("available", true);
            } catch (Exception exception) {
                metadata = new JSONObject().put("uri", document.toString())
                    .put("key", documentKey(document)).put("mime", Document.MIME_TYPE_DIR)
                    .put("name", DocumentsContract.getTreeDocumentId(tree)).put("available", false);
            }
            metadata.put("grant", tree.toString()).put("writable", grant.isWritePermission());
            entries.put(metadata);
        }
        return status("ok").put("rows", entries);
    }

    private static int grantFlags(UriPermission permission) {
        return (permission.isReadPermission() ? READ : 0) | (permission.isWritePermission() ? WRITE : 0);
    }

    private static JSONObject children(ContentResolver resolver, Uri directory) throws IOException, JSONException {
        Uri query = DocumentsContract.buildChildDocumentsUriUsingTree(directory, DocumentsContract.getDocumentId(directory));
        JSONArray entries = new JSONArray();
        try (Cursor cursor = resolver.query(query, COLUMNS, null, null, null)) {
            if (cursor == null) throw new FileNotFoundException();
            boolean limited = false;
            int budget = 6000000;
            while (cursor.moveToNext()) {
                JSONObject item = metadata(cursor, directory);
                budget -= item.toString().length();
                if (entries.length() == MAX_CHILDREN || budget < 0) {
                    limited = true;
                    break;
                }
                entries.put(item);
            }
            Bundle extras = cursor.getExtras();
            boolean loading = extras.getBoolean(DocumentsContract.EXTRA_LOADING, false);
            boolean hasError = extras.containsKey(DocumentsContract.EXTRA_ERROR);
            return status("ok").put("rows", entries)
                .put("partial", limited || loading || hasError);
        }
    }

    private static JSONObject stat(ContentResolver resolver, Uri document) throws IOException, JSONException {
        try (Cursor cursor = resolver.query(document, COLUMNS, null, null, null)) {
            if (cursor == null || !cursor.moveToFirst()) throw new FileNotFoundException();
            return metadata(cursor, document);
        }
    }

    private static JSONObject metadata(Cursor cursor, Uri tree) throws JSONException, IOException {
        String id = cursor.getString(0);
        if (id == null || id.length() > MAX_TEXT) throw new IOException("invalid document ID");
        Uri uri = DocumentsContract.buildDocumentUriUsingTree(tree, id);
        String name = cursor.getString(1);
        if (name == null || name.isEmpty()) name = id;
        if (name.length() > MAX_TEXT) throw new IOException("invalid display name");
        String mime = cursor.getString(2);
        int flags = cursor.getInt(5);
        return new JSONObject().put("uri", uri.toString()).put("key", documentKey(uri)).put("name", name)
            .put("mime", mime == null ? "application/octet-stream" : mime)
            .put("size", cursor.isNull(3) ? -1L : cursor.getLong(3))
            .put("modified", cursor.isNull(4) ? 0L : cursor.getLong(4))
            .put("can_create", (flags & Document.FLAG_DIR_SUPPORTS_CREATE) != 0)
            .put("can_rename", (flags & Document.FLAG_SUPPORTS_RENAME) != 0)
            .put("can_delete", (flags & Document.FLAG_SUPPORTS_DELETE) != 0)
            .put("can_move", (flags & Document.FLAG_SUPPORTS_MOVE) != 0)
            .put("virtual_file", (flags & Document.FLAG_VIRTUAL_DOCUMENT) != 0);
    }

    private static JSONObject documentResult(Uri tree, Uri result) throws JSONException {
        if (result == null) return status("failed");
        if (!"content".equals(result.getScheme()) || !tree.getAuthority().equals(result.getAuthority()))
            return status("invalid");
        Uri uri = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getDocumentId(result));
        return status("ok").put("uri", uri.toString());
    }

    private static Uri requiredTree(String value) {
        Uri tree = Uri.parse(value);
        if (!"content".equals(tree.getScheme()) || tree.getAuthority() == null || !DocumentsContract.isTreeUri(tree))
            throw new IllegalArgumentException("invalid tree URI");
        return tree;
    }

    private static Uri requiredDocument(String value) {
        Uri uri = requiredTree(value);
        DocumentsContract.getDocumentId(uri);
        return uri;
    }

    private static String documentKey(Uri document) {
        return document.getAuthority() + "/" + Uri.encode(DocumentsContract.getDocumentId(document));
    }

    private static JSONObject transfer(ContentResolver resolver, Uri source, Uri target, long limit)
            throws IOException, JSONException, NoSuchAlgorithmException {
        if (target != null && documentKey(target).equals(documentKey(source)))
            return status("invalid");
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        long size = 0L;
        try (InputStream reader = resolver.openInputStream(source)) {
            if (reader == null) throw new FileNotFoundException();
            try (OutputStream writer = target == null ? null : resolver.openOutputStream(target, "w")) {
                if (target != null && writer == null) throw new FileNotFoundException();
                byte[] buffer = new byte[65536];
                for (int count; (count = reader.read(buffer)) != -1;) {
                    if (count == 0) throw new IOException("read did not progress");
                    if (limit > 0 && count > limit - size) return status("limit");
                    if (writer != null) writer.write(buffer, 0, count);
                    hash.update(buffer, 0, count);
                    size += count;
                }
            }
        }
        final char[] digits = "0123456789abcdef".toCharArray();
        StringBuilder hex = new StringBuilder(64);
        for (byte value : hash.digest()) hex.append(digits[(value & 255) >>> 4]).append(digits[value & 15]);
        return status("ok").put("digest", hex.toString()).put("size", size);
    }

    private static JSONObject send(Activity host, ContentResolver resolver, Uri uri, boolean share) throws JSONException {
        String type = resolver.getType(uri);
        if (Document.MIME_TYPE_DIR.equals(type)) return status("unsupported");
        if (type == null) type = "application/octet-stream";
        Intent intent = new Intent(share ? Intent.ACTION_SEND : Intent.ACTION_VIEW);
        if (share) {
            intent.setType(type).putExtra(Intent.EXTRA_STREAM, uri);
        } else {
            intent.setDataAndType(uri, type);
        }
        intent.setClipData(ClipData.newRawUri(null, uri));
        intent.addFlags(READ);
        host.startActivity(share ? Intent.createChooser(intent, null) : intent);
        return status("ok");
    }

    private static JSONObject thumbnail(ContentResolver resolver, Uri uri, int requested)
            throws IOException, JSONException {
        int edge = Math.max(24, Math.min(256, requested));
        Bitmap bitmap;
        try {
            bitmap = resolver.loadThumbnail(uri, new Size(edge, edge), null);
        } catch (IOException | UnsupportedOperationException exception) {
            String mime = resolver.getType(uri);
            if (mime == null || !mime.startsWith("image/")) throw new FileNotFoundException();
            bitmap = decodeImage(resolver, uri, edge);
        }
        return bitmapResult(bitmap);
    }

    private static Bitmap decodeImage(ContentResolver resolver, Uri uri, int edge) throws IOException {
        return ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri), (decoder, info, source) -> {
            Size original = info.getSize();
            double scale = Math.min(1.0, (double)edge / Math.max(original.getWidth(), original.getHeight()));
            decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
            decoder.setTargetSize(Math.max(1, (int)(original.getWidth() * scale)),
                Math.max(1, (int)(original.getHeight() * scale)));
        });
    }

    private static JSONObject bitmapResult(Bitmap bitmap) throws IOException, JSONException {
        try {
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes)) throw new IOException();
            return status("ok").put("thumbnail", Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP));
        } finally {
            bitmap.recycle();
        }
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (state != null) return;
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        picker.addFlags(READ | WRITE | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            | Intent.FLAG_GRANT_PREFIX_URI_PERMISSION);
        String initial = getIntent().getStringExtra("initial");
        if (initial != null && !initial.isEmpty()) {
            try { picker.putExtra(DocumentsContract.EXTRA_INITIAL_URI, requiredTree(initial)); }
            catch (IllegalArgumentException ignored) { }
        }
        try {
            startActivityForResult(picker, PICK);
        } catch (RuntimeException exception) {
            publish(error(exception));
            finish();
        }
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request != PICK) return;
        JSONObject answer = status("canceled");
        if (result == RESULT_OK && data != null && data.getData() != null) {
            try {
                Uri tree = requiredTree(data.getData().toString());
                int granted = data.getFlags() & (READ | WRITE);
                if ((granted & READ) == 0) throw new SecurityException();
                getContentResolver().takePersistableUriPermission(tree, granted);
                answer = status("ok").put("uri", tree.toString());
            } catch (Exception exception) {
                answer = error(exception);
            }
        }
        publish(answer);
        finish();
    }

    private static void publish(JSONObject result) {
        selection.set(result);
        picking.set(false);
    }

    private static byte[] encode(JSONObject object) {
        return object.toString().getBytes(StandardCharsets.UTF_8);
    }

    private static JSONObject status(String code) {
        try { return new JSONObject().put("status", code); }
        catch (JSONException impossible) { throw new AssertionError(impossible); }
    }

    private static JSONObject error(Exception exception) {
        if (exception instanceof SecurityException) return status("denied");
        if (exception instanceof FileNotFoundException) return status("missing");
        if (exception instanceof ActivityNotFoundException) return status("no_activity");
        if (exception instanceof UnsupportedOperationException) return status("unsupported");
        if (exception instanceof JSONException || exception instanceof IllegalArgumentException) return status("invalid");
        return status("failed");
    }
}
