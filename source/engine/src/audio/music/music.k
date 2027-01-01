// Source bytes and codec work are prepared on the producer thread. The mixer
// decodes bounded windows, resamples and fades without allocating in callback.
package music

import "audio"
import "std:os"

pub fun play(m: *audio.Mixer, name: &string, loop: bool = true, fade: f32 = 0, root: &string = "assets") -> void or string {
    if audio.sample_rate(m) == 0 {
        return fail "music.play: микшер закрыт"
    }
    path := os.path_join(root, name)
    if os.path_ext(name) == "" {
        ogg := "{path}.ogg"
        path = os.exists(&ogg) ? ogg.clone() : "{path}.wav".clone()
    }
    return audio.play_music(*m, &path, loop, fade)
}

pub fun play_file(m: *audio.Mixer, path: &string, loop: bool = true, fade: f32 = 0) -> void or string {
    return audio.play_music(*m, path, loop, fade)
}

pub fun play_data(m: *audio.Mixer, data: &string, loop: bool = true, fade: f32 = 0, work_bytes: int = 4194304) -> void or string {
    return audio.play_music_data(*m, data, loop, fade, work_bytes)
}

pub fun stop(m: *audio.Mixer) {
    audio.stop_music(*m)
}

pub fun pause(m: *audio.Mixer) {
    audio.pause_music(*m, true)
}

pub fun resume(m: *audio.Mixer) {
    audio.pause_music(*m, false)
}

pub fun playing(m: &audio.Mixer) -> bool {
    return audio.music_playing(m)
}

pub fun set_volume(m: *audio.Mixer, value: f32) -> bool {
    return audio.set_music_volume(*m, value)
}

pub fun volume(m: &audio.Mixer) -> f32 {
    return audio.music_volume(m)
}

pub fun collect(m: *audio.Mixer) {
    audio.collect_music(*m)
}
