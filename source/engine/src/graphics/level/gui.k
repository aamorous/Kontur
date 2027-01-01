package level

import "std:math"
import "std:strings"
import "gui"
import "sprite"
import "viewport"

file fun id(root: u64, n: int) -> u64 {
    return gui.part(root, u64(n))
}

file fun short(path: &string) -> string {
    start, end := 0, path.len
    for i, code in &path {
        if code == '/' || code == '\\' {
            start = i + 1
            end = path.len
        } else if code == '.' {
            end = i
        }
    }
    if end < start {
        end = path.len
    }
    name := path[start..end]
    if name.starts("town_") {
        name = name[5..]
    } else if name.starts("house_") {
        name = name[6..]
    }
    count := 0
    for i, code in &name {
        if count == 8 {
            return (name[0..i]).clone()
        }
        count += 1
    }
    return (name).clone()
}

file fun step_controls(g: *gui.Context, root: u64, n: int, label: &string) -> void or string {
    gui.row(*g, id(root, n), {width: gui.grow(), gap: 4})?
    gui.button(*g, id(root, n + 1), "-", {width: gui.px(28)})?
    gui.label(*g, id(root, n + 2), label, {width: gui.grow()})?
    gui.button(*g, id(root, n + 3), "+", {width: gui.px(28)})?
    return gui.end(*g)
}

// Build before gui.finish. edit_result applies the resolved events afterwards.
pub fun edit_gui(lv: &Level, ed: &Editor, g: *gui.Context, root: u64, width, height: f32) -> void or string {
    if !ed.on {
        return ok
    }
    panel := math.min(f32(224), width)
    gui.panel(*g, id(root, 1), {width - panel - 6, 56, panel, 0}, {padding: 6, gap: 4, background: g.palette.panel, capture: true})?
    gui.row(*g, id(root, 2), {width: gui.grow(), gap: 4})?
    gui.button(*g, id(root, 3), "Undo", {width: gui.grow()})?
    gui.toggle(*g, id(root, 4), "Snap", ed.snap, {width: gui.grow()})?
    gui.button(*g, id(root, 5), "Save", {width: gui.grow()})?
    gui.end(*g)?
    gui.label(*g, id(root, 6), ed.status_time > 0 ? ed.status : ed.pick >= 0 ? "tap: put" : "tap: pick, drag: move")?
    gui.end(*g)?
    if ed.palette.len > 0 {
        gui.panel(*g, id(root, 10), {6, height - 40, math.min(width - 12, f32(330)), 34}, {padding: 3, gap: 3, background: g.palette.panel, capture: true})?
        gui.row(*g, id(root, 11), {width: gui.grow(), gap: 3})?
        gui.button(*g, id(root, 12), "<", {width: gui.px(24)})?
        pages := (ed.palette.len + 3) / 4
        page := math.clamp(ed.page, 0, math.max(pages - 1, 0))
        for k in page * 4..math.min(page * 4 + 4, ed.palette.len) {
            gui.button(*g, id(root, 20 + k), short(ed.palette[k]), {width: gui.grow(), background: ed.pick == k ? g.palette.accent : vec4{}})?
        }
        gui.button(*g, id(root, 13), ">", {width: gui.px(24)})?
        gui.end(*g)?
        gui.end(*g)?
    }
    if lv.selected < 0 || lv.selected >= lv.objects.len {
        return ok
    }
    o := (lv.objects[lv.selected]).clone()
    height_needed := ed.colors ? f32(458) : f32(330)
    gui.panel(*g, id(root, 100), {width - panel - 6, math.max(height - height_needed - 46, f32(126)), panel, math.min(height_needed, math.max(height - 172, f32(50)))}, {padding: 6, gap: 4, background: g.palette.panel, capture: true, clip: true})?
    gui.label(*g, id(root, 101), short(o.asset))?
    gui.text_field(*g, id(root, 102), o.tag, "tag", {width: gui.grow()}, max_bytes: 256)?
    gui.text_field(*g, id(root, 103), o.props, "props: a=1 b=2", {width: gui.grow()})?
    step_controls(*g, root, 110, "turn {o.rotation:.0}")?
    step_controls(*g, root, 120, "size {o.scale:.1}")?
    if o.kind == Kind.Sprite {
        step_controls(*g, root, 130, "layer {o.layer}")?
        gui.checkbox(*g, id(root, 140), "flip", o.flip)?
    } else {
        step_controls(*g, root, 150, "up {o.pos.y:.2}")?
    }
    gui.toggle(*g, id(root, 160), "Colour", ed.colors)?
    if ed.colors {
        for k in 0..4 {
            gui.slider(*g, id(root, 170 + k), o.color[k], {width: gui.grow()})?
        }
    }
    gui.row(*g, id(root, 180), {width: gui.grow(), gap: 4})?
    gui.button(*g, id(root, 181), "Copy", {width: gui.grow()})?
    gui.button(*g, id(root, 182), "Del", {width: gui.grow()})?
    gui.end(*g)?
    return gui.end(*g)
}

file fun step_value(g: *gui.Context, root: u64, n: int) -> int {
    return (gui.clicked(*g, id(root, n + 3)) ? 1 : 0) - (gui.clicked(*g, id(root, n + 1)) ? 1 : 0)
}

pub fun edit_result(lv: *Level, ed: *Editor, store: *sprite.Store, g: *gui.Context, root: u64, device_dir: &string = "") -> void or string {
    if !ed.on {
        return ok
    }
    if gui.clicked(*g, id(root, 3)) {
        undo(*lv, *ed, *store)?
    }
    if next := gui.checked(*g, id(root, 4)) {
        ed.snap = next
    }
    if gui.clicked(*g, id(root, 5)) {
        switch result_value in save(lv, device_dir) {
        case ok:
            path := result_value
            say(*ed, &path)
        case fail:
            say(*ed, "save failed")
        }
    }
    pages := (ed.palette.len + 3) / 4
    if pages > 0 {
        if gui.clicked(*g, id(root, 12)) {
            ed.page = (ed.page + pages - 1) % pages
        }
        if gui.clicked(*g, id(root, 13)) {
            ed.page = (ed.page + 1) % pages
        }
        for k in 0..ed.palette.len {
            if gui.clicked(*g, id(root, 20 + k)) {
                ed.pick = ed.pick == k ? -1 : k
            }
        }
    }
    if lv.selected < 0 || lv.selected >= lv.objects.len {
        return ok
    }
    if gui.clicked(*g, id(root, 181)) {
        duplicate(*lv, *ed, *store)?
        return ok
    }
    if gui.clicked(*g, id(root, 182)) {
        _ = erase(*lv, *ed, *store)
        return ok
    }
    if next := gui.checked(*g, id(root, 160)) {
        ed.colors = next
    }
    turn := step_value(*g, root, 110)
    size := step_value(*g, root, 120)
    layer := step_value(*g, root, 130)
    up := step_value(*g, root, 150)
    changed := turn != 0 || size != 0 || layer != 0 || up != 0 || gui.text_changed(*g, id(root, 102)) || gui.text_changed(*g, id(root, 103)) || gui.clicked(*g, id(root, 140))
    for k in 0..4 {
        if v := gui.changed(*g, id(root, 170 + k)) {
            changed = true
        }
    }
    if !changed {
        return ok
    }
    keep_undo(lv, *ed)
    i := lv.selected
    _ = gui.text_result(*g, id(root, 102), *lv.objects[i].tag)
    props_changed := gui.text_result(*g, id(root, 103), *lv.objects[i].props)
    lv.objects[i].rotation += f32(turn) * 15
    lv.objects[i].scale *= size > 0 ? f32(1.1) : size < 0 ? f32(1 / 1.1) : f32(1)
    lv.objects[i].layer += layer
    lv.objects[i].pos.y += f32(up) * 0.25
    if next := gui.checked(*g, id(root, 140)) {
        lv.objects[i].flip = next
    }
    for k in 0..4 {
        if v := gui.changed(*g, id(root, 170 + k)) {
            lv.objects[i].color[k] = v
        }
    }
    if props_changed {
        return spawn_object(*lv, i, *store)
    }
    return apply(*lv, i, *store)
}
