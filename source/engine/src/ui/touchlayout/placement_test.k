package touchlayout

import "std:math"

fun example() -> Pattern {
    p := Pattern{count: 3, stick: 2, badge: true}
    p.keys[0] = {{87, 87}, 52, false}
    p.keys[1] = {{58, 231}, 33, false}
    p.keys[2] = {{106, 99}, 57, true}
    return p
}

@test fun separate_layout_slots_and_decode_limits() {
    s: Saved
    s.fixed = true
    s.modes[0].values[0] = {-3, 4, 2}
    s.modes[1].values[2] = {2, 15, 1}
    b := encode(s, 3)
    assert(b.len < 1024)
    assert(decode(&b, 3) == s)
    assert(decode(&b, 4) == Saved{})
    assert(decode(b[..b.len - 1], 3) == Saved{})
    s.modes[1].values[2].step = MAX_STEP + 1
    assert(decode(encode(s, 3), 3) == Saved{})
    s.modes[1].values[2] = {999999, 1, 0}
    assert(decode(encode(s, 3), 3) == Saved{})
}

@test fun dragging_respects_the_badge_and_overflow_is_not_saved() {
    area := Area{43, 21, 961, 527, false}
    g := example()
    l: Layout
    d := arrange(area, g, l)
    assert(fits(d, g))
    assert(!change(*l, area, g, 1, d.badge.p, 1))
    assert(!change(*l, area, g, 1, d.keys[0].p, 0))
    assert(l == Layout{})
    assert(change(*l, area, g, 2, {-110, 1297}, 6))
    d = arrange(area, g, l)
    assert(d.keys[2].p.x > area.left + d.keys[2].r && d.keys[2].p.y < area.bottom - d.keys[2].r)
    assert(math.abs(l.values[2].x) < 60 && math.abs(l.values[2].y) < 60)
    assert(hit(d, d.keys[2].p) == 2 && hit(d, d.keys[2].p, 2) == -1)
    assert(change(*l, area, g, 1, {800, 290}, 5))
    d = arrange(area, g, l)
    assert(d.keys[1].p == vec2{800, 290})
    assert(hit(d, {844, 290}) == 1 && hit(d, {848, 290}) == -1)
}

@test fun mirror_and_resize_preserve_the_active_corner() {
    g := example()
    g.badge = false
    layout: Layout
    layout.values[1] = {6, 12, 2}
    a := Area{21, 16, 916, 521, false}
    b := Area{64, 16, 1341, 521, false}
    normal := arrange(a, g, layout)
    wide := arrange(b, g, layout)
    for key in *g.keys {
        key.left = !key.left
    }
    mirrored := arrange(b, g, layout)
    for j in 0..g.count {
        assert(normal.keys[j].r == wide.keys[j].r && normal.keys[j].p.y == wide.keys[j].p.y)
        assert(wide.keys[j].p.x + mirrored.keys[j].p.x == b.left + b.right)
    }
    assert(a.right - normal.keys[1].p.x == b.right - wide.keys[1].p.x)
}

@test fun narrow_layout_edits_begin_from_the_visible_fallback() {
    area := Area{19, 16, 941, 524, false}
    g := example()
    original: Layout
    original.values[0] = {-29, 144, 3}
    l := original
    d := arrange(area, g, l)
    assert(d.fallback && fits(d, g) && l == original)
    assert(!change(*l, area, g, 1, d.keys[0].p, 0))
    assert(l == original)
    assert(change(*l, area, g, 2, {154, 391}, 2))
    after := arrange(area, g, l)
    assert(fits(after, g) && !after.fallback && after.keys[0] == d.keys[0])
    assert(after.keys[2].p == vec2{154, 391} && after.keys[2].r > d.keys[2].r)
}
