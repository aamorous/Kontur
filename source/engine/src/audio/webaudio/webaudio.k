// Browser-owned buffers/voices. Decoding and playback do not run the PCM mixer.
package webaudio

import "std:temp"
import "lifecycle"
import "services"
import native "./native.h"

pub enum State {
    Invalid
    Loading
    Ready
    Failed
}

pub struct Context {
    id: u32
}

pub struct Sound {
    context, id: u32
}

pub struct Voice {
    context, id: u32
}

pub struct Info {
    pub state: State
    pub seconds: f64
    pub channels, rate: int
}

file active: u32
file subscription: lifecycle.Subscription = lifecycle.empty_subscription()
file registration: services.Registration = services.empty_registration()
file revision: u32

file fun background_changed(value: bool) {
    if active != 0 {
        unsafe {
            native.kwa_background(active, value ? 1 : 0)
        }
    }
}

file fun pending_hook(raw: ptr[void]) -> bool {
    unsafe {
        id := u32(int(raw))
        return native.kwa_pending(id) != 0 || u32(native.kwa_revision(id)) != revision
    }
}

file fun pump_hook(raw: ptr[void], budget: *services.Budget) -> bool {
    _ = budget.bytes_left
    unsafe {
        value := u32(native.kwa_revision(u32(int(raw))))
        if value != revision {
            revision = value
            return true
        }
    }
    return false
}

file fun close_id(id: u32) {
    if id == active {
        lifecycle.unsubscribe(subscription)
        services.unregister(registration)
        active = 0
        subscription = lifecycle.empty_subscription()
        registration = services.empty_registration()
        revision = 0
    }
    unsafe {
        native.kwa_close(id)
    }
}

file fun close_hook(raw: ptr[void]) {
    unsafe {
        close_id(u32(int(raw)))
    }
}

file fun message(context: u32 = 0, sound: u32 = 0) -> string {
    buffer: u8[1025]
    unsafe {
        count := int(native.kwa_error(context, sound, addr(buffer[0]), 1025))
        out: string
        out.reserve(count)
        for i in 0..count {
            out.push(buffer[i])
        }
        return out
    }
}

file fun text_valid(text: &string) -> bool {
    if text == "" || text.len > 8192 {
        return false
    }
    for byte in &text {
        if byte == 0 {
            return false
        }
    }
    return true
}

file fun parameters(volume, pitch, pan: f32) -> bool {
    return volume >= 0 && volume <= 4 && pitch >= 0.1 && pitch <= 4 && pan >= -1 && pan <= 1
}

pub fun open(sounds: int = 64, voices: int = 32, max_pcm_bytes: int = 67108864,
    encoded_limit: int = 8388608, sample_rate: int = 0) -> Context or string {
    if sounds < 1 || sounds > 4096 || voices < 1 || voices > 256 || max_pcm_bytes < 4 || max_pcm_bytes > 268435456 ||
    encoded_limit < 1 || encoded_limit > 67108864 || !(sample_rate == 0 || (sample_rate >= 8000 && sample_rate <= 192000)) {
        return fail "webaudio.open: invalid capacity, memory limits or sample rate"
    }
    unsafe {
        id := u32(native.kwa_open(sounds, voices, max_pcm_bytes, encoded_limit, sample_rate))
        if id == 0 {
            return fail "webaudio.open: {message()}"
        }
        switch result_value in lifecycle.subscribe(background_changed) {
        case fail:
            failure := result_value

            native.kwa_close(id)
            return fail failure

        case ok:
            listener := result_value

            switch result_value_1 in services.register(ptr[void](int(id)), {pump: pump_hook, pending: pending_hook, close: close_hook}) {
            case fail:
                service_error := result_value_1

                lifecycle.unsubscribe(listener)
                native.kwa_close(id)
                return fail service_error

            case ok:
                service := result_value_1

                active = id
                subscription = listener
                registration = service
                revision = 0
                native.kwa_background(id, lifecycle.background() ? 1 : 0)
                return ok {id: id}
            }
        }
    }
}

@drop
file fun release_context(c: *Context) {
    close(*c)
}

pub fun close(c: *Context) {
    if c.id == 0 {
        return
    }
    close_id(c.id)
    c.id = 0
}

pub fun valid(c: &Context) -> bool {
    if c.id == 0 {
        return false
    }
    unsafe {
        return native.kwa_valid(c.id) != 0
    }
}

// Load URL/preloaded FS bytes, then decode asynchronously into AudioBuffer.
pub fun load(c: *Context, path: &string, key: &string = "") -> Sound or string {
    if !valid(c) || !text_valid(path) || (key != "" && !text_valid(key)) {
        return fail "webaudio.load: invalid context/path/key"
    }
    unsafe {
        id := u32(native.kwa_load(c.id, temp.cstr(key == "" ? path : key), temp.cstr(path), 0))
        if id == 0 {
            return fail "webaudio.load: {message(c.id)}"
        }
        return ok {context: c.id, id: id}
    }
}

// Long music stays in the browser's streaming MediaElement, outside PCM cache.
pub fun stream(c: *Context, url: &string, key: &string = "") -> Sound or string {
    if !valid(c) || !text_valid(url) || (key != "" && !text_valid(key)) {
        return fail "webaudio.stream: invalid context/url/key"
    }
    unsafe {
        id := u32(native.kwa_load(c.id, temp.cstr(key == "" ? url : key), temp.cstr(url), 1))
        if id == 0 {
            return fail "webaudio.stream: {message(c.id)}"
        }
        return ok {context: c.id, id: id}
    }
}

pub fun load_data(c: *Context, key: &string, data: &string) -> Sound or string {
    if !valid(c) || !text_valid(key) || data.len < 1 || data.len > 67108864 {
        return fail "webaudio.load_data: invalid context/key/data"
    }
    unsafe {
        id := u32(native.kwa_load_data(c.id, temp.cstr(key), ptr[void](data), data.len))
        if id == 0 {
            return fail "webaudio.load_data: {message(c.id)}"
        }
        return ok {context: c.id, id: id}
    }
}

pub fun state(c: &Context, sound: &Sound) -> State {
    if c.id == 0 || sound.context != c.id || sound.id == 0 {
        return State.Invalid
    }
    unsafe {
        return State(int(native.kwa_status(c.id, sound.id)))
    }
}

pub fun info(c: &Context, sound: &Sound) -> Info {
    result: Info = {state: state(c, sound)}
    if result.state == State.Ready {
        unsafe {
            result.seconds = native.kwa_duration(c.id, sound.id)
            result.channels = int(native.kwa_channels(c.id, sound.id))
            result.rate = int(native.kwa_rate(c.id, sound.id))
        }
    }
    return result
}

pub fun error(c: &Context, sound: &Sound = {}) -> string {
    if c.id == 0 {
        return "webaudio: closed context"
    }
    if sound.id != 0 && sound.context != c.id {
        return "webaudio: foreign sound"
    }
    return message(c.id, sound.id)
}

pub fun release(c: *Context, sound: *Sound) {
    if c.id != 0 && sound.context == c.id && sound.id != 0 {
        unsafe {
            native.kwa_release(c.id, sound.id)
        }
    }
    sound = {}
}

pub fun play(c: *Context, sound: &Sound, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0, loop: bool = false) -> Voice {
    if sound.context != c.id || !parameters(volume, pitch, pan) || state(c, sound) != State.Ready {
        return {}
    }
    unsafe {
        return {context: c.id, id: u32(native.kwa_play(c.id, sound.id, volume, pitch, pan, loop ? 1 : 0))}
    }
}

pub fun change(c: *Context, voice: &Voice, volume: f32 = 1, pitch: f32 = 1, pan: f32 = 0) -> bool {
    if c.id == 0 || voice.context != c.id || voice.id == 0 || !parameters(volume, pitch, pan) {
        return false
    }
    unsafe {
        return native.kwa_change(c.id, voice.id, volume, pitch, pan) != 0
    }
}

pub fun stop(c: *Context, voice: &Voice) {
    if c.id != 0 && voice.context == c.id && voice.id != 0 {
        unsafe {
            native.kwa_stop(c.id, voice.id)
        }
    }
}

pub fun playing(c: &Context, voice: &Voice) -> bool {
    if c.id == 0 || voice.context != c.id || voice.id == 0 {
        return false
    }
    unsafe {
        return native.kwa_playing(c.id, voice.id) != 0
    }
}

pub fun position(c: &Context, voice: &Voice) -> f64 {
    if c.id == 0 || voice.context != c.id || voice.id == 0 {
        return 0
    }
    unsafe {
        return native.kwa_position(c.id, voice.id)
    }
}

pub fun set_volume(c: *Context, volume: f32) -> bool {
    if !valid(c) || !(volume >= 0 && volume <= 4) {
        return false
    }
    unsafe {
        native.kwa_volume(c.id, volume)
    }
    return true
}

pub fun volume(c: &Context) -> f32 {
    if c.id == 0 {
        return 0
    }
    unsafe {
        return native.kwa_get_volume(c.id)
    }
}

pub fun pause(c: *Context, value: bool) {
    if c.id != 0 {
        unsafe {
            native.kwa_pause(c.id, value ? 1 : 0)
        }
    }
}

pub fun paused(c: &Context) -> bool {
    if c.id == 0 {
        return true
    }
    unsafe {
        return native.kwa_paused(c.id) != 0
    }
}

pub fun suspended(c: &Context) -> bool {
    if c.id == 0 {
        return true
    }
    unsafe {
        return native.kwa_suspended(c.id) != 0
    }
}

// Call in a trusted click/touch/key callback. Rejection stays observable through
// suspended()/error(); the installed gesture handler retries later.
pub fun resume(c: *Context) -> bool {
    if c.id == 0 {
        return false
    }
    unsafe {
        return native.kwa_resume(c.id) != 0
    }
}

pub fun sample_rate(c: &Context) -> int {
    if c.id == 0 {
        return 0
    }
    unsafe {
        return int(native.kwa_sample_rate(c.id))
    }
}

pub fun pcm_bytes(c: &Context) -> int {
    if c.id == 0 {
        return 0
    }
    unsafe {
        return int(native.kwa_bytes(c.id))
    }
}
