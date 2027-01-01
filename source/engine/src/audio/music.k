package audio

import "std:math"
import "std:os"
import ka "./pcm/decode.h"

// Main owns storage and only reclaims state 3 (retired). The callback alone
// writes playback fields while state is 2. State 1 is published by the queue.
struct Track {
    data: string
    pcm, scratch: list[f32]
    decoder: ptr[void]
    channels, rate, frames, read, chunk_at, chunk_frames, pair: int
    a, b: vec2
    position, step: f64
    gain, gain_step: f32
    sequence, delay, fade_left: int
    loop, fading: bool
}

@drop
file fun release_track(track: *Track) {
    unsafe {
        ka.ogg_close(track.decoder)
    }
    track.decoder = {}
}

file fun next_sample(track: *Track) -> vec2, bool {
    if track.read >= track.frames {
        return {}, false
    }
    if track.decoder == {} {
        at := track.read * track.channels
        track.read += 1
        return {track.pcm[at], track.pcm[at + math.min(track.channels - 1, 1)]}, true
    }
    if track.chunk_at == track.chunk_frames {
        unsafe {
            track.chunk_frames = int(ka.ogg_read(track.decoder, addr(track.scratch[0]), math.min(4096, track.frames - track.read)))
        }
        track.chunk_at = 0
        if track.chunk_frames <= 0 {
            return {}, false
        }
    }
    at := track.chunk_at * track.channels
    track.chunk_at += 1
    track.read += 1
    a := track.scratch[at]
    b := track.scratch[at + math.min(track.channels - 1, 1)]
    if !finite(a) || !finite(b) {
        return {}, false
    }
    return {a, b}, true
}

file fun rewind_track(track: *Track) -> bool {
    if track.decoder != {} {
        unsafe {
            if ka.ogg_rewind(track.decoder) == 0 {
                return false
            }
        }
    }
    track.read = 0
    track.chunk_at = 0
    track.chunk_frames = 0
    track.pair = 0
    a, ok := next_sample(*track)
    if !ok {
        return false
    }
    track.a = a
    track.b = a
    if track.frames > 1 {
        b, valid := next_sample(*track)
        if !valid {
            return false
        }
        track.b = b
    }
    return true
}

file fun prepare_track(data: &string, mix_rate: int, loop: bool, work_bytes: int) -> Track or string {
    if data.len < 4 || data.len > 67108864 || work_bytes < 65536 || work_bytes > 16777216 {
        return fail "audio.play_music_data: неверный размер или бюджет"
    }
    track: Track = {loop: loop}
    if tag(data, 0, "OggS") {
        // The decoder retains pointers into this owned, unmoving byte storage.
        track.data = data.clone()
        unsafe {
            code: i32
            track.decoder = ka.ogg_open(ptr[void](track.data), track.data.len, work_bytes, addr(code))
            if track.decoder == {} {
                return fail "audio.play_music_data: Vorbis {code}"
            }
            track.channels = int(ka.ogg_channels(track.decoder))
            track.rate = int(ka.ogg_rate(track.decoder))
            track.frames = int(ka.ogg_frames(track.decoder))
        }
        if track.frames < 1 {
            return fail "audio.play_music_data: нет длины Vorbis"
        }
        track.scratch.reserve(4096 * track.channels)
        for i in 0..4096 * track.channels {
            track.scratch.push(0)
        }
    } else {
        decoded_audio := decode(data)?
        track.channels = decoded_audio.channels
        track.rate = decoded_audio.rate
        track.frames = decoded_audio.samples.len / decoded_audio.channels
        track.pcm = decoded_audio.samples.take()
    }
    track.step = f64(track.rate) / f64(mix_rate)
    if !rewind_track(*track) {
        return fail "audio.play_music_data: пустой или повреждённый трек"
    }
    return ok track
}

// Call on the producer thread. Destruction/codec close never runs in mix.
pub fun collect_music(m: *Mixer) {
    if m.core.len == 0 {
        return
    }
    for slot in 0..m.core[0].tracks.len {
        if m.core[0].track_status[slot].load() == 3 {
            m.core[0].tracks[slot] = {}
            m.core[0].track_status[slot].store(0)
        }
    }
}

pub fun play_music_data(m: *Mixer, data: &string, loop: bool = true, fade: f32 = 0, work_bytes: int = 4194304) -> void or string {
    if m.core.len == 0 || !finite(fade) || fade < 0 || fade > 60 || m.music_sequence == 9223372036854775807 {
        return fail "audio.play_music_data: закрытый микшер или неверное затухание"
    }
    collect_music(*m)
    slot := -1
    for i in 0..m.core[0].tracks.len {
        if m.core[0].track_status[i].load() == 0 {
            slot = i
            break
        }
    }
    if slot < 0 {
        return fail "audio.play_music_data: все потоки заняты"
    }
    head := m.core[0].head.load()
    if (head + 1) % m.core[0].commands.len == m.core[0].tail.load() {
        return fail "audio.play_music_data: очередь заполнена"
    }
    track := prepare_track(data, m.core[0].rate, loop, work_bytes)?
    m.music_sequence += 1
    track.sequence = m.music_sequence
    m.core[0].tracks[slot] = track
    m.core[0].track_status[slot].store(1)
    m.core[0].music_intent.store(m.music_sequence)
    assert(enqueue(*m.core[0], {op: Operation.MusicPlay, slot: slot, sequence: m.music_sequence, fade: int(f64(fade) * f64(m.core[0].rate))}))
    return ok
}

pub fun play_music(m: *Mixer, path: &string, loop: bool = true, fade: f32 = 0) -> void or string {
    if m.core.len == 0 {
        return fail "audio.play_music: микшер закрыт"
    }
    data := os.read_file(path)?
    return play_music_data(*m, &data, loop, fade)
}

pub fun music_playing(m: &Mixer) -> bool {
    return m.core.len > 0 && m.core[0].music_intent.load() != 0
}

pub fun pause_music(m: *Mixer, paused: bool) {
    if m.core.len > 0 {
        m.core[0].music_paused.store(paused)
    }
}

pub fun stop_music(m: *Mixer) {
    if m.core.len == 0 {
        return
    }
    // Reserve a sequence even if the command queue is full. All older queued
    // starts are cancelled; a later play keeps its place after this stop.
    if m.music_sequence < 9223372036854775807 {
        m.music_sequence += 1
    }
    m.core[0].music_intent.store(0)
    m.core[0].music_stop.store(m.music_sequence)
}

pub fun set_music_volume(m: *Mixer, value: f32) -> bool {
    if m.core.len == 0 || !finite(value) {
        return false
    }
    gain := math.clamp(value, f32(0), f32(1))
    if !enqueue(*m.core[0], {op: Operation.MusicVolume, left: gain}) {
        return false
    }
    m.music_volume = gain
    return true
}

pub fun music_volume(m: &Mixer) -> f32 {
    return m.music_volume
}

fun music_stops(core: *Core) {
    stamp := core.music_stop.load()
    if stamp == core.music_stopped {
        return
    }
    core.music_stopped = stamp
    for slot in 0..core.tracks.len {
        if core.track_status[slot].load() == 2 && core.tracks[slot].sequence <= stamp {
            core.track_status[slot].store(3)
        }
    }
}

fun music_start(core: *Core, command: &Command) {
    slot := command.slot
    if command.sequence <= core.music_stop.load() {
        core.track_status[slot].store(3)
        return
    }
    for i in 0..core.tracks.len {
        if core.track_status[i].load() == 2 {
            if command.fade == 0 {
                core.track_status[i].store(3)
            } else {
                core.tracks[i].fading = true
                core.tracks[i].fade_left = math.max(command.fade / 2, 1)
                core.tracks[i].delay = 0
                core.tracks[i].gain_step = -core.tracks[i].gain / f32(core.tracks[i].fade_left)
            }
        }
    }
    core.tracks[slot].gain = command.fade == 0 ? f32(1) : f32(0)
    half := command.fade == 0 ? 0 : math.max(command.fade / 2, 1)
    core.tracks[slot].delay = half
    core.tracks[slot].fade_left = half
    core.tracks[slot].gain_step = half == 0 ? f32(0) : 1 / f32(half)
    core.track_status[slot].store(2)
}

fun mix_music(core: *Core, output: ptr[f32], frames, channels: int) {
    if core.music_paused.load() {
        return
    }
    for slot in 0..core.tracks.len {
        if core.track_status[slot].load() != 2 {
            continue
        }
        for i in 0..frames {
            if !music_sample(*core.tracks[slot], output, i * channels, channels, core.music_gain) {
                sequence := core.tracks[slot].sequence
                core.track_status[slot].store(3)
                core.music_intent.compare_swap(sequence, 0)
                break
            }
        }
        if core.track_status[slot].load() == 2 && ((!core.tracks[slot].loop && core.tracks[slot].position >= f64(core.tracks[slot].frames)) || (core.tracks[slot].fading && core.tracks[slot].gain <= 0)) {
            sequence := core.tracks[slot].sequence
            core.track_status[slot].store(3)
            core.music_intent.compare_swap(sequence, 0)
        }
    }
}

file fun music_sample(track: *Track, output: ptr[f32], at, channels: int, volume: f32) -> bool {
    if track.fading && track.gain <= 0 {
        return false
    }
    if track.delay > 0 {
        track.delay -= 1
        return true
    }
    if track.position >= f64(track.frames) {
        if !track.loop {
            return false
        }
        track.position -= math.floor(track.position / f64(track.frames)) * f64(track.frames)
        if !rewind_track(*track) {
            return false
        }
    }
    index := int(track.position)
    for track.pair < index {
        track.a = track.b
        track.pair += 1
        if track.pair + 1 < track.frames {
            sample, ok := next_sample(*track)
            if !ok {
                return false
            }
            track.b = sample
        } else {
            track.b = track.a
        }
    }
    t := f32(track.position - f64(index))
    gain := track.gain * volume
    value := (track.a * (1 - t) + track.b * t) * gain
    unsafe {
        for channel in 0..channels {
            output[at + channel] += channel == 0 ? value.x : value.y
        }
    }
    if track.fade_left > 0 {
        track.gain = math.clamp(track.gain + track.gain_step, f32(0), f32(1))
        track.fade_left -= 1
        if track.fade_left == 0 {
            track.gain = track.fading ? f32(0) : f32(1)
        }
    }
    track.position += track.step
    return true
}
