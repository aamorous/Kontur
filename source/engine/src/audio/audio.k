// DSP and command ownership stay in Kontur. The output device calls a plain C
// callback; no captured procedure, temporary arena or allocation is used to mix.
package audio

import "std:math"
import "std:time"

struct Clip {
    samples: list[f32]
    frames, width: int
    step: f64
}

struct SoundRef {
    slot: int
}

struct VoiceRef {
    slot, sequence, first: int
    rate: int
}

pub distinct Sound: handle[SoundRef]
pub distinct Voice: handle[VoiceRef]

enum Operation {
    Play
    Change
    MusicPlay
    MusicVolume
    Release
    Retire
}

struct Command {
    op: Operation
    slot, sequence, clip: int
    pitch, left, right: f32
    loop: bool
    fade, delay, first, last: int
    duration, tail: int
}

struct MixVoice {
    clip, sequence: int
    cursor: f64
    pitch, left, right: f32
    loop, active: bool
    delay, ramp: int
    target_pitch, target_left, target_right: f32
    releasing: bool
    first, last: int
    remaining, tail: int
}

struct Core {
    live: LiveInput
    clips: list[Clip]
    voices: list[MixVoice]
    status: list[atomic[int]]
    positions: list[atomic[int]]
    position_sequences: list[atomic[int]]
    retired: list[atomic[bool]]
    commands: list[Command]
    head, tail: atomic[int]
    paused, background: atomic[bool]
    rate: int
    tracks: list[Track]
    track_status: list[atomic[int]]
    music_intent, music_stop: atomic[int]
    music_paused: atomic[bool]
    music_stopped: int
    music_gain: f32
}

pub struct Mixer {
    // Exactly one Core is kept in this fixed allocation; moves of Mixer never
    // move the callback's userdata. Only the consumer writes MixVoice fields.
    core: list[Core]
    sounds: pool[SoundRef]
    voices: pool[VoiceRef]
    voice_ids: list[Voice]
    keys: map[string, Sound]
    clip_keys: list[string]
    retiring: list[bool]
    started: list[i64]
    sequence, loaded, sound_limit, used_samples, limit_samples: int
    master, music_volume: f32
    music_sequence: int
    online: bool
}

// Pool handles and native userdata cannot be duplicated by cloning this owner.
@drop
file fun release(m: *Mixer) {
    close(*m)
}

pub fun offline(rate: int = 48000, sounds: int = 64, voices: int = 16, commands: int = 256, max_pcm_bytes: int = 67108864, live_frames: int = 0, live_layers: bool = false) -> Mixer or string {
    if live_frames < 0 || live_frames > 384000 || rate < 8000 || rate > 192000 || sounds < 1 || sounds > 4096 || voices < 1 || voices > 256 || commands < 2 || commands > 65536 || max_pcm_bytes < 8 || max_pcm_bytes > 2147483648 {
        return fail "audio.offline: неверная частота, вместимость или бюджет"
    }
    m: Mixer = {master: 1, music_volume: 1, sound_limit: sounds, limit_samples: max_pcm_bytes / 4}
    m.core.push({rate: rate, live: live_input(live_frames, live_layers), head: atomic[int](0), tail: atomic[int](0), paused: atomic[bool](false), background: atomic[bool](false), music_intent: atomic[int](0), music_stop: atomic[int](0), music_paused: atomic[bool](false), music_gain: 1})
    m.core[0].tracks.reserve(4)
    m.core[0].track_status.reserve(4)
    for i in 0..4 {
        m.core[0].tracks.push({})
        m.core[0].track_status.push(atomic[int](0))
    }
    m.core[0].clips.reserve(sounds)
    m.keys.reserve(sounds)
    m.clip_keys.reserve(sounds)
    m.retiring.reserve(sounds)
    m.core[0].retired.reserve(sounds)
    m.started.reserve(sounds)
    for i in 0..sounds {
        m.core[0].clips.push({})
        m.core[0].retired.push(atomic[bool](false))
        m.clip_keys.push("")
        m.retiring.push(false)
        m.started.push(0)
        m.sounds.add({slot: i})
    }
    m.sounds.clear()
    m.voice_ids.reserve(voices)
    m.core[0].voices.reserve(voices)
    m.core[0].status.reserve(voices)
    m.core[0].positions.reserve(voices)
    m.core[0].position_sequences.reserve(voices)
    for i in 0..voices {
        m.core[0].voices.push({})
        m.core[0].status.push(atomic[int](0))
        m.core[0].positions.push(atomic[int](0))
        m.core[0].position_sequences.push(atomic[int](0))
        m.voice_ids.push(Voice(m.voices.add({slot: i})))
    }
    m.voices.clear()
    for id in *m.voice_ids {
        id = {}
    }
    m.core[0].commands.reserve(commands)
    for i in 0..commands {
        m.core[0].commands.push({})
    }
    return ok m
}

pub fun sample_rate(m: &Mixer) -> int {
    return m.core.len == 0 ? 0 : m.core[0].rate
}

pub fun pcm_bytes(m: &Mixer) -> int {
    return m.used_samples * 4
}

pub fun sound_count(m: &Mixer) -> int {
    return m.loaded
}

pub fun set_volume(m: *Mixer, value: f32) {
    m.master = value >= 0 ? math.min(value, f32(1)) : f32(0)
}

pub fun volume(m: &Mixer) -> f32 {
    return m.master
}

pub fun pause(m: *Mixer, paused: bool) {
    if m.core.len > 0 {
        m.core[0].paused.store(paused)
        if paused {
            clear_live(*m)
        }
    }
}

fun finite(value: f32) -> bool {
    return value >= -1e6 && value <= 1e6
}

// The consumer acknowledges each retirement before this thread frees the PCM.
pub fun collect_sounds(m: *Mixer) {
    if m.core.len == 0 {
        return
    }
    for slot, pending in *m.retiring {
        if pending && m.core[0].retired[slot].load() {
            m.used_samples -= m.core[0].clips[slot].samples.len
            m.core[0].clips[slot] = {}
            m.started[slot] = 0
            m.core[0].retired[slot].store(false)
            pending = false
        }
    }
}

// Stop all voices of a clip and retire it. After the audio consumer catches up,
// collect_sounds (also called by load_pcm) returns its buffer and slot.
pub fun unload_sound(m: *Mixer, sound: &Sound) -> bool {
    ref := m.sounds.get(sound) or return false
    slot := ref.slot
    if !enqueue(*m.core[0], {op: Operation.Retire, clip: slot}) {
        return false
    }
    m.keys.remove(m.clip_keys[slot])
    m.clip_keys[slot] = ""
    m.retiring[slot] = true
    m.sounds.remove(sound)
    m.loaded -= 1
    return true
}

// Mono is duplicated; multichannel assets use the first two channels, matching
// the original mixer. By default, convert at load. For compact low-rate
// clips the existing pitch interpolator can do both jobs in one pass.
pub fun load_pcm(m: *Mixer, key: &string, samples: &list[f32], channels: int, rate: int, native_rate: bool = false) -> Sound or string {
    keep := native_rate && channels <= 2 && rate <= sample_rate(m)
    return store_pcm(*m, key, samples, channels, rate, keep ? channels : 2, keep)
}

// Single-channel instruments can keep just one copy of their waveform.
// As with load_pcm, the cache key identifies one immutable sound.
pub fun load_mono_pcm(m: *Mixer, key: &string, samples: &list[f32], rate: int) -> Sound or string {
    return store_pcm(*m, key, samples, 1, rate, 1)
}

// A worker can prepare a non-looping take without touching the device or
// the mixer's cache. With unity pitch this must visit the same fractional
// positions, including the final partial frame, as native-rate playback.
pub fun prepare_mono(samples: &list[f32], rate, output_rate: int) -> list[f32] or string {
    if samples.len == 0 || samples.len > 16777216 || rate < 1000 || rate > 384000 || output_rate < 8000 || output_rate > 384000 {
        return fail "audio.prepare_mono: неверный формат PCM"
    }
    step := f64(rate) / f64(output_rate)
    count := f64(samples.len) / step
    if count > 16777216 {
        return fail "audio.prepare_mono: слишком длинная запись"
    }
    pcm: list[f32]
    pcm.reserve(math.min(int(count) + 2, 16777216))
    cursor := f64(0)
    for cursor < f64(samples.len) {
        if pcm.len == 16777216 {
            return fail "audio.prepare_mono: слишком длинная запись"
        }
        value := mono_frame(samples, cursor, samples.len)
        if !finite(value) {
            return fail "audio.prepare_mono: неконечный PCM"
        }
        pcm.push(value)
        cursor += step
    }
    return ok pcm.take()
}

file fun mono_frame(samples: &list[f32], cursor: f64, last: int) -> f32 {
    a := int(cursor)
    b := a + 1 < last ? a + 1 : a
    t := f32(cursor - f64(a))
    return samples[a] * (1 - t) + samples[b] * t
}

file fun store_pcm(m: *Mixer, key: &string, samples: &list[f32], channels, rate, width: int, keep: bool = false) -> Sound or string {
    if m.core.len == 0 {
        return fail "audio.load_pcm: микшер закрыт"
    }
    if cached := m.keys.get(key) {
        return ok cached
    }
    if key == "" || key.len > 4096 || channels < 1 || channels > 8 || rate < 1000 || rate > 384000 || samples.len == 0 || samples.len % channels != 0 {
        return fail "audio.load_pcm: неверное имя или формат PCM"
    }
    collect_sounds(*m)
    slot := -1
    for i in 0..m.sound_limit {
        if m.clip_keys[i] == "" && !m.retiring[i] {
            slot = i
            break
        }
    }
    if slot < 0 {
        return fail "audio.load_pcm: заполнен кэш звуков"
    }
    for sample in &samples {
        if !finite(sample) {
            return fail "audio.load_pcm: неконечный PCM"
        }
    }
    frames := samples.len / channels
    step := f64(rate) / f64(m.core[0].rate)
    count := keep ? frames : int(f64(frames) / step)
    if count < 1 || count > 16777216 || count * width > m.limit_samples - m.used_samples {
        return fail "audio.load_pcm: неверный размер PCM"
    }
    converted: list[f32]
    if keep {
        converted = samples.clone()
    } else {
        converted.reserve(count * width)
        right := math.min(channels - 1, 1)
        for i in 0..count {
            position := f64(i) * step
            a := int(position)
            b := math.min(a + 1, frames - 1)
            t := f32(position - f64(a))
            converted.push(samples[a * channels] * (1 - t) + samples[b * channels] * t)
            if width == 2 {
                converted.push(samples[a * channels + right] * (1 - t) + samples[b * channels + right] * t)
            }
        }
    }
    m.core[0].clips[slot] = {samples: converted.take(), frames: count, width: width, step: keep ? step : 1}
    id := Sound(m.sounds.add({slot: slot}))
    m.keys[key] = id
    m.clip_keys[slot] = key.clone()
    m.loaded += 1
    m.used_samples += count * width
    return ok id
}

fun enqueue(core: *Core, command: &Command) -> bool {
    head := core.head.load()
    next := (head + 1) % core.commands.len
    if next == core.tail.load() {
        return false
    }
    core.commands[head] = command
    core.head.store(next)
    return true
}

file fun sides(volume, pan: f32) -> vec2 {
    p := math.clamp(pan, f32(-1), f32(1))
    return {
        volume * math.min(1 - p, f32(1)), volume * math.min(1 + p, f32(1))
    }
}

// first_frame and last_frame index stored PCM. A low-rate clip can
// retain its own clock even while other clips use the device clock.
pub fun sound_rate(m: &Mixer, sound: &Sound) -> int {
    if m.core.len == 0 {
        return 0
    }
    ref := m.sounds.get(sound) or return 0
    return clip_rate(m, ref.slot)
}

file fun clip_rate(m: &Mixer, slot: int) -> int {
    return int(f64(m.core[0].rate) * m.core[0].clips[slot].step + 0.5)
}

pub fun play_sound(m: *Mixer, sound: &Sound, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0, loop: bool = false, first_frame: int = 0, last_frame: int = 0) -> Voice {
    return begin_sound(*m, sound, volume, pitch, pan, loop, false, 0, first_frame, last_frame)
}

// Delay is relative to the first unrendered frame. Timed notes may overlap
// even on the same sample. They neither consult nor move the one-shot gate.
// Optional duration includes the final fade. Both are output seconds,
// independent of the clip's rate, pitch ramps, pause and the UI clock.
pub fun play_scheduled(m: *Mixer, sound: &Sound, delay: f32, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0, first_frame: int = 0, last_frame: int = 0,
    duration: f32 = 0, tail: f32 = 0) -> Voice {
    if !finite(delay) || delay < 0 || delay > 60 || !finite(duration) || !finite(tail) ||
    duration < 0 || duration > 3600 || tail < 0 || tail > duration {
        return {}
    }
    return begin_sound(*m, sound, volume, pitch, pan, false, true, delay, first_frame, last_frame, duration, tail)
}

file fun begin_sound(m: *Mixer, sound: &Sound, volume, pitch, pan: f32, loop, timed: bool, delay: f32, first_frame, last_frame: int,
    duration: f32 = 0, tail: f32 = 0) -> Voice {
    if m.core.len == 0 || (!loop && m.master <= 0) || !finite(volume) || !finite(pitch) || !finite(pan) {
        return {}
    }
    ref := m.sounds.get(sound) or return {}
    limit := m.core[0].clips[ref.slot].frames
    end := last_frame == 0 ? limit : last_frame
    if first_frame < 0 || first_frame >= end || end > limit {
        return {}
    }
    now := timed ? i64(0) : time.now()
    if !timed && !loop && m.started[ref.slot] != 0 && now >= m.started[ref.slot] && now - m.started[ref.slot] < 40000000 {
        return {}
    }
    head := m.core[0].head.load()
    if (head + 1) % m.core[0].commands.len == m.core[0].tail.load() {
        return {}
    }
    for slot in 0..m.voice_ids.len {
        if m.core[0].status[slot].load() != 0 {
            continue
        }
        old := m.voice_ids[slot]
        if m.voices.has(old) {
            m.voices.remove(old)
        }
        if m.sequence == 9223372036854775807 {
            return {}
        }
        m.sequence += 1
        rate := clip_rate(m, ref.slot)
        id := Voice(m.voices.add({slot: slot, sequence: m.sequence, first: first_frame, rate: rate}))
        mix := sides(volume * m.master, pan)
        m.core[0].status[slot].store(m.sequence)
        wait := int(f64(delay) * f64(m.core[0].rate) + 0.5)
        frames := duration > 0 ? math.max(1, int(f64(duration) * f64(m.core[0].rate) + 0.5)) : 0
        fade := int(f64(tail) * f64(m.core[0].rate) + 0.5)
        assert(enqueue(*m.core[0], {op: Operation.Play, slot: slot, sequence: m.sequence, clip: ref.slot,
            pitch: math.clamp(pitch, f32(0.1), f32(4)), left: mix.x, right: mix.y, loop: loop, delay: wait, first: first_frame, last: end,
            duration: frames, tail: fade}))
        m.voice_ids[slot] = id
        if !timed {
            m.started[ref.slot] = now
        }
        return id
    }
    return {}
}

pub fun playing(m: &Mixer, voice: &Voice) -> bool {
    ref := m.voices.get(voice) or return false
    return m.core[0].status[ref.slot].load() == ref.sequence
}

// Use when the owner drops the handle on exit. Releasing may fail
// when the command queue is full, even with a pending start in it.
pub fun fade_or_stop(m: *Mixer, voice: &Voice, seconds: f32) {
    if !release_sound(*m, voice, seconds) {
        stop_sound(*m, voice)
    }
}

// Position of the most recently mixed buffer, in seconds from clip start.
// This clock measures rendered samples, without device playback latency.
pub fun position(m: &Mixer, voice: &Voice) -> f64 {
    ref := m.voices.get(voice) or return -1
    frame := ref.first
    if m.core[0].position_sequences[ref.slot].load() == ref.sequence {
        frame = m.core[0].positions[ref.slot].load()
    }
    return f64(frame) / f64(ref.rate)
}

pub fun stop_sound(m: *Mixer, voice: &Voice) {
    if ref := m.voices.get(voice) {
        m.core[0].status[ref.slot].compare_swap(ref.sequence, 0)
    }
}

// Stop the scene, including scheduled sounds waiting for their first
// sample. Each subsequent play receives a fresh sequence number.
pub fun stop_sounds(m: *Mixer) {
    if m.core.len == 0 {
        return
    }
    for mark in *m.core[0].status {
        mark.store(0)
    }
    for stamp in *m.started {
        stamp = 0
    }
}

pub fun change_sound(m: *Mixer, voice: &Voice, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0) -> bool {
    return ramp_sound(*m, voice, 0, volume, pitch, pan)
}

// Retarget from the current sample, including while a ramp is in flight.
pub fun ramp_sound(m: *Mixer, voice: &Voice, seconds: f32, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0) -> bool {
    if !finite(seconds) || seconds < 0 || seconds > 60 || !finite(volume) || !finite(pitch) || !finite(pan) {
        return false
    }
    ref := m.voices.get(voice) or return false
    if m.core[0].status[ref.slot].load() != ref.sequence {
        return false
    }
    mix := sides(volume * m.master, pan)
    fade := int(f64(seconds) * f64(m.core[0].rate) + 0.5)
    return enqueue(*m.core[0], {op: Operation.Change, slot: ref.slot, sequence: ref.sequence,
        pitch: math.clamp(pitch, f32(0.1), f32(4)), left: mix.x, right: mix.y, fade: fade})
}

// A release frees the voice on its final frame. A pending attack is
// cancelled silently. stop_sound remains available if the queue is full.
pub fun release_sound(m: *Mixer, voice: &Voice, seconds: f32) -> bool {
    if !finite(seconds) || seconds < 0 || seconds > 60 {
        return false
    }
    ref := m.voices.get(voice) or return false
    if m.core[0].status[ref.slot].load() != ref.sequence {
        return false
    }
    frames := int(f64(seconds) * f64(m.core[0].rate) + 0.5)
    if frames == 0 {
        stop_sound(*m, voice)
        return true
    }
    return enqueue(*m.core[0], {op: Operation.Release, slot: ref.slot, sequence: ref.sequence, fade: frames})
}

file fun commands(core: *Core) {
    music_stops(*core)
    tail := core.tail.load()
    head := core.head.load()
    for tail != head {
        command := core.commands[tail]
        if command.op == Operation.MusicPlay {
            music_start(*core, command)
        } else if command.op == Operation.MusicVolume {
            core.music_gain = command.left
        } else if command.op == Operation.Retire {
            for slot, voice in *core.voices {
                if voice.active && voice.clip == command.clip {
                    core.status[slot].compare_swap(voice.sequence, 0)
                    voice.active = false
                }
            }
            core.retired[command.clip].store(true)
        } else if core.status[command.slot].load() == command.sequence {
            if command.op == Operation.Play {
                core.voices[command.slot] = {clip: command.clip, sequence: command.sequence,
                    pitch: command.pitch, left: command.left, right: command.right, loop: command.loop, active: true, delay: command.delay,
                    cursor: f64(command.first), first: command.first, last: command.last, remaining: command.duration, tail: command.tail}
            } else if core.voices[command.slot].sequence == command.sequence {
                v := *core.voices[command.slot]
                v.releasing = command.op == Operation.Release
                if v.releasing && (v.delay > 0 || (!v.loop && v.cursor == f64(v.first))) {
                    v.active = false
                    core.status[command.slot].compare_swap(command.sequence, 0)
                } else {
                    v.ramp = command.fade
                    v.target_pitch = v.releasing ? v.pitch : command.pitch
                    v.target_left = command.left
                    v.target_right = command.right
                    if v.ramp == 0 {
                        v.pitch, v.left, v.right = v.target_pitch, v.target_left, v.target_right
                    }
                }
            }
        }
        tail = (tail + 1) % core.commands.len
        core.tail.store(tail)
    }
}

fun mix_core(core: *Core, output: ptr[f32], frames, channels: int) {
    unsafe {
        for i in 0..frames * channels {
            output[i] = 0
        }
        commands(*core)
        if core.paused.load() || core.background.load() {
            return
        }
        mix_music(*core, output, frames, channels)
        if core.live.frames.len > 0 {
            mix_live(*core.live, output, frames, channels, core.rate)
        }
        for slot, voice in *core.voices {
            if !voice.active || core.status[slot].load() != voice.sequence {
                continue
            }
            clip := &core.clips[voice.clip]
            if voice.delay >= frames {
                voice.delay -= frames
                continue
            }
            first := voice.delay
            voice.delay = 0
            steady := voice.ramp == 0 && channels == 2 && (voice.remaining == 0 || voice.remaining - voice.tail > frames - first)
            // A pitch ramp can end at unity on a fractional frame. Keep
            // interpolating in that case, regardless of device buffer size.
            direct := steady && clip.step == 1 && voice.pitch == 1 && voice.cursor == f64(int(voice.cursor))
            mono := steady && clip.width == 1 && !voice.loop
            if (direct || mono) && voice.remaining > 0 {
                voice.remaining -= frames - first
            }
            if direct {
                // The common path is a vectorizable pair of multiply/adds.
                // No resampling, division or per-sample channel loop.
                done := first
                for done < frames {
                    if voice.cursor >= f64(voice.last) {
                        if !voice.loop {
                            break
                        }
                        voice.cursor = f64(voice.first + (int(voice.cursor) - voice.first) % (voice.last - voice.first))
                    }
                    at := int(voice.cursor)
                    count := math.min(frames - done, voice.last - at)
                    if clip.width == 1 {
                        for i in 0..count {
                            output[(done + i) * 2] += clip.samples[at + i] * voice.left
                            output[(done + i) * 2 + 1] += clip.samples[at + i] * voice.right
                        }
                    } else {
                        for i in 0..count {
                            output[(done + i) * 2] += clip.samples[(at + i) * 2] * voice.left
                            output[(done + i) * 2 + 1] += clip.samples[(at + i) * 2 + 1] * voice.right
                        }
                    }
                    done += count
                    voice.cursor += f64(count)
                }
            } else if mono {
                // A chord often mixes five or six mono recordings at 32 kHz
                // into a 48 kHz stereo stream. Interpolate once per frame.
                // Advance in exactly the same order as the general mixer
                // so entering a fade or a pitch ramp keeps the same phase.
                step := f64(voice.pitch) * clip.step
                cursor := voice.cursor
                last := voice.last
                left, right := voice.left, voice.right
                for i in first..frames {
                    if cursor >= f64(last) {
                        break
                    }
                    sample := mono_frame(clip.samples, cursor, last)
                    output[i * 2] += sample * left
                    output[i * 2 + 1] += sample * right
                    cursor += step
                }
                voice.cursor = cursor
            } else {
                for i in first..frames {
                    if voice.ramp > 0 {
                        inv := 1 / f32(voice.ramp)
                        voice.pitch += (voice.target_pitch - voice.pitch) * inv
                        voice.left += (voice.target_left - voice.left) * inv
                        voice.right += (voice.target_right - voice.right) * inv
                        voice.ramp -= 1
                        if voice.ramp == 0 {
                            voice.pitch, voice.left, voice.right = voice.target_pitch, voice.target_left, voice.target_right
                            if voice.releasing {
                                break
                            }
                        }
                    }
                    if voice.cursor >= f64(voice.last) {
                        if !voice.loop {
                            break
                        }
                        span := f64(voice.last - voice.first)
                        voice.cursor -= math.floor((voice.cursor - f64(voice.first)) / span) * span
                    }
                    a := int(voice.cursor)
                    b := a + 1 < voice.last ? a + 1 : voice.loop ? voice.first : a
                    t := f32(voice.cursor - f64(a))
                    x, y := a * clip.width, b * clip.width
                    sample := clip.samples[x] * (1 - t) + clip.samples[y] * t
                    left := sample * voice.left
                    other := clip.width == 1 ? sample : clip.samples[x + 1] * (1 - t) + clip.samples[y + 1] * t
                    right := other * voice.right
                    // Keep the timed envelope independent of a concurrent
                    // volume/pan ramp. Its first frame is after the delay.
                    if voice.remaining > 0 && voice.remaining <= voice.tail {
                        gain := f32(voice.remaining - 1) / f32(voice.tail)
                        left *= gain
                        right *= gain
                    }
                    for channel in 0..channels {
                        output[i * channels + channel] += channel == 0 ? left : right
                    }
                    voice.cursor += f64(voice.pitch) * clip.step
                    if voice.remaining > 0 {
                        voice.remaining -= 1
                        if voice.remaining == 0 {
                            voice.active = false
                            break
                        }
                    }
                }
            }
            shown := math.min(int(voice.cursor), voice.last)
            if voice.loop && shown == voice.last {
                shown = voice.first + (int(voice.cursor) - voice.first) % (voice.last - voice.first)
            }
            core.positions[slot].store(shown)
            if core.position_sequences[slot].load() != voice.sequence {
                core.position_sequences[slot].store(voice.sequence)
            }
            if !voice.active || (voice.releasing && voice.ramp == 0) || (!voice.loop && voice.cursor >= f64(voice.last)) {
                core.status[slot].compare_swap(voice.sequence, 0)
                voice.active = false
            }
        }
    }
}

// Offline rendering into caller-prepared interleaved PCM. The device callback
// uses the same mixer and supplies its own output storage.
pub fun mix(m: *Mixer, output: *list[f32], channels: int = 2) -> void or string {
    if m.online {
        return fail "audio.mix: ручное смешивание — только для offline"
    }
    if m.core.len != 1 || channels < 1 || channels > 8 || output.len % channels != 0 {
        return fail "audio.mix: неверный микшер или размер буфера"
    }
    if output.len > 0 {
        unsafe {
            mix_core(*m.core[0], addr(output[0]), output.len / channels, channels)
        }
    }
    return ok
}
