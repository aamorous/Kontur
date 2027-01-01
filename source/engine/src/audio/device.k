package audio

import "std:build"
import "lifecycle"
import aout "../../platform/audio_out/audio_out.h"

// The host owns one physical device. All producers and lifecycle operations
// run on the application thread. Only the callback consumes the queue.
file device_open: bool
file device_core: ptr[Core]
file device_subscription: lifecycle.Subscription = lifecycle.empty_subscription()

file fun background_changed(background: bool) {
    unsafe {
        if device_core != {} {
            device_core[0].background.store(background)
            if background {
                cut_live(*device_core[0].live)
            }
        }
    }
}

file fun detach_lifecycle() {
    lifecycle.unsubscribe(device_subscription)
    device_subscription = lifecycle.empty_subscription()
    device_core = {}
}

file fun callback(buffer: ptr[f32], frames, channels: i32, user: ptr[void]) {
    unsafe {
        if user == {} || buffer == {} || frames <= 0 || channels <= 0 || channels > 8 {
            return
        }
        core := ptr[Core](user)
        mix_core(*core[0], buffer, int(frames), int(channels))
    }
}

file fun reserve_device(rate, sounds, voices, commands, buffer_frames, max_pcm_bytes, live_frames: int, live_layers: bool) -> Mixer or string {
    if device_open {
        return fail "audio.open: звуковое устройство уже открыто"
    }
    if buffer_frames < 128 || buffer_frames > 8192 || buffer_frames % 128 != 0 {
        return fail "audio.open: буфер от 128 до 8192 кадров, кратный 128"
    }
    when build.os == "web" {
        if buffer_frames < 256 || (buffer_frames & (buffer_frames - 1)) != 0 {
            return fail "audio.open: Web Audio требует степень двух от 256 до 8192"
        }
    }
    m := offline(rate, sounds, voices, commands, max_pcm_bytes, live_frames, live_layers)?
    device_subscription = lifecycle.subscribe(background_changed)?
    // No commands exist yet. Keep the consumer silent until both the actual
    // rate and the latest foreground state are known on the application thread.
    m.core[0].background.store(true)
    device_open = true
    return ok m
}

file fun stop_device() {
    unsafe {
        aout.shutdown()
    }
    device_open = false
    detach_lifecycle()
}

file fun attach_output(m: Mixer) -> Mixer or string {
    unsafe {
        if !aout.isvalid() {
            stop_device()
            return fail "audio.open: звуковое устройство недоступно"
        }
        actual := int(aout.sample_rate())
        if actual < 8000 || actual > 384000 {
            stop_device()
            return fail "audio.open: неверная частота устройства"
        }
        m.core[0].rate = actual
        device_core = addr(m.core[0])
        m.core[0].background.store(lifecycle.background())
        m.online = true
    }
    return ok m
}

pub fun open(rate: int = 48000, sounds: int = 64, voices: int = 16, commands: int = 256, buffer_frames: int = 512, max_pcm_bytes: int = 67108864, live_frames: int = 0, live_layers: bool = false) -> Mixer or string {
    m := reserve_device(rate, sounds, voices, commands, buffer_frames, max_pcm_bytes, live_frames, live_layers)?
    unsafe {
        description: aout.desc = {sample_rate: i32(rate), num_channels: 2, buffer_frames: i32(buffer_frames), stream_userdata_cb: callback, user_data: addr(m.core[0])}
        aout.setup(addr(description))
    }
    return attach_output(m.take())
}

when build.os == "android" || build.os == "linux" {
    // Only native device setup runs elsewhere. The callback target stays in
    // its original allocation, owned by the application for the whole request.
    pub struct Opening {
        mixer: Mixer
        active: bool
    }

    pub fun begin_open(rate: int = 48000, sounds: int = 64, voices: int = 16, commands: int = 256, buffer_frames: int = 512, max_pcm_bytes: int = 67108864, live_frames: int = 0, live_layers: bool = false) -> Opening or string {
        m := reserve_device(rate, sounds, voices, commands, buffer_frames, max_pcm_bytes, live_frames, live_layers)?
        unsafe {
            description: aout.desc = {sample_rate: i32(rate), num_channels: 2, buffer_frames: i32(buffer_frames), stream_userdata_cb: callback, user_data: addr(m.core[0])}
            if !aout.begin_setup(addr(description)) {
                device_open = false
                detach_lifecycle()
                return fail "audio.begin_open: не удалось запустить поток звукового устройства"
            }
        }
        return ok Opening{mixer: m.take(), active: true}
    }

    pub fun open_ready(p: &Opening) -> bool {
        unsafe {
            return p.active && aout.setup_ready()
        }
    }

    pub fun finish_open(p: *Opening) -> Mixer or string {
        if !open_ready(p) {
            return fail "audio.finish_open: устройство ещё не готово"
        }
        unsafe {
            aout.join_setup()
        }
        p.active = false
        return attach_output(p.mixer.take())
    }

    pub fun cancel_open(p: *Opening) {
        if p.active {
            unsafe {
                aout.join_setup()
            }
            stop_device()
            p.active = false
            close(*p.mixer)
        }
    }

    @drop
    file fun release_opening(p: *Opening) {
        cancel_open(*p)
    }
}

pub fun suspended(m: &Mixer) -> bool {
    if !m.online {
        return false
    }
    unsafe {
        return aout.suspended()
    }
}

pub fun close(m: *Mixer) {
    if m.online {
        // shutdown joins the native device thread before any PCM/atomic/userdata
        // is freed. No callback can observe the destroyed owner after this.
        stop_device()
        m.online = false
    }
    m.core = {}
    m.sounds = {}
    m.voices = {}
    m.voice_ids = {}
    m.keys = {}
    m.clip_keys = {}
    m.retiring = {}
    m.started = {}
    m.sequence = 0
    m.loaded = 0
    m.sound_limit = 0
    m.used_samples = 0
    m.limit_samples = 0
    m.master = 0
    m.music_volume = 0
    m.music_sequence = 0
}
