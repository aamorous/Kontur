// Local operator commands for a single server loop. One file per instance.
// Never collect addresses, user IDs, credentials or request contents here.
package serverops

import "std:appclient"
import "std:fmt"
import "std:json"
import "std:os"
import "std:time"

pub const Usage = "  status [--json]   состояние и нагрузка\n  watch             сводка в терминале (Ctrl+C для выхода)\n  check             код выхода 0, пока сервер обновляет данные"

pub struct Snapshot {
    pub service: string
    pub running: bool
    pub updated, uptime_seconds, events, active: int
    pub per_second: f64
}

pub struct Monitor {
    path: string
    data: Snapshot
    started, last: i64
    previous: int
    warned: bool
}

fun filename(service, dir: &string) -> string {
    root := os.env("KONTUR_STATUS_DIR") or dir.clone()
    if root == "off" || !appclient.valid_id(service) || service.len > 120 {
        return ""
    }
    return os.path_join(&root, ".kontur-{service}.json")
}

fun publish(m: *Monitor) {
    if m.path == "" {
        return
    }
    elapsed := time.since(m.last)
    if elapsed > 0 {
        m.data.per_second = f64(m.data.events - m.previous) / elapsed
    }
    m.last = time.now()
    m.previous = m.data.events
    m.data.uptime_seconds = int(time.since(m.started))
    m.data.updated = int(time.unix())
    switch os.write_atomic(m.path, json.encode(m.data)) {
    case ok:
        m.warned = false
    case fail:
        if !m.warned {
            fmt.println("Не удалось сохранить состояние сервера. Проверьте KONTUR_STATUS_DIR и права записи.")
            m.warned = true
        }
    }
}

pub fun start(service: &string, dir: &string = ".") -> Monitor {
    now := time.now()
    m := Monitor{path: filename(service, dir), started: now, last: now, data: {service: service.clone(), running: true, active: -1}}
    publish(*m)
    return m
}

// Call once per loop, even when idle. Supply a gauge only when meaningful.
pub fun tick(m: *Monitor, received: int, active: int = -1) {
    if m.path == "" {
        return
    }
    m.data.events += received
    m.data.active = active
    if time.since(m.last) >= 3 {
        publish(*m)
    }
}

@drop
file fun release_monitor(m: *Monitor) {
    if m.data.running {
        stop(*m)
    }
}

pub fun stop(m: *Monitor) {
    m.data.running = false
    m.data.active = 0
    publish(*m)
}

pub fun healthy(s: &Snapshot, now: int) -> bool {
    return s.running && s.updated > 0 && now >= s.updated && now - s.updated <= 12
}

fun read_status(service, path: &string) -> Snapshot or string {
    data := os.read_file(path, 4096) or return fail "Нет сводки для {service}. Проверьте запуск сервера и каталог данных."
    s: Snapshot
    json.decode(data, *s) or return fail "Не удалось прочитать сводку"
    if s.service != service || s.updated <= 0 {
        return fail "Неверный файл состояния"
    }
    return ok s
}

fun display(s: &Snapshot, machine: bool, events, active: &string) {
    now := int(time.unix())
    live := healthy(s, now)
    if machine {
        fmt.println(json.encode(Report{healthy: live, snapshot: s.clone()}))
        return
    }
    state := !s.running ? "остановлен" : live ? "работает" : "нет свежих данных"
    age := now >= s.updated ? "обновлено {now - s.updated} с назад" : "проверьте часы"
    fmt.println("{s.service}   {state}   ·   {age}")
    t := s.uptime_seconds
    fmt.println("В работе     {t / 3600} ч {t / 60 % 60} мин {t % 60} с")
    fmt.println("{events}   {s.events}   ·   {s.per_second:.2} в секунду")
    if s.active >= 0 {
        fmt.println("{active}   {s.active}")
    }
}

struct Report {
    healthy: bool
    snapshot: Snapshot
}

// Return false for project-specific commands and normal startup.
pub fun command(args: &list[string], service: &string, dir: &string = ".", extra: &string = "", events: &string = "Событий", active: &string = "Активно") -> bool or string {
    if args.len < 2 {
        return ok false
    }
    cmd := &args[1]
    if cmd == "--help" || cmd == "-h" || cmd == "help" {
        fmt.println("{service}\n{Usage}")
        if extra != "" {
            fmt.println(extra)
        }
        return ok true
    }
    if cmd != "status" && cmd != "check" && cmd != "watch" {
        return ok false
    }
    machine := cmd == "status" && args.len == 3 && args[2] == "--json"
    if args.len != 2 && !machine {
        return fail Usage.clone()
    }
    path := filename(service, dir)
    if path == "" {
        return fail "Мониторинг выключен или не задано корректное имя сервиса"
    }
    if cmd == "watch" {
        for !os.stopping() {
            fmt.println("\x1b[2J\x1b[H{service}   ·   Ctrl+C для выхода\n")
            switch item in read_status(service, &path) {
            case ok:
                display(&item, false, events, active)
            case fail:
                fmt.println(item)
            }
            time.sleep(1)
        }
        return ok true
    }
    s := read_status(service, &path)?
    if cmd == "check" {
        if !healthy(&s, int(time.unix())) {
            return fail "{service} остановлен или не обновляет данные"
        }
        fmt.println("{service} OK")
    } else {
        display(&s, machine, events, active)
    }
    return ok true
}
