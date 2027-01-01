package engine;

import android.media.MediaRecorder;
import java.io.File;
import java.io.RandomAccessFile;
import java.nio.file.Files;
import java.util.Arrays;

public final class AudioQuickTest {
    private AudioQuickTest() {}

    public static void main(String[] args) throws Exception {
        musicInputOrder();
        tileWithoutDialog();
        tileInEditor();
        coldStartIsNotARecording();
        timeWithoutFrames();
        firstBackgroundUse();
        silenceIsNotAClip();
        cancelOverridesFinish();
        cacheIsAtomicAndChecksOwnership();
        System.out.println("AudioQuick: input presets, tile, timeout, silent input, concurrent cancellation, cache and expiry passed");
    }

    private static void musicInputOrder() {
        int mic = MediaRecorder.AudioSource.MIC;
        int dry = MediaRecorder.AudioSource.VOICE_RECOGNITION;
        int raw = MediaRecorder.AudioSource.UNPROCESSED;
        assert Arrays.equals(AudioQuick.Labels.inputSources(false, "true"), new int[]{mic});
        assert Arrays.equals(AudioQuick.Labels.inputSources(true, null), new int[]{dry, mic});
        assert Arrays.equals(AudioQuick.Labels.inputSources(true, "false"), new int[]{dry, mic});
        assert Arrays.equals(AudioQuick.Labels.inputSources(true, "true"), new int[]{raw, dry, mic});
    }

    private static void tileWithoutDialog() {
        AudioQuick.TileRequest request = new AudioQuick.TileRequest();
        assert request.poll(123) == AudioQuick.TILE_NONE;
        int first = request.start(1000);
        assert first != 0;
        assert request.start(5000) == 0;
        assert request.poll(10999) == AudioQuick.TILE_PENDING;
        assert request.poll(11000) == AudioQuick.TILE_ERROR;
        assert request.poll(11001) == AudioQuick.TILE_NONE;
        request.answer(first, AudioQuick.TILE_ADDED);
        assert request.poll(12000) == AudioQuick.TILE_ADDED;
        request.answer(first, AudioQuick.TILE_DECLINED);
        assert request.poll(12001) == AudioQuick.TILE_NONE;
        int second = request.start(13000);
        int third = request.start(30000);
        assert second != 0 && third != 0 && second != third;
        request.answer(second, AudioQuick.TILE_ADDED);
        assert request.poll(30001) == AudioQuick.TILE_PENDING;
        request.answer(third, AudioQuick.TILE_DECLINED);
        assert request.poll(30002) == AudioQuick.TILE_DECLINED;
        assert request.poll(31000) == AudioQuick.TILE_NONE;
    }

    private static void tileInEditor() {
        AudioQuick.TileRequest tile = new AudioQuick.TileRequest();
        assert !tile.known() && !tile.pinned();
        tile.restore(true);
        assert tile.pinned() && !tile.remember(true);
        int request = tile.start(0);
        assert tile.remember(false);
        tile.restore(true);
        assert !tile.pinned();
        assert tile.poll(42) == AudioQuick.TILE_DECLINED;
        assert !tile.answer(request, AudioQuick.TILE_ALREADY);
        assert tile.poll(43) == AudioQuick.TILE_NONE;
        int again = tile.start(50);
        assert tile.answer(again, AudioQuick.TILE_ADDED);
        assert tile.remember(true);
        assert tile.poll(60) == AudioQuick.TILE_ADDED;
        assert tile.pinned() && tile.poll(90) == AudioQuick.TILE_NONE;
        assert tile.remember(false);
        assert !tile.pinned() && tile.poll(100) == AudioQuick.TILE_NONE;
    }

    private static void firstBackgroundUse() {
        assert !AudioQuick.Labels.needsExplanation(null, null, true);
        assert AudioQuick.Labels.needsExplanation("record", null, false);
        assert !AudioQuick.Labels.needsExplanation("record", "record", false);
        assert AudioQuick.Labels.needsExplanation("record", "record", true);
        assert AudioQuick.Labels.needsExplanation("new purpose", "record", false);
    }

    private static void silenceIsNotAClip() {
        short[] sound = new short[48000];
        AudioQuick.Clip clip = new AudioQuick.Clip(1, 0, 1000, 48000, 47999, sound);
        assert !clip.hasSignal(0);
        Arrays.fill(sound, (short)41);
        assert !clip.hasSignal(0);
        sound[47998] = 42;
        sound[47999] = 512; // beyond the number of frames supplied by AudioRecord
        assert !clip.hasSignal(0);
        sound[47998] = 39;
        assert clip.hasSignal(0);
        assert !clip.hasSignal(0.003f);
        Arrays.fill(sound, (short)5000);
        sound[47998] = 5098;
        assert !clip.hasSignal(0.003f);
        sound[47998] = 5099;
        assert clip.hasSignal(0.003f);
        for (int i = 0; i < sound.length; ++i) sound[i] = (short)(i % 2 == 0 ? 1 : -1);
        assert !clip.hasSignal(0.003f);
        sound[0] = Short.MIN_VALUE;
        sound[1] = Short.MAX_VALUE;
        assert clip.hasSignal(1);
        assert clip.hasSignal(0);
    }

    private static void coldStartIsNotARecording() {
        assert AudioQuick.Reply.captureState(null, true) == AudioQuick.RESTORING;
        assert AudioQuick.Reply.captureState(null, false) == AudioQuick.IDLE;
        AudioQuick.Session user = new AudioQuick.Session(17);
        assert AudioQuick.Reply.captureState(user, true) == AudioQuick.WAITING;
        user.recording = true;
        assert AudioQuick.Reply.captureState(user, true) == AudioQuick.RECORDING;
        assert AudioQuick.Reply.captureState(user, false) == AudioQuick.RECORDING;
        user.signal(AudioQuick.SAVE, 500);
        assert AudioQuick.Reply.captureState(user, false) == AudioQuick.FINISHING;
        user.recording = false;
        assert AudioQuick.Reply.captureState(user, false) == AudioQuick.FINISHING;
        user.signal(AudioQuick.ABORT, 520);
        assert AudioQuick.Reply.captureState(user, false) == AudioQuick.FINISHING;
    }

    private static void timeWithoutFrames() {
        AudioQuick.Session wait = new AudioQuick.Session(1);
        assert wait.elapsed(5000) == 0;
        assert wait.clock(5000).equals("0:00 / 0:30");
        assert !wait.timedOut(300000);
        wait.started = 1000;
        assert !wait.timedOut(1000 + AudioQuick.LIMIT_MS - 1);
        assert wait.timedOut(1000 + AudioQuick.LIMIT_MS);
        assert wait.elapsed(1000000) == AudioQuick.LIMIT_MS;
        assert wait.clock(10999).equals("0:09 / 0:30");
        assert wait.clock(11000).equals("0:10 / 0:30");
        assert wait.clock(30999).equals("0:29 / 0:30");
        assert wait.clock(37000).equals("0:30 / 0:30");
        wait.signal(AudioQuick.SAVE, 1250);
        assert wait.elapsed(5000) == 250;
        wait.signal(AudioQuick.ABORT, 2000);
        assert wait.elapsed(6000) == 250;
        assert wait.command == AudioQuick.ABORT;
        assert wait.clock(37000).equals("0:00 / 0:30");
        AudioQuick.Session shortTake = new AudioQuick.Session(2);
        shortTake.started = 9000;
        shortTake.signal(AudioQuick.SAVE, 26385);
        assert shortTake.clock(55555).equals("0:17 / 0:30");
    }

    private static void cancelOverridesFinish() throws InterruptedException {
        for (int i = 0; i < 32; ++i) {
            AudioQuick.Session session = new AudioQuick.Session(i + 1);
            Thread save = new Thread(() -> session.signal(AudioQuick.SAVE, 1000));
            Thread abort = new Thread(() -> session.signal(AudioQuick.ABORT, 1001));
            save.start();
            abort.start();
            save.join();
            abort.join();
            assert session.command == AudioQuick.ABORT;
        }
    }

    private static void cacheIsAtomicAndChecksOwnership() throws Exception {
        File directory = Files.createTempDirectory("kontur-quickcapture-test-").toFile();
        long now = System.currentTimeMillis();
        short[] values = {Short.MIN_VALUE, -100, 0, Short.MAX_VALUE};
        AudioQuick.Clip clip = new AudioQuick.Clip(8, now, 33, 48000, values.length, values);
        AudioQuick.Clip newer = new AudioQuick.Clip(9, now + 1, 55, 44100, 2, values);
        File abandoned = null;
        try {
            File stage = AudioQuick.Cache.prepare(directory, clip);
            assert AudioQuick.Cache.read(directory, now) == null;
            AudioQuick.Cache.commit(directory, stage);
            AudioQuick.Clip restored = AudioQuick.Cache.read(directory, now);
            assert restored != null && restored.token == clip.token && restored.elapsed == clip.elapsed;
            assert restored.count == values.length && Arrays.equals(restored.samples, values);
            assert !AudioQuick.Cache.deleteFinished(directory, 10, now, false);
            assert !AudioQuick.Cache.deleteFinished(directory, clip.token, now, true);

            abandoned = AudioQuick.Cache.prepare(directory, newer);
            assert AudioQuick.Cache.read(directory, now).token == clip.token;
            assert AudioQuick.Cache.deleteFinished(directory, clip.token, now, false);
            assert AudioQuick.Cache.read(directory, now) == null;
            assert abandoned.delete();
            abandoned = null;

            stage = AudioQuick.Cache.prepare(directory, newer);
            AudioQuick.Cache.commit(directory, stage);
            assert !AudioQuick.Cache.deleteFinished(directory, clip.token, now, false);
            assert AudioQuick.Cache.read(directory, now + 1800002L) == null;
            assert !AudioQuick.Cache.result(directory).exists();

            stage = AudioQuick.Cache.prepare(directory, newer);
            AudioQuick.Cache.commit(directory, stage);
            try (RandomAccessFile truncate = new RandomAccessFile(AudioQuick.Cache.result(directory), "rw")) {
                truncate.setLength(37);
            }
            assert AudioQuick.Cache.read(directory, now) == null;
            assert !AudioQuick.Cache.result(directory).exists();
        } finally {
            if (abandoned != null) abandoned.delete();
            AudioQuick.Cache.delete(directory);
            directory.delete();
        }
    }
}
