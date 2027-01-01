package quickcapture

import native "./native.h"

pub enum State i32 {
    Idle
    Waiting
    Recording
    Result
    Error
    Restoring
    Finishing
}

pub enum TileStatus i32 {
    None
    Pending
    Added
    AlreadyAdded
    Declined
    Failed
}

pub struct Capture {
    pub state: State
    pub elapsed: f64
    pub samples: list[f32]
    pub rate: int
    pub error: string
    pub tile: TileStatus
    pub pinned: bool
}

enum Command i32 {
    Available
    CanAdd
    Start
    Finish
    Cancel
    AddTile
    Poll
}

enum Code i32 {
    OK
    Unsupported
    Busy
    OpenSaved
    Locked
    MicPermission
    Notifications
    Foreground
    Mic
    NoAudio
    Storage
    Interrupted
    TileFailed
}

fun description(error: Code) -> string {
    switch error {
    case Code.OK:
        return ""
    case Code.Unsupported:
        return "Фоновая запись недоступна"
    case Code.Busy:
        return "Запись уже начата"
    case Code.OpenSaved:
        return "Сначала откройте готовый фрагмент"
    case Code.Locked:
        return "Разблокируйте устройство, чтобы начать запись"
    case Code.MicPermission:
        return "Разрешите доступ к микрофону"
    case Code.Notifications:
        return "Включите уведомления, чтобы видеть ход записи и остановить её"
    case Code.Foreground:
        return "Откройте приложение и запустите запись снова"
    case Code.Mic:
        return "Микрофон недоступен. Проверьте настройки звука"
    case Code.NoAudio:
        return "Микрофон не передал звук"
    case Code.Storage:
        return "Не удалось подготовить фрагмент"
    case Code.Interrupted:
        return "Запись прервалась"
    case Code.TileFailed:
        return "Не удалось добавить плитку"
    }
    return "Не удалось записать фрагмент"
}

fun reply(command: Command) -> native.KQuickReply {
    result: native.KQuickReply
    unsafe {
        native.kquick_request(i32(command), addr(result))
    }
    return result
}

fun dispose(result: *native.KQuickReply) {
    unsafe {
        native.kquick_release(addr(result))
    }
}

fun perform(command: Command) -> void or string {
    result := reply(command)
    defer dispose(*result)
    error := Code(result.code)
    if error != Code.OK {
        return fail description(error)
    }
    return ok
}

pub fun available() -> bool {
    result := reply(Command.Available)
    defer dispose(*result)
    return result.code == i32(Code.OK)
}

pub fun can_add() -> bool {
    result := reply(Command.CanAdd)
    defer dispose(*result)
    return result.code == i32(Code.OK)
}

pub fun start() -> void or string = perform(Command.Start)

pub fun finish() -> void or string = perform(Command.Finish)

pub fun cancel() -> void or string = perform(Command.Cancel)

pub fun add_tile() -> void or string = perform(Command.AddTile)

fun mono(sample: i16) -> f32 = f32(sample) / 32768

fun snapshot(result: &native.KQuickReply) -> Capture {
    code := Code(result.code)
    if code == Code.Unsupported {
        return Capture{}
    }
    if code != Code.OK {
        return Capture{state: State.Error, error: description(code)}
    }
    out := Capture{state: State(result.state), elapsed: f64(result.elapsed) / 1000,
        error: description(Code(result.error)), tile: TileStatus(result.tile), pinned: result.pinned != 0}
    if out.state != State.Result {
        return out
    }
    count := int(result.count)
    out.rate = int(result.rate)
    unsafe {
        out.samples.reserve(count)
        for i in 0..count {
            out.samples.push(mono(result.samples[i]))
        }
    }
    return out
}

// Call while the app is visible so a finished recording arrives at its UI.
pub fun poll() -> Capture {
    result := reply(Command.Poll)
    defer dispose(*result)
    return snapshot(result)
}
