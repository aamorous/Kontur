package gui

import "std:math"
import "font"
import "viewport"

fun constrained(value: f32, size: &Size) -> f32 {
    result := math.max(value, size.min)
    return size.max > 0 ? math.min(result, size.max) : result
}

fun wanted(size: &Size, intrinsic, available: f32) -> f32 {
    switch size.kind {
    case Fixed:
        return constrained(math.max(size.value, f32(0)), size)
    case Percent:
        return constrained(available * math.clamp(size.value, f32(0), f32(1)), size)
    case Grow:
        return constrained(0, size)
    case Fit:
        return constrained(intrinsic, size)
    }
    return 0
}

fun measure(g: *Context, face: &font.Face) -> bool {
    reflow_needed := false
    for back in 0..g.nodes.len {
        index := g.nodes.len - 1 - back
        node := g.nodes[index]
        preferred := node.preferred
        height := text_height(g, node)
        pad := padding(node.style)
        wraps := (node.style.wrap && node.text_len > 0 && node.kind != Kind.TextField) || node.kind == Kind.Tooltip
        if node.kind == Kind.Label || node.kind == Kind.Button || node.kind == Kind.Toggle || node.kind == Kind.Checkbox || node.kind == Kind.Radio || node.kind == Kind.Tab || node.kind == Kind.ListItem || node.kind == Kind.Dropdown || node.kind == Kind.StepButton || node.kind == Kind.Slot {
            preferred = font.measure(face, g.labels[node.text_at], height)
            preferred.y = height
            if node.icon_below {
                preferred.x = math.max(preferred.x, node.icon_size.x)
                preferred.y = node.icon_size.y + (node.text_len > 0 ? height + (node.style.gap > 0 ? node.style.gap : g.palette.padding) : f32(0))
            } else {
                preferred.x += icon_width(g, node)
                preferred.y = math.max(preferred.y, node.icon_size.y)
            }
            if node.kind == Kind.Toggle || node.kind == Kind.Checkbox || node.kind == Kind.Radio {
                preferred.x += g.palette.button_height
            }
            if node.kind != Kind.Label {
                preferred += vec2{g.palette.padding * 2, g.palette.padding * 2}
                preferred.y = math.max(preferred.y, g.palette.button_height)
            }
        }
        if node.kind == Kind.TextField {
            preferred = {200, math.max(g.palette.button_height, height + g.palette.padding * 2)}
        }
        if node.kind == Kind.Slider || node.kind == Kind.Progress {
            preferred = {100, g.palette.button_height}
        }
        if node.kind == Kind.Tooltip {
            wrap_width := math.max(math.min(node.style.width.value, g.width) - 2 * pad.x, f32(1))
            preferred = font.wrapped_size(face, g.labels[node.text_at], height, wrap_width)
        }
        if node.first >= 0 {
            main, across: f32
            count := 0
            child := node.first
            for child >= 0 {
                if !g.nodes[child].floating {
                    size := g.nodes[child].preferred
                    wraps = wraps || g.nodes[child].wraps
                    main += node.axis == Axis.Row ? size.x : size.y
                    across = math.max(across, node.axis == Axis.Row ? size.y : size.x)
                    count += 1
                }
                child = g.nodes[child].next
            }
            main += node.style.gap * f32(math.max(count - 1, 0))
            preferred = node.axis == Axis.Row ? vec2{main, across} : vec2{across, main}
        }
        preferred += vec2{pad.x * 2, pad.y * 2 + node.header}
        // Percent/Grow derive their final size from the resolved parent.
        preferred.x = constrained(node.style.width.kind == Sizing.Fixed ? math.max(node.style.width.value, f32(0)) : preferred.x, node.style.width)
        preferred.y = constrained(node.style.height.kind == Sizing.Fixed ? math.max(node.style.height.value, f32(0)) : preferred.y, node.style.height)
        g.nodes[index].preferred = preferred
        g.nodes[index].wraps = wraps
        reflow_needed = reflow_needed || wraps
    }
    return reflow_needed
}

// Resolve widths before wrapped heights, then propagate Fit heights upward.
// All dimensions belong to this frame; no previous layout participates.
fun flow_width(node: &Node, available: f32) -> f32 {
    width := wanted(node.style.width, node.preferred.x, available)
    return node.wraps && node.style.width.kind == Sizing.Fit ? math.min(width, available) : width
}

fun reflow(g: *Context, index: int, width: f32, face: &font.Face) {
    node := g.nodes[index]
    pad := padding(node.style)
    inner := math.max(width - 2 * pad.x, f32(0))
    if ((node.style.wrap && node.text_len > 0) || node.kind == Kind.Tooltip) && node.kind != Kind.TextField {
        extra := node.kind == Kind.Label || node.kind == Kind.Tooltip ? f32(0) : g.palette.padding
        available := math.max(inner - icon_width(g, node) - 2 * extra, f32(1))
        size := font.wrapped_size(face, g.labels[node.text_at], text_height(g, node), available)
        height := node.icon_below ? node.icon_size.y + size.y + (node.style.gap > 0 ? node.style.gap : g.palette.padding) + 2 * extra : math.max(size.y, node.icon_size.y) + 2 * extra
        if node.kind != Kind.Label && node.kind != Kind.Tooltip {
            height = math.max(height, g.palette.button_height)
        }
        if node.style.height.kind != Sizing.Fixed {
            g.nodes[index].preferred.y = constrained(height + 2 * pad.y, node.style.height)
        }
    }
    if node.first < 0 {
        return
    }
    row := node.axis == Axis.Row
    used: f32
    count := 0
    child := node.first
    for child >= 0 {
        if !g.nodes[child].floating {
            size := flow_width(g.nodes[child], inner)
            if !row && (g.nodes[child].style.width.kind == Sizing.Grow || (node.style.align == Align.Stretch && g.nodes[child].style.width.kind == Sizing.Fit)) {
                size = constrained(inner, g.nodes[child].style.width)
            }
            g.nodes[child].allocated.x = size
            used += size
            count += 1
        }
        child = g.nodes[child].next
    }
    if row {
        left := math.max(inner - used - node.style.gap * f32(math.max(count - 1, 0)), f32(0))
        for pass in 0..count {
            weight: f32
            child = node.first
            for child >= 0 {
                s := g.nodes[child].style.width
                size := g.nodes[child].allocated.x
                if !g.nodes[child].floating && s.kind == Sizing.Grow && (s.max == 0 || size + 0.00001 < s.max) {
                    weight += s.value > 0 ? s.value : f32(1)
                }
                child = g.nodes[child].next
            }
            if left < 0.00001 || weight == 0 {
                break
            }
            added: f32
            child = node.first
            for child >= 0 {
                s := g.nodes[child].style.width
                size := g.nodes[child].allocated.x
                if !g.nodes[child].floating && s.kind == Sizing.Grow && (s.max == 0 || size + 0.00001 < s.max) {
                    next := constrained(size + left * (s.value > 0 ? s.value : f32(1)) / weight, s)
                    g.nodes[child].allocated.x = next
                    added += next - size
                }
                child = g.nodes[child].next
            }
            if added < 0.00001 {
                break
            }
            left = math.max(left - added, f32(0))
        }
    }
    preferred: f32
    count = 0
    child = node.first
    for child >= 0 {
        if g.nodes[child].floating {
            box := floating_box(*g, child)
            reflow(*g, child, box.w, face)
        } else {
            reflow(*g, child, g.nodes[child].allocated.x, face)
            height := g.nodes[child].preferred.y
            preferred = row ? math.max(preferred, height) : preferred + height
            count += 1
        }
        child = g.nodes[child].next
    }
    if node.style.height.kind != Sizing.Fixed {
        if !row {
            preferred += node.style.gap * f32(math.max(count - 1, 0))
        }
        g.nodes[index].preferred.y = constrained(preferred + 2 * pad.y + node.header, node.style.height)
    }
}

fun arrange(g: *Context, index: int, box: &viewport.Rect, inherited: &viewport.Rect) {
    node := g.nodes[index]
    row := node.axis == Axis.Row
    pad := padding(node.style)
    g.nodes[index].box = box
    clip := node.style.clip || scroll_kind(node.kind) ? viewport.intersect(inherited, box) : inherited
    g.nodes[index].clip = clip
    width, height := math.max(box.w - 2 * pad.x, f32(0)), math.max(box.h - 2 * pad.y - node.header, f32(0))
    main := row ? width : height
    count := 0
    used: f32
    child := node.first
    for child >= 0 {
        if !g.nodes[child].floating {
            style := g.nodes[child].style
            preferred := g.nodes[child].preferred
            size: vec2 = {flow_width(g.nodes[child], width), wanted(style.height, preferred.y, height)}
            if node.style.align == Align.Stretch {
                if row && style.height.kind == Sizing.Fit {
                    size.y = constrained(height, style.height)
                }
                if !row && style.width.kind == Sizing.Fit {
                    size.x = constrained(width, style.width)
                }
            }
            // Grow stretches to available space on the cross axis.
            if row && style.height.kind == Sizing.Grow {
                size.y = constrained(height, style.height)
            }
            if !row && style.width.kind == Sizing.Grow {
                size.x = constrained(width, style.width)
            }
            g.nodes[child].allocated = size
            used += row ? size.x : size.y
            count += 1
        }
        child = g.nodes[child].next
    }
    used += node.style.gap * f32(math.max(count - 1, 0))
    left := math.max(main - used, f32(0))
    // Redistribute free space after any grow item reaches its maximum.
    for pass in 0..count {
        weight: f32
        child = node.first
        for child >= 0 {
            s := row ? g.nodes[child].style.width : g.nodes[child].style.height
            size := row ? g.nodes[child].allocated.x : g.nodes[child].allocated.y
            if !g.nodes[child].floating && s.kind == Sizing.Grow && (s.max == 0 || size + 0.00001 < s.max) {
                weight += s.value > 0 ? s.value : f32(1)
            }
            child = g.nodes[child].next
        }
        if left < 0.00001 || weight == 0 {
            break
        }
        added: f32
        child = node.first
        for child >= 0 {
            s := row ? g.nodes[child].style.width : g.nodes[child].style.height
            size := row ? g.nodes[child].allocated.x : g.nodes[child].allocated.y
            if !g.nodes[child].floating && s.kind == Sizing.Grow && (s.max == 0 || size + 0.00001 < s.max) {
                next := constrained(size + left * (s.value > 0 ? s.value : f32(1)) / weight, s)
                added += next - size
                if row {
                    g.nodes[child].allocated.x = next
                } else {
                    g.nodes[child].allocated.y = next
                }
            }
            child = g.nodes[child].next
        }
        if added < 0.00001 {
            break
        }
        left = math.max(left - added, f32(0))
        used += added
    }
    across: f32
    child = node.first
    for child >= 0 {
        if !g.nodes[child].floating {
            across = math.max(across, row ? g.nodes[child].allocated.y : g.nodes[child].allocated.x)
        }
        child = g.nodes[child].next
    }
    content := row ? vec2{used + 2 * pad.x, across + 2 * pad.y} : vec2{across + 2 * pad.x, used + 2 * pad.y}
    g.nodes[index].content = content
    offset := node.scroll
    if scroll_kind(node.kind) {
        offset.x = math.clamp(offset.x, f32(0), math.max(content.x - box.w, f32(0)))
        offset.y = math.clamp(offset.y, f32(0), math.max(content.y - box.h, f32(0)))
    } else {
        offset = {}
    }
    g.nodes[index].scroll = offset
    cursor := (row ? pad.x : pad.y) + (node.style.justify == Align.Center ? left / 2 : node.style.justify == Align.End ? left : f32(0))
    child = node.first
    for child >= 0 {
        if g.nodes[child].floating {
            arrange(*g, child, floating_box(*g, child), {0, 0, g.width, g.height})
        } else {
            size := g.nodes[child].allocated
            cross_space := (row ? height - size.y : width - size.x)
            cross := (row ? pad.y : pad.x) + (node.style.align == Align.Center ? cross_space / 2 : node.style.align == Align.End ? cross_space : f32(0))
            at := row ? vec2{cursor, cross} : vec2{cross, cursor}
            at += vec2{box.x, box.y + node.header} - offset
            arrange(*g, child, {at.x, at.y, size.x, size.y}, clip)
            cursor += (row ? size.x : size.y) + node.style.gap
        }
        child = g.nodes[child].next
    }
}

pub fun finish(g: *Context, face: &font.Face) -> void or string {
    if !g.building || g.stack.len != 1 {
        return fail "gui.finish: контейнеры должны быть закрыты через gui.end"
    }
    if !(g.palette.text_height > 0 && g.palette.text_height < 1e5 && g.palette.button_height > 0 && g.palette.button_height < 1e5 && g.palette.padding >= 0 && g.palette.padding < 1e5 && g.palette.menu_height >= 0 && g.palette.menu_height < 1e5 && g.palette.menu_gap >= 0 && g.palette.menu_gap < 1e5 && g.palette.progress_inset >= 0 && g.palette.progress_inset < 1e6) {
        return fail "gui.finish: неверные размеры темы"
    }
    for node in &g.nodes {
        if node.style.dismiss && (!node.floating || !container_kind(node.kind)) {
            return fail "gui.finish: dismiss доступен только плавающей панели или окну"
        }
    }
    g.building = false
    if measure(*g, face) {
        reflow(*g, 0, g.width, face)
    }
    arrange(*g, 0, {0, 0, g.width, g.height}, {0, 0, g.width, g.height})
    order_nodes(*g)
    interact(*g)
    apply_focus(*g)
    edit_fields(*g, face)?
    update_overlays(*g)
    g.ready = true
    g.pending = g.pending || g.events.len > 0
    return ok
}
