package chimes

import "engine:audio"
import "engine:sound"
import "std:math"

@test fun cues_have_silent_edges_and_bounded_pcm() {
    for cue in &Cue {
        samples := synth(cue)
        assert(samples.len >= SAMPLE_RATE / 20 && samples.len <= SAMPLE_RATE)
        assert(samples[0] == 0 && samples[samples.len - 1] == 0)
        peak, energy, sum: f32
        for sample in &samples {
            assert(sample >= -0.601 && sample <= 0.601)
            peak = math.max(peak, math.abs(sample))
            energy += sample * sample
            sum += sample
        }
        assert(peak > 0.12)
        assert(energy / f32(samples.len) > 0.0005)
        assert(math.abs(sum / f32(samples.len)) < 0.025)
    }
}

@test fun cues_are_reproducible_and_have_distinct_attacks() {
    fingerprints: list[list[f32]]
    for cue in &Cue {
        samples := synth(cue)
        repeat := synth(cue)
        assert(samples == repeat)
        attack: list[f32]
        for i in 0..SAMPLE_RATE / 20 {
            attack.push(samples[i])
        }
        for previous in &fingerprints {
            delta: f32
            for i in 0..attack.len {
                delta += math.abs(attack[i] - previous[i])
            }
            assert(delta / f32(attack.len) > 0.025)
        }
        fingerprints.push(attack)
    }
}

@test fun mono_bank_plays_through_offline_mixer_with_pan() -> void or string {
    count := 0
    for _ in &Cue {
        count += 1
    }
    mixer := audio.offline(rate: SAMPLE_RATE, sounds: count)?
    bank := load_clips(*mixer)?
    assert(audio.sound_count(&mixer) == bank.len)
    assert(audio.pcm_bytes(&mixer) < 600000)
    for cue in &Cue {
        voice := sound.play(*mixer, bank[cue], volume: 0.5, pitch: 1.2, pan: 1)
        assert(sound.playing(&mixer, voice))
        output: list[f32]
        for _ in 0..SAMPLE_RATE * 2 {
            output.push(0)
        }
        audio.mix(*mixer, *output)?
        peak: f32
        for i in 0..SAMPLE_RATE {
            assert(output[i * 2] == 0)
            peak = math.max(peak, math.abs(output[i * 2 + 1]))
        }
        assert(peak > 0.05 && peak < 0.31)
        assert(!sound.playing(&mixer, voice))
    }
    return ok
}

@test fun capture_without_a_sound_device() -> void or string {
    offline(48000)?
    defer close()
    samples: list[f32]
    for _ in 0..3200 {
        samples.push(0)
    }
    play(Cue.Charge, pitch: 1.1)
    mix_stereo(*samples)?
    peak: f32
    for i in 0..1600 {
        peak = math.max(peak, math.abs(samples[i * 2]))
        assert(math.abs(samples[i * 2] - samples[i * 2 + 1]) < 0.0001)
    }
    assert(peak > 0.02)
    return ok
}
