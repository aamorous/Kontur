package musicfile

import "std:math"
import "std:os"
import "std:strings"
import native "./native.h"

when build.os == "linux" {
    @c("lib", "dl")
}

pub struct Source {
    pub locator, display_name: string
}

pub struct Selection {
    pub finished: bool
    pub source: Source?
}

pub struct Info {
    pub title: string
    pub duration: f64
}

pub struct Clip {
    pub samples: list[f32]
    pub rate: int
}

enum Operation i32 {
    Pick
    Poll
    Info
    Cover
    Clip
    Release
}

enum Status i32 {
    OK
    Pending
    Cancelled
    Busy
    Unavailable
    Invalid
    Access
    NoAudio
    Protected
    Outside
    Decode
    Limit
}

fun error(status: Status) -> string {
    part switch status {
    case Status.Busy:
        return "Окно выбора уже открыто"
    case Status.Unavailable:
        return "Средства открытия музыки недоступны"
    case Status.Invalid:
        return "Недопустимый источник музыки"
    case Status.Access:
        return "Нет доступа к файлу"
    case Status.NoAudio:
        return "В файле нет поддерживаемой звуковой дорожки"
    case Status.Protected:
        return "Звуковая дорожка защищена"
    case Status.Outside:
        return "Отрывок находится за пределами записи"
    case Status.Decode:
        return "Не удалось прочитать звуковую дорожку"
    case Status.Limit:
        return "Данные превышают допустимый размер"
    }
    return "Не удалось открыть музыку"
}

fun request(operation: Operation, locator: &string = "", start_us, duration_us: i64 = 0) -> ptr[void] {
    unsafe {
        return native.kmf_request(i32(operation), ptr[u8](locator), i32(locator.len), start_us, duration_us)
    }
}

fun status(result: ptr[void]) -> Status {
    unsafe {
        return Status(native.kmf_status(result))
    }
}

fun dispose(result: ptr[void]) {
    unsafe {
        native.kmf_free(result)
    }
}

fun bytes(result: ptr[void], field: i32) -> string {
    unsafe {
        length: i32
        data := native.kmf_bytes(result, field, addr(length))
        value: string
        value.reserve(int(length))
        for i in 0..int(length) {
            value.push(data[i])
        }
        return value
    }
}

pub fun pick() -> void or string {
    result := request(Operation.Pick)
    defer dispose(result)
    state := status(result)
    if state != Status.OK {
        return fail error(state)
    }
    return ok
}

pub fun poll() -> Selection or string {
    result := request(Operation.Poll)
    defer dispose(result)
    state := status(result)
    part switch state {
    case Status.Pending:
        return ok Selection{}
    case Status.Cancelled:
        return ok Selection{finished: true}
    case Status.OK:
        chosen := Source{locator: bytes(result, 1), display_name: bytes(result, 0)}
        return ok Selection{finished: true, source: chosen}
    }
    return fail error(state)
}

pub fun release(source: &Source) -> void or string {
    result := request(Operation.Release, source.locator)
    defer dispose(result)
    state := status(result)
    if state != Status.OK {
        return fail error(state)
    }
    return ok
}

pub fun info(source: &Source) -> Info or string {
    result := request(Operation.Info, source.locator)
    defer dispose(result)
    state := status(result)
    if state != Status.OK {
        return fail error(state)
    }
    title := bytes(result, 0)
    if title == "" || title.contains("\0") || !strings.valid_utf8(&title) {
        title = source.display_name.clone()
    }
    when build.os == "linux" {
        if title == "" {
            title = os.path_base(source.locator).clone()
        }
    }
    duration: f64
    unsafe {
        duration = f64(native.kmf_duration(result)) / 1000000
    }
    return ok Info{title: title, duration: duration}
}

pub fun cover(source: &Source) -> string? or string {
    result := request(Operation.Cover, source.locator)
    defer dispose(result)
    state := status(result)
    if state != Status.OK {
        return fail error(state)
    }
    data := bytes(result, 2)
    if data == "" {
        return ok none
    }
    return ok data
}

pub fun clip(source: &Source, start, duration: f64) -> Clip or string {
    // Also rejects NaN and infinity before converting to integers.
    if !(start >= 0 && start <= 3153600000 && duration >= 0.000001 && duration <= 30) {
        return fail "Укажите начало и длительность отрывка до 30 секунд"
    }
    result := request(Operation.Clip, source.locator, i64(math.round(start * 1000000)),
        i64(math.round(duration * 1000000)))
    defer dispose(result)
    state := status(result)
    if state != Status.OK {
        return fail error(state)
    }
    out: Clip
    unsafe {
        count: i32
        samples := native.kmf_samples(result, addr(count))
        out.rate = int(native.kmf_rate(result))
        out.samples.reserve(int(count))
        for i in 0..int(count) {
            out.samples.push(samples[i])
        }
    }
    return ok out
}
