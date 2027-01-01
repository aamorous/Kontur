// One IME session per game. The editor stays above the landscape keyboard,
// and while focused it consumes text and back gestures before the match.
package matchui

import "input"
import "std:math"
import "std:strings"
import "shape"
import "font"
import "textedit"
import "textinput"
import "viewport"
import "matchlink"
import "arena"
import hud "gamehud"

struct Entry {
    keyboard: textinput.Session
    edit: textedit.State
    open, server: bool
    problem: string
}

fun line(d: &hud.Display) -> viewport.Rect {
    w := math.min(f32(584), d.right - d.left - 6)
    return {0.5 * (d.w - w), d.top + 52, w, 46}
}

fun submit_box(d: &hud.Display, accept: bool) -> viewport.Rect {
    r := line(d)
    return {r.x + r.w - (accept ? 146 : 289), r.y + r.h + 10, 136, 44}
}

pub fun writing(c: &Client) -> bool = c.entry.open

fun place_field(c: &Client) {
    e := &c.entry
    area := line(c.ui)
    textinput.begin(e.keyboard)
    if e.open {
        textinput.field(e.keyboard, 0, area, area, c.ui.w, c.ui.h, e.edit.value, textedit.byte_limit(e.edit))
    }
    textinput.end(e.keyboard)
}

fun prompt(c: *Client, server: bool) {
    e := textedit.make(server ? c.link.endpoint : "", server ? 256 : arena.TEXT_BYTES) or textedit.State{}
    c.entry.edit = e
    c.entry.server, c.entry.open, c.entry.problem = server, true, ""
    if server {
        textedit.set_selection(*c.entry.edit, c.entry.edit.value.len, 0)
    }
    place_field(c)
    textinput.focus(*c.entry.keyboard, 0, c.entry.edit)
    c.ui.clicked = false
}

pub fun compose(c: *Client) {
    if c.page == Page.Match {
        prompt(*c, false)
    }
}

pub fun dismiss(c: *Client) {
    if c.entry.open {
        textinput.close(*c.entry.keyboard)
        c.entry.open = false
        place_field(c)
        c.ui.clicked, c.ui.back = false, false
        c.consumed = true
    }
}

fun typing(e: *Entry, state: &input.State) -> bool {
    result := textinput.poll(*e.keyboard)
    if result.active {
        if result.changed {
            switch textinput.apply(e.keyboard, *e.edit) {
            case ok:
                e.problem = ""
            case fail:
                e.problem = "Слишком длинный текст"
            }
        } else {
            textinput.selection(e.keyboard, *e.edit)
        }
        return result.submitted
    }
    keys := textedit.commands(state)
    if keys.copy || keys.cut {
        textinput.copy(textedit.selected(e.edit))
        if keys.cut {
            _ = textedit.replace(*e.edit, "")
        }
    }
    text := keys.paste ? textinput.clipboard() : state.text.clone()
    if text.len <= textedit.byte_limit(e.edit) && !strings.contains(&text, "\n") && !strings.contains(&text, "\r") {
        _ = textedit.apply(*e.edit, keys, &text)
    }
    return keys.enter
}

fun edit_line(c: *Client, state: &input.State) {
    c.consumed = true
    place_field(c)
    done := typing(*c.entry, state)
    if c.ui.back || hud.tap(c.ui, submit_box(c.ui, false)) {
        dismiss(*c)
        return
    }
    if done || hud.tap(c.ui, submit_box(c.ui, true)) {
        v := &strings.trim(c.entry.edit.value)
        if c.entry.server {
            if !matchlink.change_server(*c.link, v) {
                c.entry.problem = "Нужен адрес ws:// или wss://"
                return
            }
        } else if arena.chat_text(v) {
            c.message = v.clone()
        } else {
            c.entry.problem = "Введите сообщение до 64 знаков"
            return
        }
        dismiss(*c)
    } else if hud.tap(c.ui, line(c.ui)) {
        textinput.focus(*c.entry.keyboard, 0, c.entry.edit)
    }
}

fun editor(canvas: *shape.Canvas, c: &Client) -> void or string {
    d := &c.ui
    e := &c.entry
    s := &e.edit
    backdrop(*canvas, d, 0.79)
    r := line(d)
    hud.plate(*canvas, {r.x - 13, r.y - 52, r.w + 26, 171}, hud.alpha(hud.INK, 0.971))
    label := e.server ? "Адрес сервера" : c.local ? "Чат тренировки" : "Сообщение команде"
    hud.text(*canvas, d, {r.x + 2, r.y - 26}, e.problem == "" ? label : e.problem, 21, e.problem == "" ? d.accent : hud.RED, limit: r.w - 8)?
    hud.plate(*canvas, r, hud.alpha(hud.WHITE, 0.11), 4)
    w := math.max(f32(1), r.w - 30)
    start := s.caret
    for start > 0 {
        prev := textedit.previous(s.value, start)
        if font.measure(d.normal.font, s.value[prev..s.caret], 18).x > w {
            break
        }
        start = prev
    }
    finish := s.caret
    for finish < s.value.len {
        next := textedit.next(s.value, finish)
        if font.measure(d.normal.font, s.value[start..next], 18).x > w {
            break
        }
        finish = next
    }
    x := r.x + 13
    cursor := x + font.measure(d.normal.font, s.value[start..s.caret], 18).x
    if s.anchor != s.caret {
        other := x + font.measure(d.normal.font, s.value[start..math.clamp(s.anchor, start, finish)], 18).x
        shape.rect(*canvas, {math.min(cursor, other), r.y + 8, math.abs(cursor - other), r.h - 16}, hud.alpha(hud.BLUE, 0.39))
    }
    if s.value == "" {
        hud.text(*canvas, d, {x + 4, r.y + 23}, e.server ? "ws://192.168.1.10:7212/" : "Напишите сообщение…", 17, hud.MUTED, limit: w)?
    } else {
        hud.text(*canvas, d, {x, r.y + 23}, s.value[start..finish], 18)?
    }
    if math.sin(c.clock * 6.28) > -0.21 {
        shape.rect(*canvas, {cursor, r.y + 10, 1.57, r.h - 20}, d.accent)
    }
    hud.button(*canvas, d, submit_box(d, false), "Отмена", size: 16)?
    return hud.button(*canvas, d, submit_box(d, true), e.server ? "Сохранить" : "Отправить", true, size: 16)
}
