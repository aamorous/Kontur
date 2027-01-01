package musicfile

import "std:crypto"
import "std:math"
import "std:os"

@test fun invalid_ranges_and_sources_are_rejected() -> void or string {
    source := Source{locator: "https://example.invalid/recording.mp3"}
    assert((clip(&source, -1, 1) or Clip{}).rate == 0)
    assert((clip(&source, 0, 0) or Clip{}).rate == 0)
    assert((clip(&source, 0, 30.001) or Clip{}).rate == 0)
    when build.os == "linux" {
        assert((info(&source) or Info{}).title == "")
        assert((clip(Source{locator: "/dev/zero"}, 0, 1) or Clip{}).rate == 0)
        assert((clip(Source{locator: "/tmp"}, 0, 1) or Clip{}).rate == 0)
    }
    return ok
}

when build.os == "linux" {
    fun fixture() -> string or string {
        root := "/tmp/kengine-musicfile-{crypto.hex(crypto.random(12))}"
        os.make_dir(&root)?
        return ok root
    }

    fun clean(root: &string) {
        for name in &os.list_dir(root) or list[string] {} {
            _ = os.remove(os.path_join(root, name))
        }
        _ = os.remove(root)
    }

    fun little(data: *string, value, bytes: int) {
        for i in 0..bytes {
            data.push(u8((value >> (8 * i)) & 255))
        }
    }

    fun wave(path: &string) -> void or string {
        rate := 8000
        frames := rate * 4
        length := frames * 4
        data := "RIFF".clone()
        little(*data, 36 + length, 4)
        data.push("WAVEfmt ")
        little(*data, 16, 4)
        little(*data, 1, 2)
        little(*data, 2, 2)
        little(*data, rate, 4)
        little(*data, rate * 4, 4)
        little(*data, 4, 2)
        little(*data, 16, 2)
        data.push("data")
        little(*data, length, 4)
        data.reserve(44 + length)
        for frame in 0..frames {
            value := frame < rate * 2 ? 8192 : -8192
            little(*data, value, 2)
            little(*data, 16384, 2)
        }
        os.write_file(path, &data)?
        return ok
    }

    @test fun wav_uses_a_bounded_window_and_mixes_stereo() -> void or string {
        root := fixture()?
        defer clean(&root)
        path := os.path_join(&root, "🎵 Демо [wav].wav")
        wave(&path)?
        source := Source{locator: path.clone(), display_name: "Мелодия"}
        metadata := info(&source)?
        assert(metadata.title == "Мелодия" && metadata.duration == 4)
        first := clip(&source, 1, 0.125)?
        assert(first.rate == 8000 || first.rate == 48000)
        assert(first.samples.len == first.rate / 8)
        assert(first.samples[0] > 0.3 && first.samples[0] < 0.6)
        late := clip(&source, 3.875, 1)?
        assert(late.samples.len == late.rate / 8)
        assert(late.samples[late.samples.len / 2] > 0.1 && late.samples[late.samples.len / 2] < 0.2)
        assert((clip(&source, 4, 0.1) or Clip{}).rate == 0)
        if value := cover(&source)? {
            return fail "WAV without artwork returned {value.len} bytes"
        }
        return ok
    }

    fun ffmpeg(args: &list[string]) -> void or string {
        all: list[string] = {"ffmpeg", "-nostdin", "-v", "error", "-y"}
        for arg in &args {
            all.push(arg.clone())
        }
        switch result in os.run_list(&all) {
        case ok:
            return ok
        case fail:
            return fail result.output.stderr.clone()
        }
    }

    @test fun optional_system_codecs_decode_and_reject_protected_tracks() -> void or string {
        if (os.env("KENGINE_TEST_MUSIC_CODECS") or "") != "1" {
            return ok
        }
        root := fixture()?
        defer clean(&root)
        input := os.path_join(&root, "sample.wav")
        ffmpeg({"-f", "lavfi", "-i", "sine=frequency=330:sample_rate=44100:duration=4", input.clone()})?
        formats: string[6] = {"mp3", "m4a", "aac", "flac", "ogg", "opus"}
        encoders: string[6] = {"libmp3lame", "aac", "aac", "flac", "libvorbis", "libopus"}
        for i in 0..formats.len {
            path := os.path_join(&root, "аудио.{formats[i]}")
            ffmpeg({"-i", input.clone(), "-c:a", encoders[i].clone(), "-metadata", "title=Проба", path.clone()})?
            item := Source{locator: path.clone()}
            switch metadata in info(&item) {
            case ok:
                if !(metadata.duration > 3.5 && metadata.duration < 4.5) {
                    return fail "{formats[i]}: invalid duration {metadata.duration}"
                }
            case fail:
                return fail "{formats[i]}: {metadata}"
            }
            switch excerpt in clip(&item, 2.5, 0.25) {
            case ok:
                if excerpt.rate <= 0 || math.abs(excerpt.samples.len - excerpt.rate / 4) > 1 {
                    return fail "{formats[i]}: invalid clip length"
                }
                peak: f32
                for sample in &excerpt.samples {
                    peak = math.max(peak, math.abs(sample))
                }
                if peak < 0.06 {
                    return fail "{formats[i]}: clip signal missing"
                }
            case fail:
                return fail "{formats[i]}: {excerpt}"
            }
        }

        png := os.path_join(&root, "cover.png")
        ffmpeg({"-f", "lavfi", "-i", "color=c=blue:s=32x32", "-frames:v", "1", "-threads", "1", png.clone()})?
        tagged := os.path_join(&root, "tagged.mp3")
        ffmpeg({"-i", input.clone(), "-i", png.clone(), "-map", "0:a", "-map", "1:v", "-c:a", "libmp3lame",
            "-c:v", "copy", "-disposition:v", "attached_pic", tagged.clone()})?
        artwork := cover(Source{locator: tagged.clone()})? or ""
        assert(artwork.len > 20 && artwork[0] == 137 && artwork[1] == 80)

        silent_video := os.path_join(&root, "silent.mp4")
        ffmpeg({"-f", "lavfi", "-i", "color=c=blue:s=32x32:d=1", "-c:v", "mpeg4", silent_video.clone()})?
        switch info(Source{locator: silent_video.clone()}) {
        case ok:
            return fail "MP4 without audio was treated as music"
        case fail:
        }

        encrypted := os.path_join(&root, "encrypted.m4a")
        ffmpeg({"-i", input.clone(), "-c:a", "aac", "-encryption_scheme", "cenc-aes-ctr", "-encryption_key",
            "00112233445566778899aabbccddeeff", "-encryption_kid", "01020304050607080910111213141516", encrypted.clone()})?
        switch secret in clip(Source{locator: encrypted.clone()}, 0, 1) {
        case ok:
            return fail "Protected audio decoded without permission"
        case fail:
            assert(secret == "Звуковая дорожка защищена")
        }
        return ok
    }

    @test fun optional_long_recording_seeks_near_eof() -> void or string {
        if (os.env("KENGINE_TEST_MUSIC_CODECS") or "") != "1" {
            return ok
        }
        root := fixture()?
        defer clean(&root)
        path := os.path_join(&root, "long.flac")
        ffmpeg({"-f", "lavfi", "-i", "anullsrc=r=8000:cl=mono", "-t", "1800", "-c:a", "flac", path.clone()})?
        source := Source{locator: path.clone()}
        assert((info(&source)?).duration == 1800)
        excerpt := clip(&source, 1799.75, 30)?
        assert(excerpt.samples.len == excerpt.rate / 4)
        assert(excerpt.samples[0] == 0 && excerpt.samples[excerpt.samples.len - 1] == 0)
        return ok
    }
}
