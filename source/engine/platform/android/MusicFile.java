package engine;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.res.AssetFileDescriptor;
import android.database.Cursor;
import android.media.AudioFormat;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.os.Bundle;
import android.os.SystemClock;
import android.provider.OpenableColumns;
import android.system.Os;
import android.system.OsConstants;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** SAF selection and MediaCodec bridge for engine:musicfile. */
public final class MusicFile extends Activity {
    private static final int PICK = 0, POLL = 1, INFO = 2, COVER = 3, CLIP = 4, RELEASE = 5;
    private static final int OK = 0, PENDING = 1, CANCELLED = 2, BUSY = 3, UNAVAILABLE = 4,
        INVALID = 5, ACCESS = 6, NO_AUDIO = 7, PROTECTED = 8, OUTSIDE = 9, DECODE = 10, LIMIT = 11;
    private static final int MAX_RATE = 192000, MAX_ART = 2 * 1024 * 1024;
    private static final long SECOND = 1000000L, MAX_TRACK_TIME = 3153600000L * SECOND;
    private static final int READ = Intent.FLAG_GRANT_READ_URI_PERMISSION;
    private static final AtomicBoolean picking = new AtomicBoolean();
    private static final AtomicReference<Reply> selection = new AtomicReference<>();

    public static final class Reply {
        public final int status;
        public byte[] title, locator, art;
        public long duration;
        public int rate, count;
        public float[] samples;

        Reply(int status) { this.status = status; }
    }

    private static final class MediaFailure extends IOException {
        final int code;
        MediaFailure(int code) { this.code = code; }
    }

    public static Reply request(Activity host, int operation, byte[] location, long start, long duration) {
        if (operation == PICK) {
            if (!picking.compareAndSet(false, true)) return new Reply(BUSY);
            selection.set(null);
            host.runOnUiThread(() -> {
                try {
                    host.startActivity(new Intent(host, MusicFile.class));
                } catch (RuntimeException error) {
                    publish(new Reply(UNAVAILABLE));
                }
            });
            return new Reply(OK);
        }
        if (operation == POLL) {
            Reply ready = selection.getAndSet(null);
            return ready != null ? ready : new Reply(PENDING);
        }
        try {
            Uri uri = Uri.parse(new String(location, StandardCharsets.UTF_8));
            if (!ContentResolver.SCHEME_CONTENT.equals(uri.getScheme()) || uri.getAuthority() == null)
                return new Reply(INVALID);
            Context context = host.getApplicationContext();
            switch (operation) {
                case INFO: return inspect(context, uri);
                case COVER: return artwork(context, uri);
                case CLIP:
                    if (start < 0 || start > MAX_TRACK_TIME || duration < 1 || duration > 30 * SECOND)
                        return new Reply(INVALID);
                    try (AudioInput input = new AudioInput(context, uri)) {
                        return decode(input, start, duration);
                    }
                case RELEASE:
                    for (android.content.UriPermission permission : context.getContentResolver().getPersistedUriPermissions()) {
                        if (uri.equals(permission.getUri()) && permission.isReadPermission()) {
                            context.getContentResolver().releasePersistableUriPermission(uri, READ);
                            break;
                        }
                    }
                    return new Reply(OK);
                default: return new Reply(INVALID);
            }
        } catch (MediaFailure failure) {
            return new Reply(failure.code);
        } catch (SecurityException | FileNotFoundException failure) {
            return new Reply(ACCESS);
        } catch (MediaCodec.CryptoException failure) {
            return new Reply(PROTECTED);
        } catch (IOException | IllegalStateException | IllegalArgumentException failure) {
            return new Reply(DECODE);
        } catch (OutOfMemoryError limit) {
            return new Reply(LIMIT);
        }
    }

    private static long takeDuration(MediaFormat format) {
        if (!format.containsKey(MediaFormat.KEY_DURATION)) return 0;
        long duration = format.getLong(MediaFormat.KEY_DURATION);
        return duration > 0 && duration <= MAX_TRACK_TIME ? duration : 0;
    }

    // An AssetFileDescriptor may refer to a subrange of a larger file.
    // Reject an unseekable provider pipe rather than caching a whole recording.
    private static AssetFileDescriptor descriptor(Context context, Uri uri) throws IOException {
        AssetFileDescriptor file = context.getContentResolver().openAssetFileDescriptor(uri, "r");
        if (file == null) throw new FileNotFoundException();
        try {
            Os.lseek(file.getFileDescriptor(), 0, OsConstants.SEEK_CUR);
        } catch (android.system.ErrnoException failure) {
            file.close();
            throw new MediaFailure(DECODE);
        }
        return file;
    }

    private static final class AudioInput implements AutoCloseable {
        final AssetFileDescriptor file;
        final MediaExtractor extractor = new MediaExtractor();
        MediaFormat format;
        String mime;
        long duration, origin;

        AudioInput(Context context, Uri uri) throws IOException {
            try {
                file = descriptor(context, uri);
            } catch (IOException | RuntimeException failure) {
                extractor.release();
                throw failure;
            }
            boolean ready = false;
            try {
                if (file.getDeclaredLength() < 0) {
                    if (file.getStartOffset() != 0) throw new MediaFailure(DECODE);
                    extractor.setDataSource(file.getFileDescriptor());
                } else {
                    extractor.setDataSource(file.getFileDescriptor(), file.getStartOffset(), file.getDeclaredLength());
                }
                if (extractor.getDrmInitData() != null) throw new MediaFailure(PROTECTED);
                for (int i = 0; i < extractor.getTrackCount(); ++i) {
                    MediaFormat track = extractor.getTrackFormat(i);
                    String type = track.getString(MediaFormat.KEY_MIME);
                    if (type != null && type.startsWith("audio/")) {
                        mime = type;
                        format = track;
                        duration = takeDuration(track);
                        extractor.selectTrack(i);
                        break;
                    }
                }
                if (format == null) throw new MediaFailure(NO_AUDIO);
                if ((extractor.getSampleFlags() & MediaExtractor.SAMPLE_FLAG_ENCRYPTED) != 0)
                    throw new MediaFailure(PROTECTED);
                origin = Math.max(0, extractor.getSampleTime());
                if (origin > MAX_TRACK_TIME) throw new MediaFailure(DECODE);
                ready = true;
            } finally {
                if (!ready) close();
            }
        }

        @Override public void close() throws IOException {
            try { extractor.release(); }
            finally { file.close(); }
        }
    }

    private static MediaMetadataRetriever retriever(AssetFileDescriptor file) throws IOException {
        MediaMetadataRetriever retriever = new MediaMetadataRetriever();
        boolean ready = false;
        try {
            if (file.getDeclaredLength() < 0) {
                if (file.getStartOffset() != 0) throw new IllegalArgumentException();
                retriever.setDataSource(file.getFileDescriptor());
            } else {
                retriever.setDataSource(file.getFileDescriptor(), file.getStartOffset(), file.getDeclaredLength());
            }
            ready = true;
            return retriever;
        } finally {
            if (!ready) retriever.release();
        }
    }

    private static Reply inspect(Context context, Uri uri) throws IOException {
        try (AudioInput input = new AudioInput(context, uri)) {
            Reply reply = new Reply(OK);
            reply.duration = input.duration;
            String title = null;
            // Extractor owns track information. MetadataRetriever is best effort
            // because its supported container set varies across Android releases.
            try {
                MediaMetadataRetriever tags = retriever(input.file);
                try {
                    title = tags.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE);
                    if (reply.duration == 0) {
                        String ms = tags.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);
                        if (ms != null) {
                            long millis = Long.parseLong(ms);
                            if (millis > 0 && millis <= MAX_TRACK_TIME / 1000) reply.duration = millis * 1000;
                        }
                    }
                } finally {
                    tags.release();
                }
            } catch (IOException | RuntimeException ignored) {}
            if (title == null || title.isEmpty()) title = displayName(context, uri);
            reply.title = text(title);
            return reply;
        }
    }

    private static Reply artwork(Context context, Uri uri) throws IOException {
        try (AudioInput input = new AudioInput(context, uri)) {
            Reply reply = new Reply(OK);
            // Retrieval has no bounded picture-read API. Limit the source for
            // this optional metadata operation, independently of clip length.
            long bytes = input.file.getLength();
            if (bytes <= 0 || bytes > 64L * 1024 * 1024) return reply;
            try {
                MediaMetadataRetriever tags = retriever(input.file);
                try {
                    byte[] picture = tags.getEmbeddedPicture();
                    if (picture != null) {
                        if (picture.length > MAX_ART) return new Reply(LIMIT);
                        reply.art = picture;
                    }
                } finally {
                    tags.release();
                }
            } catch (IOException | RuntimeException ignored) {}
            return reply;
        }
    }

    private static final class Window {
        final long first, end, duration;
        final Reply reply = new Reply(OK);
        int channels, encoding, width;

        Window(long first, long duration) {
            this.first = first;
            this.duration = duration;
            end = first + duration;
        }

        void format(MediaFormat output) throws IOException {
            int rate = output.getInteger(MediaFormat.KEY_SAMPLE_RATE);
            int count = output.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
            int code = output.containsKey(MediaFormat.KEY_PCM_ENCODING) ?
                output.getInteger(MediaFormat.KEY_PCM_ENCODING) : AudioFormat.ENCODING_PCM_16BIT;
            if (rate <= 0 || rate > MAX_RATE || count <= 0 || count > 32)
                throw new MediaFailure(LIMIT);
            if (reply.count != 0 && (rate != reply.rate || count != channels || code != encoding))
                throw new MediaFailure(DECODE);
            switch (code) {
                case AudioFormat.ENCODING_PCM_8BIT: width = 1; break;
                case AudioFormat.ENCODING_PCM_16BIT: width = 2; break;
                case AudioFormat.ENCODING_PCM_24BIT_PACKED: width = 3; break;
                case AudioFormat.ENCODING_PCM_32BIT:
                case AudioFormat.ENCODING_PCM_FLOAT: width = 4; break;
                default: throw new MediaFailure(DECODE);
            }
            if (reply.samples == null || rate != reply.rate) {
                reply.samples = new float[(int)((duration * rate + SECOND - 1) / SECOND)];
            }
            channels = count;
            encoding = code;
            reply.rate = rate;
        }

        private float sample(ByteBuffer data, int at) {
            switch (encoding) {
                case AudioFormat.ENCODING_PCM_8BIT: return ((data.get(at) & 255) - 128) / 128f;
                case AudioFormat.ENCODING_PCM_16BIT: return data.getShort(at) / 32768f;
                case AudioFormat.ENCODING_PCM_24BIT_PACKED:
                    int packed = (data.get(at) & 255) | ((data.get(at + 1) & 255) << 8) | (data.get(at + 2) << 16);
                    return packed / 8388608f;
                case AudioFormat.ENCODING_PCM_32BIT: return data.getInt(at) / 2147483648f;
                default: return data.getFloat(at);
            }
        }

        private int frame(long delta, int available) {
            if (delta <= 0) return 0;
            if (delta > SECOND * 128L) return available;
            long count = (delta * reply.rate + SECOND - 1) / SECOND;
            return (int)Math.min(available, count);
        }

        boolean append(ByteBuffer data, MediaCodec.BufferInfo info) throws IOException {
            if (info.presentationTimeUs < -MAX_TRACK_TIME || info.presentationTimeUs > 2 * MAX_TRACK_TIME)
                throw new MediaFailure(DECODE);
            if (info.presentationTimeUs >= end) return true;
            if (data == null || info.offset < 0 || info.size > data.capacity() - info.offset ||
                width == 0 || info.size % (width * channels) != 0)
                throw new MediaFailure(DECODE);
            data = data.duplicate().order(ByteOrder.nativeOrder());
            data.limit(info.offset + info.size);
            int available = info.size / (width * channels);
            int lo = frame(first - info.presentationTimeUs, available);
            int hi = frame(end - info.presentationTimeUs, available);
            for (int i = lo; i < hi && reply.count < reply.samples.length; ++i) {
                float together = 0;
                int at = info.offset + i * width * channels;
                for (int ch = 0; ch < channels; ++ch, at += width) together += sample(data, at);
                float mono = together / channels;
                reply.samples[reply.count++] = Float.isFinite(mono) ? Math.max(-1, Math.min(1, mono)) : 0;
            }
            return reply.count == reply.samples.length || hi < available;
        }
    }

    private static Reply decode(AudioInput input, long start, long duration) throws IOException {
        if (input.duration > 0 && start >= input.duration) throw new MediaFailure(OUTSIDE);
        long first = input.origin + start;
        Window window = new Window(first, duration);
        // Some codecs need warm-up samples after seeking. The discarded data
        // stays in codec buffers and is trimmed by presentation timestamps.
        if (start > 0) input.extractor.seekTo(Math.max(input.origin, first - 150000), MediaExtractor.SEEK_TO_PREVIOUS_SYNC);
        MediaCodec codec;
        try { codec = MediaCodec.createDecoderByType(input.mime); }
        catch (IllegalArgumentException | IOException unsupported) { throw new MediaFailure(NO_AUDIO); }

        try {
            codec.configure(input.format, null, null, 0);
            codec.start();
            boolean fed = false, done = false, haveFormat = false;
            MediaCodec.BufferInfo decoded = new MediaCodec.BufferInfo();
            long deadline = SystemClock.elapsedRealtime() + 45000;
            while (!done && SystemClock.elapsedRealtime() < deadline) {
                if (!fed) {
                    int slot = codec.dequeueInputBuffer(5000);
                    if (slot >= 0) fed = feed(input.extractor, codec, slot);
                }
                int slot = codec.dequeueOutputBuffer(decoded, 5000);
                if (slot == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    window.format(codec.getOutputFormat());
                    haveFormat = true;
                } else if (slot >= 0) {
                    try {
                        if (decoded.size > 0 && (decoded.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                            if (!haveFormat) {
                                window.format(codec.getOutputFormat(slot));
                                haveFormat = true;
                            }
                            done = window.append(codec.getOutputBuffer(slot), decoded);
                        }
                        done |= (decoded.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0;
                    } finally {
                        codec.releaseOutputBuffer(slot, false);
                    }
                }
            }
            if (!done) throw new MediaFailure(DECODE);
            if (window.reply.count == 0) throw new MediaFailure(OUTSIDE);
            return window.reply;
        } finally {
            codec.release();
        }
    }

    private static boolean feed(MediaExtractor extractor, MediaCodec codec, int slot) throws IOException {
        long size = extractor.getSampleSize();
        if (size < 0) {
            codec.queueInputBuffer(slot, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
            return true;
        }
        if ((extractor.getSampleFlags() & MediaExtractor.SAMPLE_FLAG_ENCRYPTED) != 0)
            throw new MediaFailure(PROTECTED);
        ByteBuffer buffer = codec.getInputBuffer(slot);
        if (buffer == null || size > buffer.capacity()) throw new MediaFailure(LIMIT);
        buffer.clear();
        int count = extractor.readSampleData(buffer, 0);
        if (count < 0 || count != size) throw new MediaFailure(DECODE);
        long at = extractor.getSampleTime();
        if (at < -MAX_TRACK_TIME || at > 2 * MAX_TRACK_TIME) throw new MediaFailure(DECODE);
        codec.queueInputBuffer(slot, 0, count, at, 0);
        extractor.advance();
        return false;
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (state != null) return;
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
            .addFlags(READ | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            .putExtra(Intent.EXTRA_MIME_TYPES, new String[] {"audio/*", "video/mp4", "application/ogg", "application/octet-stream"});
        Files.configurePicker(this, picker);
        try { startActivityForResult(picker, 1); }
        catch (RuntimeException failure) {
            publish(new Reply(UNAVAILABLE));
            finish();
        }
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request != 1) return;
        Uri uri = data == null ? null : data.getData();
        if (result != RESULT_OK || uri == null) {
            publish(new Reply(CANCELLED));
            finish();
        } else if (!ContentResolver.SCHEME_CONTENT.equals(uri.getScheme())) {
            publish(new Reply(INVALID));
            finish();
        } else {
            if ((data.getFlags() & Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION) != 0) {
                try { getContentResolver().takePersistableUriPermission(uri, READ); }
                catch (SecurityException ignored) { /* The temporary read grant remains usable. */ }
            }
            new Thread(() -> {
                Reply chosen = new Reply(OK);
                chosen.title = text(displayName(getApplicationContext(), uri));
                chosen.locator = text(uri.toString());
                publish(chosen);
                runOnUiThread(this::finish);
            }, "kontur-music-picker").start();
        }
    }

    private static void publish(Reply reply) {
        selection.set(reply);
        picking.set(false);
    }

    private static byte[] text(String value) {
        if (value == null || value.length() > 4096) return null;
        return value.getBytes(StandardCharsets.UTF_8);
    }

    private static String displayName(Context context, Uri uri) {
        try (Cursor cursor = context.getContentResolver().query(uri, new String[] {OpenableColumns.DISPLAY_NAME},
                null, null, null)) {
            if (cursor != null && cursor.moveToFirst() && cursor.getColumnCount() != 0) {
                String name = cursor.getString(0);
                if (name != null && !name.isEmpty()) return name;
            }
        } catch (RuntimeException ignored) {}
        return "Аудиофайл";
    }
}
