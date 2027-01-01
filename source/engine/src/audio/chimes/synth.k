package chimes

import "std:math"

pub enum Cue {
    Tap
    Ready
    Pulse
    Charge
    Hit
    Step
    Shield
    Slash
    Spark
    Heal
    Fall
    Win
    Lose
    Reward
    Crack
    Clasp
    Honor
}

const SAMPLE_RATE = 24000
file const TAU: f32 = 6.283185307
file const LENGTH_MS: int[Cue] = {64, 320, 246, 390, 180, 118, 340, 196, 148, 520, 410, 940, 790, 710, 360, 279, 222}

file fun frames(milliseconds: int) -> int = milliseconds * SAMPLE_RATE / 1000

// Integrate a linear frequency sweep for continuous phase through the bend.
// The upper partial decays quickly and phase modulation gives energy cues bite.
file fun tone(pcm: *list[f32], length: int, start_hz, end_hz, gain: f32,
    at: int = 0, attack: int = 4, upper: f32 = 0.18, modulation: f32 = 0) {
    first := frames(at)
    count := frames(length)
    for i in 0..count {
        progress := f32(i) / f32(count - 1)
        seconds := f32(i) / f32(SAMPLE_RATE)
        fade_in := math.min(f32(i) / f32(frames(attack)), f32(1))
        fade_out := 1 - progress
        phase := TAU * seconds * (start_hz + 0.5 * (end_hz - start_hz) * progress)
        ring := math.sin(phase * 2.71) * fade_out * upper
        bend := math.sin(phase * 1.47) * modulation * fade_out
        pcm[first + i] += (math.sin(phase + bend) + ring) * gain * fade_in * fade_out * fade_out
    }
}

// Seeded noise gives each cue a reproducible texture. The moving low-pass and
// steady high-pass shape a short band of noise without introducing hard edges.
file fun noise(pcm: *list[f32], length: int, brightness, end_brightness, gain: f32, seed_value: u32,
    at: int = 0, swell: f32 = 0.14) {
    first := frames(at)
    count := frames(length)
    seed := seed_value
    low, baseline: f32
    for i in 0..count {
        progress := f32(i) / f32(count - 1)
        seed = seed * 1664525 + 1013904223
        white := f32(seed >> 8) / 8388608 - 1
        low += (white - low) * (brightness + (end_brightness - brightness) * progress)
        baseline += (low - baseline) * 0.031
        shape := progress < swell ? progress / swell : (1 - progress) / (1 - swell)
        pcm[first + i] += (low - baseline) * shape * shape * gain
    }
}

fun synth(cue: Cue) -> list[f32] {
    pcm: list[f32]
    count := frames(LENGTH_MS[cue])
    pcm.reserve(count)
    for _ in 0..count {
        pcm.push(0)
    }
    switch cue {
    case Tap:
        tone(*pcm, 60, 980, 740, 0.23, attack: 2, upper: 0.24)
        noise(*pcm, 29, 0.66, 0.35, 0.11, 10429)
    case Ready:
        tone(*pcm, 135, 523.25, 523.25, 0.23)
        tone(*pcm, 250, 783.99, 783.99, 0.29, at: 70, upper: 0.30)
        tone(*pcm, 160, 1046.50, 1046.50, 0.08, at: 101)
    case Crack:
        noise(*pcm, 63, 0.94, 0.14, 0.47, 58111, swell: 0.021)
        noise(*pcm, 128, 0.43, 0.07, 0.66, 5483, at: 2, swell: 0.04)
        tone(*pcm, 73, 155, 51, 0.37, attack: 1, upper: 0.23, modulation: 0.91)
        noise(*pcm, 91, 0.62, 0.14, 0.21, 53689, at: 48, swell: 0.04)
        noise(*pcm, 237, 0.24, 0.038, 0.38, 11127, at: 70)
        noise(*pcm, 178, 0.19, 0.04, 0.171, 12331, at: 178)
    case Clasp:
        noise(*pcm, 29, 0.82, 0.56, 0.47, 27717, swell: 0.062)
        tone(*pcm, 36, 436, 291, 0.17, attack: 1, upper: 0.33)
        noise(*pcm, 150, 0.33, 0.52, 0.18, 18463, at: 33, swell: 0.69)
        noise(*pcm, 102, 0.81, 0.129, 0.56, 87209, at: 177, swell: 0.042)
        tone(*pcm, 89, 300, 156, 0.21, at: 182, attack: 1, upper: 0.29)
    case Pulse:
        tone(*pcm, 222, 925, 143, 0.32, attack: 3, upper: 0.14, modulation: 1.38)
        tone(*pcm, 161, 196, 72, 0.25, at: 9, upper: 0.09)
        noise(*pcm, 84, 0.74, 0.24, 0.26, 96031)
        tone(*pcm, 130, 505, 220, 0.09, at: 116, modulation: 0.42)
    case Charge:
        tone(*pcm, 320, 112, 424, 0.29, attack: 148, modulation: 0.82)
        noise(*pcm, 310, 0.18, 0.70, 0.34, 12697, swell: 0.63)
        tone(*pcm, 156, 279, 852, 0.26, at: 201, attack: 27, modulation: 0.57)
        tone(*pcm, 94, 1174.66, 1174.66, 0.10, at: 296)
    case Hit:
        tone(*pcm, 169, 171, 54, 0.42, attack: 3, upper: 0.26)
        noise(*pcm, 109, 0.61, 0.13, 0.38, 34923)
    case Step:
        tone(*pcm, 111, 155, 106, 0.19, attack: 6, upper: 0.05)
        noise(*pcm, 105, 0.29, 0.11, 0.37, 25847, at: 7)
    case Shield:
        tone(*pcm, 330, 449, 503, 0.29, attack: 7, upper: 0.42)
        tone(*pcm, 258, 887, 910, 0.18, at: 24, upper: 0.24)
        tone(*pcm, 220, 1327, 1332, 0.11, at: 63, upper: 0.35)
        noise(*pcm, 66, 0.71, 0.27, 0.23, 39929)
    case Slash:
        noise(*pcm, 184, 0.22, 0.81, 0.53, 44879, swell: 0.49)
        tone(*pcm, 112, 355, 108, 0.19, at: 51, attack: 11, upper: 0.34)
        tone(*pcm, 96, 1388, 544, 0.13, at: 75, attack: 9, upper: 0.35)
    case Spark:
        noise(*pcm, 110, 0.92, 0.42, 0.29, 62929)
        tone(*pcm, 97, 1650, 1028, 0.22, attack: 2, upper: 0.33)
        tone(*pcm, 92, 2200, 1710, 0.12, at: 46, attack: 2)
    case Heal:
        tone(*pcm, 299, 392, 392, 0.22, attack: 22)
        tone(*pcm, 327, 493.88, 493.88, 0.21, at: 87, attack: 19)
        tone(*pcm, 335, 587.33, 587.33, 0.24, at: 185, attack: 17)
        tone(*pcm, 240, 1174.66, 1174.66, 0.085, at: 241, attack: 11)
    case Fall:
        tone(*pcm, 282, 440, 96, 0.27, attack: 17, upper: 0.29, modulation: 0.75)
        noise(*pcm, 255, 0.51, 0.16, 0.30, 70549, at: 34, swell: 0.41)
        tone(*pcm, 177, 82, 48, 0.29, at: 233, attack: 8)
    case Honor:
        // A short open fifth and octave leave room for the next cast.
        noise(*pcm, 96, 0.73, 0.24, 0.16, 8377, swell: 0.09)
        tone(*pcm, 192, 392, 392, 0.29, attack: 2, upper: 0.31)
        tone(*pcm, 182, 587.33, 587.33, 0.26, at: 37, upper: 0.26)
        tone(*pcm, 145, 783.99, 783.99, 0.28, at: 77, upper: 0.21)
        tone(*pcm, 98, 1567.98, 1567.98, 0.086, at: 85, upper: 0.07)
    case Win:
        tone(*pcm, 329, 392, 392, 0.29)
        tone(*pcm, 365, 493.88, 493.88, 0.26, at: 103)
        tone(*pcm, 397, 587.33, 587.33, 0.27, at: 212)
        tone(*pcm, 580, 783.99, 783.99, 0.31, at: 360, upper: 0.28)
        tone(*pcm, 530, 392, 392, 0.15, at: 376, attack: 15)
        tone(*pcm, 420, 987.77, 987.77, 0.12, at: 420, attack: 12)
    case Lose:
        tone(*pcm, 337, 369.99, 366, 0.23, attack: 12)
        tone(*pcm, 382, 293.66, 289, 0.25, at: 128, attack: 14)
        tone(*pcm, 535, 246.94, 243, 0.29, at: 255, attack: 19)
        tone(*pcm, 510, 123.47, 119, 0.18, at: 280, attack: 28, upper: 0.08)
    case Reward:
        tone(*pcm, 270, 659.25, 659.25, 0.26, upper: 0.26)
        tone(*pcm, 317, 987.77, 987.77, 0.27, at: 84, upper: 0.30)
        tone(*pcm, 420, 1318.51, 1318.51, 0.27, at: 175, upper: 0.32)
        tone(*pcm, 436, 1567.98, 1567.98, 0.12, at: 274, upper: 0.22)
        tone(*pcm, 367, 659.25, 659.25, 0.11, at: 302, attack: 18)
    }
    peak: f32
    for sample in &pcm {
        peak = math.max(peak, math.abs(sample))
    }
    if peak > 0.60 {
        scale := f32(0.60) / peak
        for sample in *pcm {
            sample *= scale
        }
    }
    return pcm
}
