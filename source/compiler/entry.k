// Package, type and syntax tables live for one compilation. The native
// bridge keeps their storage stable and exposes opaque handles to Kontur.
@safe extern fun kc_load_packages() -> bool

@safe extern fun kc_check_types() -> bool

@safe extern fun kc_emit_program()

export fun kc_compile(generate: bool, lower: bool) -> bool {
    required_contracts = 0
    ir_settings.active = generate && lower
    build_metrics = {}
    start := build_tick()
    if !kc_load_packages() {
        return false
    }
    build_metrics.load_ms = build_ms(start)
    start = build_tick()
    if !kc_check_types() {
        return false
    }
    build_metrics.check_ms = build_ms(start)
    cp_contracts()
    if generate {
        cxx_materialize()
    }
    when build.os == "web" {
        if generate {
            kc_emit_program()
        }
    } else {
        units: UnitPlan
        if lower || (generate && required_contracts != 0) {
            start = build_tick()
            ir_prepare()
            if generate {
                unit_plan(*units)
                // Imported native headers can require one translation unit.
                if units.shards < 0 {
                    ir_settings.isolated = false
                }
            }
            // Scalar C bodies are emitted while their MIR is available.
            // Charge that time to C generation exactly once.
            build_metrics.ir_ms = build_ms(start) - build_metrics.body_ms
        }
        if generate {
            start = build_tick()
            kc_emit_program()
            if lower {
                unit_emit(*units)
            }
            build_metrics.emit_ms = build_ms(start) + build_metrics.body_ms
        }
    }
    return true
}
