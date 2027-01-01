package model

import "framebudget"
import "engine:internal/gfx"

@test fun dual_cameras_do_not_double_the_measured_refresh_rate() {
    m: Meter
    info := gfx.Stats{triangles: 47500, gpu_ns: -1}
    for i in 0..200 {
        info.frame = u64(i)
        _ = measure(*m, info, i64(i) * 16666667, true)
        assert(!measure(*m, info, i64(i) * 16666667 + 1000, true))
    }
    assert(framebudget.limit(m.quality) == 72000 && m.quality.peak == 47500)
    assert(!measure(*m, info, 9100000000, false))
    for j in 0..35 {
        info.frame += 1
        _ = measure(*m, info, 9500000000 + i64(j) * 34000000, true)
    }
    assert(framebudget.limit(m.quality) <= 50000)
}
