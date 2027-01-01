package engine;

import android.content.Context;
import android.content.res.AssetManager;
import java.io.File;
import java.io.FileInputStream;
import android.os.ParcelFileDescriptor;
import java.io.IOException;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

/** Entry point shared by NativeActivity and native worker processes. */
public final class PackedMain {
    private static boolean loaded;

    private PackedMain() {}

    private static native boolean unpack(AssetManager assets, int descriptor);
    private static native boolean bind(String path);

    private static boolean matches(File file, String hash) throws IOException {
        if (!file.isFile()) return false;
        try (FileInputStream in = new FileInputStream(file)) {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] buffer = new byte[65536];
            int count;
            while ((count = in.read(buffer)) > 0) digest.update(buffer, 0, count);
            byte[] actual = digest.digest();
            for (int i = 0; i < actual.length; i++) {
                int expected = Integer.parseInt(hash.substring(i*2, i*2+2), 16);
                if (expected != (actual[i] & 255)) return false;
            }
            return true;
        } catch (NoSuchAlgorithmException e) {
            throw new AssertionError(e);
        }
    }

    public static synchronized void load(Context context) {
        if (loaded) return;
        System.loadLibrary("main");
        String hash = MainDigest.VALUE;
        if (!hash.isEmpty()) {
            File directory = context.getCodeCacheDir();
            File module = new File(directory, "kontur-" + hash + ".so");
            try {
                if (!matches(module, hash)) {
                    File tmp = File.createTempFile("kontur-", ".tmp", directory);
                    try {
                        // Each process owns its temporary file. Publish only complete,
                        // read-only code matching the digest from the installed APK.
                        try (ParcelFileDescriptor output = ParcelFileDescriptor.open(tmp, ParcelFileDescriptor.MODE_READ_WRITE)) {
                            if (!tmp.setReadOnly() || !unpack(context.getAssets(), output.getFd()))
                                throw new IOException("Cannot unpack native runtime");
                            output.getFileDescriptor().sync();
                        }
                        if (!matches(tmp, hash) || !tmp.renameTo(module))
                            throw new IOException("Cannot install native runtime");
                    } finally {
                        tmp.delete();
                    }
                }
                String path = module.getAbsolutePath();
                System.load(path);
                if (!bind(path)) throw new UnsatisfiedLinkError("Missing native activity");
                File[] stale = directory.listFiles();
                if (stale != null) for (File file : stale) {
                    if (!file.equals(module) && file.getName().matches("kontur-[a-f0-9]{64}\\.so"))
                        file.delete();
                }
            } catch (IOException e) {
                throw new IllegalStateException("Native runtime unavailable", e);
            }
        }
        loaded = true;
    }
}
