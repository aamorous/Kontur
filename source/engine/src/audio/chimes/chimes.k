package chimes

import "engine:audio"
import "engine:sound"

file mixer: audio.Mixer = audio.closed_mixer()
file clips: audio.Sound[Cue]

fun load_clips(target: *audio.Mixer) -> audio.Sound[Cue] or string {
    bank: audio.Sound[Cue]
    for cue in &Cue {
        samples := synth(cue)
        bank[cue] = audio.load_mono_pcm(*target, "chimes-{int(cue)}", &samples, SAMPLE_RATE)?
    }
    return ok bank
}

file fun prepare() -> void or string {
    target := audio.open(sounds: clips.len, voices: 24)?
    bank := load_clips(*target)?
    clips = bank
    mixer = target
    return ok
}

pub fun open() {
    if audio.sample_rate(mixer) == 0 {
        _ = prepare()
    }
}

// Render the same cues at a fixed time step for recordings, even if
// there is no sound device. A live mixer remains active on failure.
pub fun offline(rate: int) -> void or string {
    target := audio.offline(rate: rate, sounds: clips.len, voices: 24)?
    bank := load_clips(*target)?
    close()
    clips, mixer = bank, target
    return ok
}

pub fun mix_stereo(samples: *list[f32]) -> void or string = audio.mix(*mixer, *samples)

pub fun close() {
    audio.close(*mixer)
    clips = {}
}

pub fun play(cue: Cue, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0) {
    if volume <= 0 || audio.sample_rate(mixer) == 0 || audio.suspended(mixer) {
        return
    }
    _ = sound.play(*mixer, clips[cue], volume: volume, pitch: pitch, pan: pan)
}
