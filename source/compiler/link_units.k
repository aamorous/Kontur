when build.os != "web" {
    @safe extern fun kc_cc_units() -> int

    @safe extern fun kc_cc_add_unit(path, fresh: int)

    fun cc_stage_unit(dir, code, output, index: int, fresh: *bool) -> int {
        if dir != 0 {
            created: bool
            path := cache_c_source(dir, code, index >= 0, *created)
            if path != 0 {
                fresh = created
                return path
            }
        }
        suffix := index < 0 ? "common.c" : "unit-{index}.i"
        file := tc_native_text("{tr_text(output)}.{suffix}")
        kc_cli_temporary(file, false)
        if kc_sh_fs(9, file, code) == 0 {
            cli_fatal("kontur incremental: cannot write {tr_text(file)}")
        }
        return file
    }

    fun cc_stage_units(code, output: int) -> int {
        units := kc_cc_units()
        cache := ir_settings.cache
        dir := 0
        if cache != 0 {
            dir = package_child(cache, "units")
            kc_sh_fs(8, dir, 0)
        }
        common_fresh := true
        source := cc_stage_unit(dir, code, output, -1, *common_fresh)
        early := 0
        for i in 0..kc_native_word(units, -1) {
            fresh: bool
            unit := cc_stage_unit(dir, kc_native_word(units, i), output, i, *fresh)
            if fresh && !common_fresh && early == 0 {
                early = i + 1
            }
            kc_cc_add_unit(unit, early)
        }
        return source
    }
}
