package level

import "std:math"
import "input"
import "camera"
import "model"
import "sprite"

pub struct Editor {
    pub on, three, snap, colors: bool
    pub palette: list[string]
    pub page, pick: int
    pub target: vec3
    pub size, yaw: f32
    pub status: string
    pub status_time: f32
    grab: vec3
    moving, has_undo, dragged: bool
    undo: list[Object]
}

pub fun editor(three: bool = false) -> Editor {
    ed: Editor = {three: three, pick: -1, size: three ? f32(20) : f32(1), yaw: 45}
    ed.palette.reserve(48)
    ed.undo.reserve(Max)
    ed.status.reserve(512)
    return ed
}

pub fun palette(ed: *Editor, paths: &list[string]) -> void or string {
    if paths.len > 48 {
        return fail "level.palette: не больше 48 ресурсов"
    }
    ed.palette.clear()
    for path in &paths {
        ed.palette.push(path.clone())
    }
    ed.pick = -1
    ed.page = 0
    return ok
}

pub fun camera_2d(ed: &Editor, width, height: f32) -> camera.Camera {
    c := camera.make(width, height)
    camera.set(*c, ed.target.x, ed.target.y)
    camera.set_zoom(*c, ed.size > 0 ? ed.size : f32(1))
    return c
}

pub fun camera_3d(ed: &Editor) -> model.Camera {
    return model.camera_iso({ed.target.x, 0, ed.target.z}, ed.size > 0 ? ed.size : f32(20), ed.yaw == 0 ? f32(45) : ed.yaw)
}

pub fun point(ed: &Editor, screen: &vec2, width, height: f32) -> vec3? {
    if width <= 0 || height <= 0 {
        return none
    }
    if ed.three {
        return model.ground(camera_3d(ed), screen, width, height)
    }
    p := camera.to_world(camera_2d(ed, width, height), screen)
    return {
        p.x, p.y, 0
    }
}

pub fun snapped(ed: &Editor, p: &vec3) -> vec3 {
    if !ed.snap {
        return p
    }
    step := ed.three ? f32(0.5) : f32(8)
    return {
        math.round(p.x / step) * step, ed.three ? p.y : math.round(p.y / step) * step, math.round(p.z / step) * step
    }
}

pub fun hit(lv: &Level, ed: &Editor, store: &sprite.Store, screen: &vec2, width, height: f32) -> int? {
    p := point(ed, screen, width, height) or return none
    best := -1
    distance: f32 = 1e30
    layer: int = -2147483648
    for i, o in &lv.objects {
        if ed.three {
            if o.kind != Kind.Model {
                continue
            }
            reach := math.max(math.max(o.bounds.x, o.bounds.z) * math.abs(o.scale) * 0.5, f32(0.35))
            d := math.length(vec2{o.pos.x - p.x, o.pos.z - p.z})
            if d < reach && d < distance {
                best = i
                distance = d
            }
        } else if o.kind == Kind.Sprite && o.layer >= layer && sprite.contains(store, o.sprite, {p.x, p.y}) {
            best = i
            layer = o.layer
        }
    }
    if best < 0 {
        return none
    }
    return best
}

pub fun keep_undo(lv: &Level, ed: *Editor) {
    ed.undo.clear()
    for o in &lv.objects {
        ed.undo.push(o.clone())
    }
    ed.has_undo = true
}

pub fun say(ed: *Editor, text: &string) {
    ed.status.clear()
    ed.status.push(text)
    ed.status_time = 2.5
}

pub fun undo(lv: *Level, ed: *Editor, store: *sprite.Store) -> void or string {
    if !ed.has_undo {
        return ok
    }
    restore(*lv, *store, ed.undo)?
    ed.has_undo = false
    say(*ed, "undone")
    return ok
}

pub fun duplicate(lv: *Level, ed: *Editor, store: *sprite.Store) -> void or string {
    if lv.selected < 0 || lv.selected >= lv.objects.len {
        return ok
    }
    if lv.objects.len >= Max {
        return fail "level: больше {Max} объектов"
    }
    keep_undo(lv, *ed)
    copy := lv.objects[lv.selected].clone()
    copy.sprite = {}
    step := ed.three ? f32(1) : f32(16)
    copy.pos += vec3{step, ed.three ? f32(0) : step, ed.three ? step : f32(0)}
    lv.objects.push(copy)
    lv.selected = lv.objects.len - 1
    return spawn_object(*lv, (lv.selected).clone(), *store)
}

pub fun erase(lv: *Level, ed: *Editor, store: *sprite.Store) -> bool {
    if lv.selected < 0 || lv.selected >= lv.objects.len {
        return false
    }
    keep_undo(lv, *ed)
    return remove(*lv, (lv.selected).clone(), *store)
}

file fun pressed(s: &input.State, key: &input.Key) -> bool {
    return s.keys[int(key)].pressed
}

pub fun edit(lv: *Level, ed: *Editor, store: *sprite.Store, s: &input.State, width, height, dt: f32, over_gui: bool = false, typing: bool = false, device_dir: &string = "") -> void or string {
    if !ed.on {
        return ok
    }
    if ed.size == 0 {
        ed.size = ed.three ? f32(20) : f32(1)
    }
    if ed.three && ed.yaw == 0 {
        ed.yaw = 45
    }
    ed.status_time = math.max(ed.status_time - math.max(dt, f32(0)), f32(0))
    if lv.selected >= lv.objects.len {
        lv.selected = -1
    }
    if s.pointer.canceled || !s.focused || s.suspended {
        ed.moving = false
        ed.dragged = false
        return ok
    }
    ctrl := s.keys[int(input.Key.LeftCtrl)].down || s.keys[int(input.Key.RightCtrl)].down
    if !typing {
        if ctrl && pressed(s, input.Key.Z) {
            undo(*lv, *ed, *store)?
        }
        if ctrl && pressed(s, input.Key.S) {
            path := save(lv, device_dir)?
            say(*ed, &path)
        }
        if !ctrl && pressed(s, input.Key.G) {
            ed.snap = !ed.snap
        }
        if lv.selected >= 0 {
            if pressed(s, input.Key.Delete) || pressed(s, input.Key.Backspace) {
                _ = erase(*lv, *ed, *store)
            }
            else {
                if !ctrl && pressed(s, input.Key.D) {
                    duplicate(*lv, *ed, *store)?
                }
                turn := (pressed(s, input.Key.E) && !ctrl ? 1 : 0) - (pressed(s, input.Key.Q) ? 1 : 0)
                size := (pressed(s, input.Key.R) ? 1 : 0) - (pressed(s, input.Key.F) ? 1 : 0)
                if turn != 0 || size != 0 {
                    keep_undo(lv, *ed)
                    i := lv.selected
                    lv.objects[i].rotation += f32(turn) * 15
                    lv.objects[i].scale *= size > 0 ? f32(1.1) : size < 0 ? f32(1 / 1.1) : f32(1)
                    apply(*lv, i, *store)?
                }
            }
        }
    }
    if over_gui {
        if !s.pointer.down {
            ed.moving = false
        }
        return ok
    }
    k := input.pinch(s)
    if s.wheel.y != 0 {
        k *= s.wheel.y > 0 ? f32(1.1) : f32(1 / 1.1)
    }
    if k > 0 && k < 100 {
        ed.size *= ed.three ? 1 / k : k
    }
    ed.size = ed.three ? math.clamp(ed.size, f32(3), f32(80)) : math.clamp(ed.size, f32(0.2), f32(5))
    if s.touches.len >= 2 {
        ed.moving = false
        return ok
    }
    p := point(ed, s.pos, width, height) or return ok
    if s.pointer.pressed {
        ed.moving = false
        ed.dragged = false
        if ed.pick < 0 {
            lv.selected = hit(lv, ed, store, s.press_pos, width, height) or -1
            if lv.selected >= 0 {
                keep_undo(lv, *ed)
                ed.moving = true
                ed.grab = lv.objects[lv.selected].pos - p
            }
        }
    }
    if (s.pointer.down || s.pointer.released) && math.length(s.pos - s.press_pos) > 4 {
        ed.dragged = true
    }
    if (s.pointer.down || s.pointer.released) && ed.dragged {
        if ed.moving && lv.selected >= 0 {
            i := lv.selected
            np := snapped(ed, p + ed.grab)
            if ed.three {
                np.y = lv.objects[i].pos.y
            }
            lv.objects[i].pos = np
            apply(*lv, i, *store)?
        }
        else {
            was := point(ed, s.pos - s.delta, width, height) or p
            ed.target -= p - was
        }
    }
    if s.pointer.released {
        if !ed.dragged && ed.pick >= 0 && ed.pick < ed.palette.len {
            keep_undo(lv, *ed)
            index := add(*lv, ed.palette[ed.pick], snapped(ed, p))?
            spawn_object(*lv, index, *store)?
            lv.selected = index
        }
        ed.moving = false
    }
    return ok
}
