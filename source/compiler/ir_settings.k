enum IrStage {
    None,
    Hir,
    Mir,
    Optimized
}

// One request per compiler process. Native callbacks retain the actual
// source, type and object tables. This record carries the choices of passes.
struct IrSettings {
    stage: IrStage
    active, listing, pretty, positions, split, isolated, info: bool
    check_leaves, require_body: bool
    cache, context, comparison, requested: int
}

struct BuildMetrics {
    reused, rebuilt, regions, mir_built, semantic_hits, pack_hits, units: int
    region_built, region_hits, fragment_built, fragment_hits: int
    load_ms, check_ms, ir_ms, hir_ms, mir_ms, optimize_ms: f64
    body_ms, emit_ms, native_ms, link_ms: f64
}

ir_settings: IrSettings
build_metrics: BuildMetrics

@safe extern fun kc_ir_tick() -> f64

fun build_tick() -> f64 = ir_settings.info ? kc_ir_tick() : 0.0

fun build_ms(start: f64) -> f64 = ir_settings.info ? (kc_ir_tick() - start) * 1000.0 : 0.0
