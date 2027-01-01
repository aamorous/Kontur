package audio

when build.os == "linux" {
    @c("lib", "asound", "pthread")
    @c("flag", "-D_POSIX_C_SOURCE=200809L")
}
when build.os == "windows" {
    @c("lib", "ole32")
}
when build.os == "macos" {
    @c("lib", "pthread")
    @c("flag", "-framework", "AudioToolbox")
}
when build.os == "ios" {
    @c("flag", "-framework", "AudioToolbox", "-framework", "AVFoundation")
}
when build.os == "android" {
    @c("lib", "dl")
}

import "std:os"
import "pcm"

pub struct PCM {
    pub samples: list[f32]
    pub channels, rate: int
}

fun tag(data: &string, at: int, expected: &string) -> bool {
    for i in 0..4 {
        if data[at + i] != expected[i] {
            return false
        }
    }
    return true
}

pub fun decode(data: &string, max_samples: int = 16777216, work_bytes: int = 4194304, prefix_frames: int = 0) -> PCM or string {
    result := pcm.decode(data, max_samples, work_bytes, prefix_frames)?
    return ok {samples: result.samples.take(), channels: result.channels, rate: result.rate}
}

pub fun load_data(m: *Mixer, key, data: &string) -> Sound or string {
    if m.core.len != 1 {
        return fail "audio.load_data: микшер закрыт"
    }
    if cached := m.keys.get(key) {
        return ok cached
    }
    decoded := decode(data)?
    return load_pcm(*m, key, decoded.samples, decoded.channels, decoded.rate)
}

pub fun load_sound(m: *Mixer, path: &string) -> Sound or string {
    if m.core.len != 1 {
        return fail "audio.load_sound: микшер закрыт"
    }
    if cached := m.keys.get(path) {
        return ok cached
    }
    data := os.read_file(path)?
    return load_data(*m, path, &data)
}

pub fun find_sound(m: &Mixer, key: &string) -> Sound? {
    return m.keys.get(key)
}
