package matchui

import "std:math"
import "std:build"
import "std:binary"
import "system"
import "viewport"
import "input"
import "textinput"
import "arena"
import "matchlink"
import hud "gamehud"
import "chimes"

pub enum Page {
    Lobby
    Details
    Collection
    Gallery
    Guide
    Settings
    Standings
    Queue
    Match
    Pause
    Results
    Party
}

pub struct Settings {
    pub quality, sensitivity: int
    pub mute, lefty, performance, touch_override: bool
    pub hero, map_id, skin: int
    pub reduced_fx: bool
    pub builds: int[3]
    pub silence_chat: bool
}

pub struct Client {
    pub page, previous: Page
    pub link: matchlink.Link
    pub ui: hud.Display
    pub prefs: Settings
    pub layout: TouchLayout
    pub roster: arena.Roster
    pub slot, fps, winner, mode, old_rating, triangle_count, batches: int
    pub local, starting, rejoining: bool
    pub clock, scale, warn_time, queued_time, sim_time: f32
    pub warning: string
    frames: int
    period: f32
    pub budget: f32
    loaded: bool
    entry: Entry
    pub consumed: bool
    pub message: string
}

pub fun empty() -> Client = {link: matchlink.empty()}

pub fun open(c: *Client, name: &string, game, port: int, args: &list[string], font: &string, accent: vec4) -> void or string {
    c.ui = hud.open(font, accent)?
    c.link = matchlink.open(name, game, port, args)
    c.scale, c.budget = 1, 1
    c.prefs = {sensitivity: 2}
    c.entry.keyboard = textinput.open(256)
    chimes.open()
    return ok
}

pub fun close(c: *Client) {
    system.lock_cursor(false)
    dismiss(*c)
    textinput.dispose(*c.entry.keyboard)
    matchlink.close(*c.link)
    chimes.close()
    hud.close(*c.ui)
}

pub fun play(c: &Client, cue: chimes.Cue, volume: f32 = 0.7, pitch: f32 = 1, pan: f32 = 0) {
    if !c.prefs.mute {
        chimes.play(cue, volume, pitch, pan)
    }
}

pub fun save(c: *Client) {
    matchlink.save(*c.link, binary.encode_compact(c.prefs))
}

pub fun warn(c: *Client, msg: &string) {
    c.warning, c.warn_time = msg.clone(), 3.2
}

pub fun touch(c: &Client) -> bool = c.ui.mobile || (c.link.game == 1 && c.prefs.touch_override)

pub fun active(c: &Client) -> bool = c.page == Page.Match || c.page == Page.Pause || c.page == Page.Results || (c.page == Page.Settings && c.previous == Page.Pause)

pub fun move_to(c: *Client, page: Page) {
    discard_layout(*c)
    dismiss(*c)
    c.previous, c.page = c.page, page
    if page != Page.Match {
        system.lock_cursor(false)
    }
    c.ui.clicked = false
    c.ui.back = false
    play(c, chimes.Cue.Tap)
}

pub fun start(c: *Client, mode: int) {
    c.old_rating = c.link.profile.rating
    c.mode, c.warn_time, c.queued_time = mode, 0, 0
    if mode == 2 || (c.link.game == 2 && mode == 3) {
        c.slot, c.local, c.starting, c.rejoining, c.sim_time = 0, true, true, false, 0
        c.roster = arena.training(c.prefs.map_id, c.prefs.hero, c.link.profile.skin)
        if c.link.game == 2 {
            c.roster.players[0].skin = arena.costume(c.link.collection, c.prefs.hero)
            c.roster.players[0].build = c.prefs.builds[c.prefs.hero]
        }
        move_to(*c, Page.Match)
        play(c, chimes.Cue.Ready)
    } else if matchlink.join(*c.link, c.prefs.map_id, c.prefs.hero, mode == 1, c.prefs.builds[c.prefs.hero]) {
        c.local, c.rejoining = false, false
        move_to(*c, Page.Queue)
    } else if c.link.incompatible {
        warn(*c, c.link.problem.clone())
    } else {
        warn(*c, "Сервер недоступен. Выберите тренировку или проверьте адрес в настройках.")
    }
}

pub fun finish(c: *Client, winner: int) {
    discard_layout(*c)
    dismiss(*c)
    c.winner, c.page, c.rejoining = winner, Page.Results, false
    c.ui.clicked = false
    system.lock_cursor(false)
    play(c, winner == c.slot % 2 ? chimes.Cue.Win : winner < 0 ? chimes.Cue.Ready : chimes.Cue.Lose)
}

pub fun home(c: *Client) {
    if !c.local {
        matchlink.leave(*c.link)
    }
    if c.mode == 4 {
        c.mode = 0
    }
    c.local, c.rejoining, c.starting = false, false, false
    move_to(*c, Page.Lobby)
}

pub fun tools(d: &hud.Display, k: int) -> viewport.Rect = {d.right - 44 - f32(k) * 51, d.top, 44, 42}

pub fun stop(d: &hud.Display, mirrored: bool = false) -> viewport.Rect = {mirrored ? d.left : d.right - 43, d.top, 43, 40}

pub fun option(d: &hud.Display, k: int, extra: bool = false) -> viewport.Rect {
    w := math.min(f32(540), d.right - d.left - 10)
    step := extra ? f32(46) : f32(48)
    y := (d.top + d.bottom) * 0.5 - (extra ? 177 : 159)
    return { (d.left + d.right - w) * 0.5, y + f32(k) * step, w, 41}
}

pub fun center_button(d: &hud.Display, i: int) -> viewport.Rect = hud.box({d.w * 0.5, d.h * 0.5 + f32(i) * 61 + 2}, 305, 51)

pub fun result_button(d: &hud.Display, i: int) -> viewport.Rect = hud.box({ (d.left + d.right) * 0.5 + f32(i * 2 - 1) * 104, d.bottom - 33}, 195, 50)

fun controls(c: *Client, state: &input.State, gallery_gesture: bool) {
    back := c.ui.back || hud.tap(c.ui, hud.back_box(c.ui))
    switch c.page {
    case Lobby:
        if hud.tap(c.ui, tools(c.ui, 0)) {
            move_to(*c, Page.Settings)
        } else if hud.tap(c.ui, tools(c.ui, 1)) {
            matchlink.board(*c.link)
            move_to(*c, Page.Standings)
        } else if hud.tap(c.ui, tools(c.ui, 2)) {
            move_to(*c, Page.Guide)
        }
    case Party:
        if back {
            home(*c)
        }
    case Queue:
        if c.ui.back || hud.tap(c.ui, center_button(c.ui, 2)) {
            home(*c)
        }
    case Gallery:
        // The gallery handles events after shared navigation. A pinch
        // release can be a tap to the HUD, even over the back button.
        if c.ui.back || (!gallery_gesture && back) {
            move_to(*c, c.previous)
        }
    case Details, Collection, Guide, Standings:
        if back {
            move_to(*c, Page.Lobby)
        }
    case Settings:
        if c.layout.editing {
            adjust_layout(*c, state, back)
            return
        }
        if c.layout.pattern.count > 0 && hud.tap(c.ui, layout_button(c.ui)) {
            begin_layout(*c)
            return
        }
        if back {
            save(*c)
            move_to(*c, c.previous)
            return
        }
        extra := c.layout.options.len > 1
        for k in 0..(extra ? 8 : 7) {
            if !hud.tap(c.ui, option(c.ui, k, extra)) {
                continue
            }
            switch k {
            case 0:
                c.prefs.quality = (c.prefs.quality + 1) % 3
            case 1:
                c.prefs.sensitivity = (c.prefs.sensitivity + 1) % 5
            case 2:
                if c.link.game == 2 {
                    c.prefs.reduced_fx = !c.prefs.reduced_fx
                } else {
                    c.prefs.lefty = !c.prefs.lefty
                }
            case 3:
                c.prefs.mute = !c.prefs.mute
            case 4:
                c.prefs.performance = !c.prefs.performance
            case 5:
                c.prefs.touch_override = !c.prefs.touch_override
            case 6, 7:
                if extra && k == 6 {
                    c.layout.saved.choice = (c.layout.saved.choice + 1) % c.layout.options.len
                    store_layout(*c)
                    play(c, chimes.Cue.Tap)
                    return
                }
                when build.os != "web" {
                    if c.previous == Page.Lobby || (c.previous == Page.Party && c.link.party.code == 0) {
                        prompt(*c, true)
                    } else {
                        warn(*c, "Сервер можно сменить в главном меню")
                    }
                }
            }
            save(*c)
            play(c, chimes.Cue.Tap)
        }
    case Match:
        if c.ui.back || (hud.tap(c.ui, stop(c.ui)) && !system.cursor_locked()) || input.pressed(state, input.Key.P) {
            move_to(*c, Page.Pause)
        }
    case Pause:
        if c.ui.back || hud.tap(c.ui, center_button(c.ui, 0)) {
            move_to(*c, Page.Match)
        } else if hud.tap(c.ui, center_button(c.ui, 1)) {
            move_to(*c, Page.Settings)
        } else if hud.tap(c.ui, center_button(c.ui, 2)) {
            home(*c)
        }
    case Results:
        if c.ui.back || hud.tap(c.ui, result_button(c.ui, 0)) {
            home(*c)
        } else if hud.tap(c.ui, result_button(c.ui, 1)) {
            if c.mode == 4 {
                c.local = false
                move_to(*c, Page.Party)
            } else {
                start(*c, c.mode)
            }
        }
    }
}

fun performance(c: *Client, dt: f32) {
    c.frames += 1
    c.period += dt
    if c.period > 0.95 {
        c.fps = int(math.round(f32(c.frames) / c.period))
        if c.fps < 30 {
            c.budget = math.max(f32(0.58), c.budget - 0.15)
        } else if c.fps < 44 {
            c.budget = math.max(f32(0.58), c.budget - 0.08)
        } else if c.fps >= 57 {
            c.budget = math.min(f32(1), c.budget + 0.04)
        }
        c.period, c.frames = 0, 0
    }
    s := system.screen()
    height := math.max(f32(1), f32(math.min(s.pixels_w, s.pixels_h)))
    cap := c.prefs.quality == 1 ? f32(540) : c.prefs.quality == 2 ? f32(1350) : f32(930)
    factor := c.prefs.quality == 1 ? f32(0.75) : c.prefs.quality == 2 ? f32(1) : c.budget
    if !active(c) && c.prefs.quality == 0 {
        factor = math.max(factor, f32(0.89))
    }
    if c.link.game == 2 && c.prefs.quality == 0 && active(c) {
        // Preserve enough pixels for a readable hero silhouette on smaller screens.
        factor = math.max(factor, math.min(f32(0.74), 394 / height))
    }
    c.scale = math.clamp(math.min(cap / height, factor), f32(0.25), f32(1))
}

pub fun update(c: *Client, dt: f32, state: &input.State, gallery_gesture: bool = false, modal: bool = false) -> list[arena.Event] {
    c.consumed, c.message = false, ""
    hud.update(*c.ui, state)
    c.clock += math.min(f32(0.12), dt)
    c.warn_time = math.max(f32(0), c.warn_time - dt)
    performance(*c, dt)
    incompatible := c.link.incompatible
    events := matchlink.poll(*c.link)
    if !incompatible && c.link.incompatible && c.page == Page.Lobby {
        warn(*c, c.link.problem.clone())
    }
    if !c.loaded && c.link.ready {
        c.loaded = true
        s: Settings
        switch binary.decode_compact(c.link.settings, *s, max_alloc: 512) {
        case ok:
            if s.quality >= 0 && s.quality < 3 && s.sensitivity >= 0 && s.sensitivity < 5 && s.hero >= 0 && s.hero < 3 && s.map_id >= 0 && s.map_id < (c.link.game == 1 ? 2 : 1) {
                if accepts := c.link.accepts {
                    for code in *s.builds {
                        if !accepts(code) {
                            code = 0
                        }
                    }
                }
                c.prefs = s
                if s.skin >= 0 && s.skin < 3 {
                    c.link.profile.skin = s.skin
                }
            }
        case fail:
        }
    }
    for e in &events {
        if e.kind == arena.Notice.Begin {
            c.roster, c.slot, c.local, c.rejoining, c.starting, c.sim_time = c.link.roster, c.link.slot, false, false, true, 0
            c.old_rating = c.link.starting_rating
            c.mode = c.link.friendly ? 4 : e.ranked ? 1 : 0
            move_to(*c, Page.Match)
            play(c, chimes.Cue.Ready)
        }
    }
    if c.page == Page.Queue {
        c.queued_time += dt
        if !c.link.queued && !c.link.playing {
            move_to(*c, Page.Lobby)
            message := c.link.problem.clone()
            warn(*c, message == "" ? "Поиск остановлен" : message)
        }
    }
    if active(c) && c.page != Page.Results && !c.local {
        if c.link.incompatible {
            home(*c)
            warn(*c, c.link.problem.clone())
        } else if !c.link.connected {
            c.rejoining = true
        } else if c.rejoining && !c.link.playing {
            home(*c)
            warn(*c, "Матч уже завершён")
        }
    }
    if state.suspended && c.local && c.page == Page.Match {
        move_to(*c, Page.Pause)
    }
    sync_layout(*c)
    if writing(c) {
        edit_line(*c, state)
    } else if !modal {
        controls(*c, state, gallery_gesture)
    }
    return events
}
