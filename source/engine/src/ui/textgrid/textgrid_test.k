package textgrid

import "std:math"

@test fun fira_terminal_metrics() {
    g := make(10.8, 16.83, 4.77, 21.6, 1.35, 0.9)
    assert(g.cell == 11 && g.row == 22 && g.baseline == 17 && g.underline == 18 && g.thickness == 1)
}

@test fun physical_pixels_at_fractional_dpi() {
    for dpi in &list[f32] {
        1, 1.25, 1.5, 1.75, 2
    } {g := make(10.8, 16.83, 4.77, 21.6, 1.35, 0.9, dpi)
        for n in 0..150 {
            for p in &list[f32] {
                f32(n) * g.cell, f32(n) * g.row, g.baseline, g.underline, g.thickness
            } {assert(math.abs(p * dpi - math.round(p * dpi)) < 0.001)}
        }
        assert(g.underline + g.thickness <= g.row)}
}

@test fun unicode_cells() {
    assert(columns("err error") == 9)
    assert(columns("ёж") == 2)
    assert(columns("a\tб") == 5)
    assert(columns("é") == 1)
    assert(columns("界") == 2)
}
