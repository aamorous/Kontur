package system

import "viewport"

@test fun camera_bounds_can_begin_outside_the_window_in_landscape() {
    raw: f32[29]
    raw[5] = 4
    // A 1280 x 592 display with the window starting below a 42 px bar.
    // The camera occupies (0, -33) .. (136, 112) on that display.
    raw[8], raw[9], raw[10], raw[11] = 0, -75, 136, 145
    raw[12], raw[13], raw[14], raw[15] = 1144, -75, 136, 145
    raw[16], raw[17], raw[18], raw[19] = -20, 510, 62, 75
    raw[20], raw[21], raw[22], raw[23] = 1284, 30, 42, 75
    edges: ScreenEdges
    read_cutouts(*edges, raw, {width: 640, height: 275, scale: 2})
    assert(edges.count == 3)
    assert(edges.cutouts[0] == viewport.Rect{0, 0, 68, 35})
    assert(edges.cutouts[1] == viewport.Rect{572, 0, 68, 35})
    assert(edges.cutouts[2] == viewport.Rect{0, 255, 21, 20})
    raw[5] = 0
    read_cutouts(*edges, raw, {width: 640, height: 275, scale: 2})
    assert(edges.count == 0)
}
