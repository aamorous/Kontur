// Screen log, backed by a bounded native ring. Rendering allocates only when
// opening/resizing the panel; incoming messages reuse preallocated strings.
package console

@c("flag", "-DKONTUR_LOG_CAPTURE=1")
when build.os == "linux" {
    @c("lib", "pthread")
}

import "font"
import "shape"
import "engine:internal/render"
import "viewport"
import "input"
import "std:temp"
import "std:strings"
import "std:math"
import kconsole "./native.h"

pub enum Level {
    Debug
    Info
    Warning
    Error
    Build
}

struct Line {
    text: string
    level: Level
    sequence: u64
}

pub struct Context {
    rows: list[kconsole.line]
    lines: list[Line]
    pub visible: bool
    pub minimum: Level
    pub scroll: int
    enabled, changed, watching, capture: bool
    revision, build_error: u64
    count: int
    content: viewport.Rect
}

pub fun empty_context() -> Context {
    return {}
}

pub fun open(visible: bool = false) -> Context {
    watching := false
    unsafe {
        _ = kconsole.start()
        watching = kconsole.watching() != 0
    }
    return {
        enabled: true, visible: visible, changed: visible, watching: watching
    }
}

@drop
file fun release(c: *Context) {
    close(*c)
}

pub fun close(c: *Context) {
    if c.enabled {
        unsafe {
            kconsole.stop()
        }
    }
    c.enabled = false
    c.visible = false
    c.rows = {}
    c.lines = {}
    c.count = 0
}

pub fun show(c: *Context, visible: bool = true) {
    if !c.enabled {
        c = open(visible)
    }
    c.visible = visible
    c.changed = true
}

pub fun available(c: &Context) -> bool {
    return c.enabled
}

// Hidden consoles need a wakeup only while following the external build log.
pub fun monitoring(c: &Context) -> bool {
    return c.enabled && (c.visible || c.watching)
}

pub fun log(message: &string, level: &Level = Level.Info) {
    unsafe {
        kconsole.write(int(level), temp.cstr(message), message.len)
    }
}

pub fun clear(c: *Context) {
    unsafe {
        kconsole.clear()
    }
    c.scroll = 0
    c.changed = true
}

pub fun refresh(c: *Context, poll: bool = true) -> bool {
    if !c.enabled {
        return false
    }
    if !c.visible && !c.watching && !c.changed {
        return false
    }
    if poll {
        unsafe {
            kconsole.poll()
        }
    }
    version: u64
    unsafe {
        version = kconsole.revision()
    }
    unsafe {
        failure := kconsole.build_error()
        if failure != c.build_error {
            c.build_error = failure
            if !c.visible {
                c.visible = true
                c.changed = true
            }
        }
    }
    changed := c.changed
    c.changed = false
    if !c.visible || c.revision == version {
        return changed
    }
    if c.rows.len == 0 {
        c.rows.reserve(128)
        c.lines.reserve(128)
        for i in 0..128 {
            c.rows.push({})
            c.lines.push({})
            c.lines[i].text.reserve(2048)
        }
    }
    unsafe {
        c.count = int(kconsole.snapshot(ptr[kconsole.line](c.rows), 128))
        for i in 0..c.count {
            c.lines[i].text.clear()
            c.lines[i].text.push(string(c.rows[i].text))
            c.lines[i].level = Level(math.clamp(int(c.rows[i].level), 0, 4))
            c.lines[i].sequence = c.rows[i].sequence
        }
    }
    c.revision = version
    return true
}

file fun area(width, height, scale: f32) -> viewport.Rect {
    return {
        8 * scale, 42 * scale, math.max(1, width - 16 * scale), math.max(1, math.min(height - 50 * scale, 350 * scale))
    }
}

file fun hit(p: &vec2, box: &viewport.Rect) -> bool {
    return p.x >= box.x && p.y >= box.y && p.x < box.x + box.w && p.y < box.y + box.h
}

pub fun content_area(c: *Context, area: &viewport.Rect) {
    c.content = area
}

pub fun button_box(c: &Context, width, height, scale: f32) -> viewport.Rect {
    area := c.content
    if area.w <= 0 || area.h <= 0 {
        area = {0, 0, width, height}
    }
    return {
        math.max(area.x + 8 * scale, area.x + area.w - 94 * scale), math.max(area.y + 8 * scale, math.min(area.y + 48 * scale, area.y + area.h - 36 * scale)), 86 * scale, 28 * scale
    }
}

pub fun interact(c: *Context, controls: &input.State, width, height, scale: f32, profiler: bool) -> bool {
    if !c.enabled {
        return false
    }
    if !controls.focused || controls.suspended || controls.pointer.canceled {
        c.capture = false
        return false
    }
    if input.pressed(controls, input.Key.F8) {
        show(*c, !c.visible)
        return true
    }
    point := controls.pos
    tap := controls.pointer.pressed
    captured := c.capture
    if controls.pointer.released {
        c.capture = false
    }
    if profiler && tap && hit(controls.press_pos, button_box(c, width, height, scale)) {
        c.capture = !controls.pointer.released
        show(*c, !c.visible)
        return true
    }
    if !c.visible {
        return captured
    }
    box := area(width, height, scale)
    if tap && hit(controls.press_pos, box) {
        c.capture = !controls.pointer.released
        captured = true
    }
    if tap && hit(point, {box.x + box.w - 30 * scale, box.y, 30 * scale, 28 * scale}) {
        show(*c, false)
        return true
    }
    if tap && hit(point, {box.x + box.w - 124 * scale, box.y, 90 * scale, 28 * scale}) {
        clear(*c)
    }
    if input.pressed(controls, input.Key.PageUp) {
        c.scroll += 10
        c.changed = true
    }
    if input.pressed(controls, input.Key.PageDown) {
        c.scroll = math.max(0, c.scroll - 10)
        c.changed = true
    }
    if hit(point, box) && controls.wheel.y != 0 {
        c.scroll = math.clamp(c.scroll + int(controls.wheel.y * 3), 0, math.max(0, c.count - 1))
        c.changed = true
    }
    return captured || c.capture || (hit(point, box) && controls.wheel != vec2{})
}

file fun short(text: &string, cells: int) -> &string {
    count := 0
    for at, code in &text {
        if count >= cells {
            return text[0..at]
        }
        count += 1
    }
    return text
}

pub fun draw(c: &Context, canvas: *shape.Canvas, face: &font.Face, atlas: &render.Texture, width, height, scale: f32, profiler: bool) -> void or string {
    if !c.enabled || face.width == 0 || (!c.visible && !profiler) {
        return ok
    }
    shape.save(*canvas)
    defer {
        _ = shape.restore(*canvas)
    }
    shape.screen_space(*canvas)
    if profiler {
        button := button_box(c, width, height, scale)
        shape.rect(*canvas, button, {0.12, 0.22, 0.28, 0.96})
        font.text(*canvas, face, atlas, {button.x + 8 * scale, button.y + 5 * scale}, "Логи F8", 12 * scale, {1, 1, 1, 1})?
    }
    if !c.visible {
        return ok
    }
    box := area(width, height, scale)
    shape.rect(*canvas, box, {0.035, 0.045, 0.055, 0.97})
    shape.clip(*canvas, box)
    font.text(*canvas, face, atlas, {box.x + 8 * scale, box.y + 4 * scale}, "Консоль  ·  PgUp/PgDn / колесо", 13 * scale, {0.7, 0.85, 1, 1})?
    font.text(*canvas, face, atlas, {box.x + box.w - 119 * scale, box.y + 4 * scale}, "Очистить   ×", 13 * scale, {1, 1, 1, 1})?
    visible := math.max(0, int((box.h - 32 * scale) / (16 * scale)))
    index := c.count - 1 - math.clamp(c.scroll, 0, math.max(0, c.count - 1))
    drawn := 0
    for index >= 0 && drawn < visible {
        line := &c.lines[index]
        if int(line.level) >= int(c.minimum) {
            color: vec4 = line.level == Level.Error ? {1, 0.42, 0.38, 1} : line.level == Level.Warning ? {1, 0.8, 0.35, 1} : line.level == Level.Build ? {0.65, 0.8, 1, 1} : {0.87, 0.9, 0.92, 1}
            cells := math.clamp(int((box.w - 20 * scale) / (6 * scale)), 1, 180)
            font.text(*canvas, face, atlas, {box.x + 8 * scale, box.y + box.h - f32(drawn + 1) * 16 * scale}, short(line.text, cells), 12 * scale, color)?
            drawn += 1
        }
        index -= 1
    }
    return ok
}

pub fun text(c: &Context) -> string {
    out: string
    for i in 0..c.count {
        out.push(c.lines[i].text)
        out.push("\n")
    }
    return out
}
