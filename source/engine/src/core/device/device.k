package device

when build.os == "windows" {
    @c("lib", "advapi32", "user32")
}
when build.os == "macos" {
    @c("flag", "-fblocks", "-framework", "Foundation", "-framework", "AppKit", "-framework", "SystemConfiguration", "-framework", "CoreAudio", "-framework", "IOKit", "-framework", "CoreGraphics")
}
when build.os == "ios" {
    @c("flag", "-fblocks", "-framework", "Foundation", "-framework", "UIKit", "-framework", "SystemConfiguration", "-framework", "CoreMotion", "-framework", "UserNotifications", "-framework", "AVFoundation")
}

import native "./native.h"
when build.os == "android" {
    import android "../../../platform/android/jni.h"
}
import "lifecycle"

pub struct Info {
    pub model: u8[128]
    pub language: u8[32]
    pub model_len, language_len: int
    pub dark, power_save, thermal, low_end, silent: int
    pub memory_mb, display_w, display_h: int
    pub inches, refresh_hz, volume: f32
    pub battery: f32
    pub charging, battery_known, mobile: bool
    pub online: int // -1 unknown, 0 offline, 1 a network is available; no Internet probe
}

pub struct Motion {
    pub accel, gyro: vec3
    pub known: bool
}

file cached: Info
file queried: bool
file wanted: bool
file subscribed: bool
file listener: lifecycle.Subscription = lifecycle.empty_subscription()

// Explicit slow refresh: use on loading/settings/resume, never hidden per-frame I/O.
pub fun refresh() -> Info {
    unsafe {
        raw: native.kd_info
        native.kd_query(addr(raw))
        cached = {model: raw.model, language: raw.language, dark: int(raw.values[0]), inches: raw.values[1], refresh_hz: raw.values[2], power_save: int(raw.values[3]), thermal: int(raw.values[4]), memory_mb: int(raw.values[5]), low_end: int(raw.values[6]), volume: raw.values[7], silent: int(raw.values[8]), display_w: int(raw.values[9]), display_h: int(raw.values[10]), battery: raw.battery, charging: raw.charging != 0, battery_known: raw.battery_known != 0, online: int(raw.online), mobile: raw.mobile != 0}
    }
    for cached.model_len < 127 && cached.model[cached.model_len] != 0 {
        cached.model_len += 1
    }
    for cached.language_len < 31 {
        c := cached.language[cached.language_len]
        if c == 0 || c == 64 || c == 46 || c == 58 {
            break
        }
        if c == 95 {
            cached.language[cached.language_len] = 45
        }
        cached.language_len += 1
    }
    if cached.low_end < 0 && cached.memory_mb > 0 {
        cached.low_end = cached.memory_mb < 3072 ? 1 : 0
    }
    queried = true
    return cached
}

pub fun info() -> Info {
    if !queried {
        return refresh()
    }
    return cached
}

pub fun language(value: &Info) -> string {
    out: string
    out.reserve(value.language_len)
    for c in &value.language[0..value.language_len] {
        out.push(c)
    }
    return out
}

pub fun model(value: &Info) -> string {
    out: string
    out.reserve(value.model_len)
    for c in &value.model[0..value.model_len] {
        out.push(c)
    }
    return out
}

file fun paused(background: bool) {
    unsafe {
        native.kd_motion(wanted && !background ? 1 : 0)
    }
}

pub fun motion(on: bool) -> void or string {
    previous := wanted
    fresh := on && !subscribed
    if fresh {
        listener = lifecycle.subscribe(paused)?
        subscribed = true
    }
    wanted = on
    unsafe {
        if native.kd_motion(wanted && !lifecycle.background() ? 1 : 0) == 0 && on {
            wanted = previous
            native.kd_motion(wanted && !lifecycle.background() ? 1 : 0)
            if fresh {
                lifecycle.unsubscribe(listener)
                subscribed = false
                listener = lifecycle.empty_subscription()
            }
            return fail "device.motion: датчики недоступны"
        }
    }
    return ok
}

// Request a rate for an already active Android gyroscope. The hardware
// may deliver fewer samples. False also covers devices without a gyro.
pub fun gyro_rate(hz: int) -> bool {
    when build.os == "android" {
        if wanted && !lifecycle.background() && hz >= 1 && hz <= 200 {
            unsafe {
                return android.engine_android_gyro_rate(i32(hz)) != 0
            }
        }
    } else {
        _ = hz
    }
    return false
}

// Samples since the last read. XYZ in radians/second and w in seconds
// since the preceding hardware sample, independent of the frame clock.
pub struct GyroBatch {
    pub samples: vec4[32]
    pub count: int
}

pub fun gyro_samples() -> GyroBatch {
    batch: GyroBatch
    when build.os == "android" {
        if wanted && !lifecycle.background() {
            data: f32[128]
            count: int
            unsafe {
                count = int(android.engine_android_gyro_samples(addr(data[0]), 32))
            }
            for i in 0..count {
                j := 4 * i
                s := vec4{data[j], data[j + 1], data[j + 2], data[j + 3]}
                if s.x >= -1e9 && s.x <= 1e9 && s.y >= -1e9 && s.y <= 1e9 && s.z >= -1e9 && s.z <= 1e9 && s.w > 0 {
                    batch.samples[batch.count] = s
                    batch.count += 1
                }
            }
        }
    }
    return batch
}

pub fun motion_read() -> Motion {
    if !wanted || lifecycle.background() {
        return {}
    }
    unsafe {
        data: f32[6]
        if native.kd_motion_read(addr(data[0])) == 0 {
            return {}
        }
        for value in &data {
            if !(value >= -1e9 && value <= 1e9) {
                return {}
            }
        }
        return {accel: {data[0], data[1], data[2]}, gyro: {data[3], data[4], data[5]}, known: true}
    }
}

pub fun close() {
    wanted = false
    unsafe {
        native.kd_motion(0)
    }
    if subscribed {
        lifecycle.unsubscribe(listener)
        subscribed = false
        listener = lifecycle.empty_subscription()
    }
}

pub fun vibrate(milliseconds: int) -> bool {
    if milliseconds < 0 || milliseconds > 60000 {
        return false
    }
    unsafe {
        return native.kd_vibrate(milliseconds) != 0
    }
}

pub fun notify_allowed() -> int {
    unsafe {
        return native.kd_notify_allowed()
    }
}

pub fun notify_ask() {
    unsafe {
        native.kd_notify_ask()
    }
}

pub fun notify(id: int, title, text: &string, seconds: f32 = 0) -> bool {
    if id < 0 || id > 2147483647 || title.len > 16384 || text.len > 16384 || !(seconds >= 0 && seconds <= 31536000) {
        return false
    }
    unsafe {
        return native.kd_notify(id, ptr[u8](title), title.len, ptr[u8](text), text.len, seconds) != 0
    }
}

pub fun notify_cancel(id: int) {
    if id >= 0 && id <= 2147483647 {
        unsafe {
            native.kd_notify_cancel(id)
        }
    }
}
