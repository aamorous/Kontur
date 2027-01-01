package framebudget

fun feed(a: *Auto, n: int, dt: f32, gpu: i64 = 0) {
    for i in 0..n {
        _ = observe(*a, {frame: a.frame + 1, seconds: dt, triangles: u64(limit(a) - 210), gpu_frame: a.frame + 1, gpu_ns: gpu})
    }
}

@test fun default_phone_then_headroom_then_heat() {
    a: Auto
    assert(limit(a) == 50000)
    feed(*a, 122, 1.0 / 60.0)
    assert(limit(a) == 50000)
    feed(*a, 160, 1.0 / 60.0)
    assert(limit(a) == 72000)
    feed(*a, 300, 1.0 / 60.0, 12600000)
    assert(limit(a) == 100000 && a.transitions == 2)
    feed(*a, 32, 1.0 / 30.0)
    assert(limit(a) <= 50000)
    feed(*a, 160, 1.0 / 60.0)
    assert(limit(a) <= 50000)
}

@test fun interrupted_work_and_duplicate_queries_do_not_promote() {
    a: Auto
    for cycle in 0..6 {
        feed(*a, 150, 1.0 / 60.0)
        _ = observe(*a, {frame: a.frame + 1, seconds: 2, triangles: 11000})
    }
    for i in 0..600 {
        _ = observe(*a, {frame: a.frame, seconds: 0.010, triangles: 11000})
    }
    assert(limit(a) == 50000)
    feed(*a, 900, 1.0 / 60.0, 15900000)
    assert(limit(a) == 50000)
    for i in 0..600 {
        _ = observe(*a, {frame: a.frame + 1, seconds: 0.016, triangles: 46000, gpu_ns: 26000000, gpu_frame: a.query})
    }
    assert(limit(a) == 100000)
}

@test fun sustained_overdraw_and_low_end_do_not_oscillate() {
    a: Auto
    feed(*a, 500, 0.035)
    assert(limit(a) == 34000 && a.transitions == 1)
    feed(*a, 180, 0.016)
    assert(limit(a) == 34000)
    feed(*a, 440, 0.016)
    assert(limit(a) == 50000)
    for i in 0..55 {
        _ = observe(*a, {frame: a.frame + 1, seconds: 0.016, triangles: 53200})
    }
    assert(limit(a) == 34000 && a.peak == 53200)
    assert(fits(limit(a), 17000, 2) && !fits(limit(a), 17001, 2))
    assert(!fits(50000, 10000, 0) && !fits(50000, -1, 2))
}

@test fun one_slow_frame_and_pause_do_not_cut_detail() {
    a := Auto{level: Level.High}
    feed(*a, 21, 0.016)
    feed(*a, 1, 0.095)
    feed(*a, 420, 0.016)
    _ = observe(*a, {seconds: 2}, false)
    assert(limit(a) == 100000 && a.transitions == 0)
    feed(*a, 90, 0.016, 22600000)
    assert(limit(a) < 100000)
}

@test fun scale_uses_only_fresh_completed_gpu_time() {
    assert((resolution(0) or Resolution{}).fps == 0)
    assert((resolution(60, 0.2) or Resolution{}).fps == 0)
    assert((resolution(241) or Resolution{}).fps == 0)
    r := resolution(60, 0.61) or Resolution{}
    assert(scale(r) == 1)
    for n in 1..6 {
        assert(!adjust(*r, u64(n), u64(n), 24000000, n))
    }
    for i in 0..400 {
        assert(!adjust(*r, 5, 5, 27000000, i + 10))
        assert(!adjust(*r, 5, 6, 27000000, i + 10))
    }
    assert(adjust(*r, 9, 6, 24000000, 600))
    assert(scale(r) == 0.9375)
    for n in 10..400 {
        _ = adjust(*r, u64(n), u64(n - 2), 24000000, n + 800)
    }
    assert(scale(r) == 0.625)
    for n in 400..450 {
        _ = adjust(*r, u64(n), u64(n), 7000000, n + 800)
    }
    assert(scale(r) == 0.625)
    assert(!adjust(*r, 451, 451, 7000000, 500000000))
    for n in 452..542 {
        assert(!adjust(*r, u64(n), u64(n), 7000000, n + 500000000))
    }
    for n in 542..1500 {
        _ = adjust(*r, u64(n), u64(n), 7000000, n + 500000000)
    }
    assert(scale(r) == 1)
}
