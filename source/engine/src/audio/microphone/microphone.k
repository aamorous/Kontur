package microphone

import "lifecycle"
import native "./native.h"

when build.os == "linux" {
    @c("lib", "asound")
    @c("flag", "-D_POSIX_C_SOURCE=200809L")
}
when build.os == "android" {
    @c("lib", "aaudio")
    import android "../../../platform/android/jni.h"
    import wnd "../../../platform/window/window.h"
}

pub struct Capture {
    pub rate: int
    token: int
}

file stream: ptr[void]
file serial: int
file subscription: lifecycle.Subscription = lifecycle.empty_subscription()

// Only pass ask=true in response to the user starting a recording.
pub fun permission(ask: bool = false) -> int {
    when build.os == "android" {
        unsafe {
            return int(android.engine_android_mic_permission(wnd.android_get_native_activity(), ask ? 1 : 0))
        }
    } else when build.os == "linux" {
        return 1
    } else {
        return -1
    }
}

fun shutdown() {
    if stream != {} {
        unsafe {
            native.kmic_close(stream)
        }
        stream = {}
        lifecycle.unsubscribe(subscription)
        subscription = lifecycle.empty_subscription()
    }
}

fun background_changed(background: bool) {
    if background {
        shutdown()
    }
}

pub fun open(communication: bool = false) -> Capture or string {
    if stream != {} || lifecycle.background() {
        return fail "Микрофон занят или приложение свёрнуто"
    }
    if permission() != 1 {
        return fail "Для записи нужен доступ к микрофону"
    }
    observer := lifecycle.subscribe(background_changed)?
    rate: i32
    unsafe {
        stream = native.kmic_open(addr(rate), communication ? 1 : 0)
    }
    if stream == {} {
        lifecycle.unsubscribe(observer)
        return fail "Не удалось включить микрофон. Проверьте устройство и разрешение"
    }
    serial += 1
    subscription = observer
    return ok {token: serial, rate: int(rate)}
}

pub fun valid(capture: &Capture) -> bool = stream != {} && capture.token == serial

pub fun close(capture: *Capture) {
    if valid(capture) {
        shutdown()
    }
    capture = {}
}

// Nonblocking. The destination is caller-owned, mono signed 16-bit samples.
pub fun read(capture: &Capture, buffer: *i16[8192]) -> int or string {
    if !valid(capture) {
        return fail "Запись остановлена"
    }
    count: int
    unsafe {
        count = int(native.kmic_read(stream, addr(buffer[0]), i32(buffer.len)))
    }
    if count < 0 || count > buffer.len {
        shutdown()
        return fail "Нет сигнала от устройства записи"
    }
    return ok count
}
