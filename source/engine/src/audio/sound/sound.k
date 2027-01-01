// Asset names are resolved at load time. Playback looks up prepared handles;
// it never reads a file, starts a job or decodes PCM in the frame.
package sound

import "std:os"
import "audio"

pub fun load(m: *audio.Mixer, name: &string, root: &string = "assets/sounds") -> audio.Sound or string {
    if audio.sample_rate(m) == 0 {
        return fail "sound.load: микшер закрыт"
    }
    if found := audio.find_sound(m, name) {
        return ok found
    }
    path := os.path_join(root, name)
    if os.path_ext(name) == "" {
        ogg := "{path}.ogg"
        path = os.exists(&ogg) ? ogg.clone() : "{path}.wav".clone()
    }
    data := os.read_file(&path)?
    return audio.load_data(*m, name, &data)
}

pub fun load_file(m: *audio.Mixer, path: &string) -> audio.Sound or string {
    return audio.load_sound(*m, path)
}

pub fun load_data(m: *audio.Mixer, key, data: &string) -> audio.Sound or string {
    return audio.load_data(*m, key, data)
}

pub fun play(m: *audio.Mixer, sound: &audio.Sound, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0, loop: bool = false) -> audio.Voice {
    return audio.play_sound(*m, sound, volume, pitch, pan, loop)
}

pub fun play_named(m: *audio.Mixer, name: &string, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0, loop: bool = false) -> audio.Voice {
    sound := audio.find_sound(m, name) or return {}
    return audio.play_sound(*m, sound, volume, pitch, pan, loop)
}

pub fun change(m: *audio.Mixer, voice: &audio.Voice, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0) -> bool {
    return audio.change_sound(*m, voice, volume, pitch, pan)
}

pub fun stop(m: *audio.Mixer, voice: &audio.Voice) {
    audio.stop_sound(*m, voice)
}

pub fun playing(m: &audio.Mixer, voice: &audio.Voice) -> bool {
    return audio.playing(m, voice)
}

pub fun set_volume(m: *audio.Mixer, value: f32) {
    audio.set_volume(*m, value)
}

pub fun volume(m: &audio.Mixer) -> f32 {
    return audio.volume(m)
}
