@safe extern fun kc_cc_settings(options, mode: int, dev, cache, info, contracts, verify: bool) -> bool

fun cc_switch(name: &string) -> bool {
    value := cli_env(name)
    return value.len != 0 && value != "0"
}

struct CcBuildPlan {
    keep, active, info, isolated, cache, audit: bool
}

// Release checks also run when every native object came from the cache.
// Debugging, profiling and incremental splitting have independent rules.
fun cc_build_mode(options: int, terminal, verifying, keep: bool) -> CcBuildPlan {
    os, arch := tc_text(13, 0), tc_text(14, 0)
    foreign := os != tr_text(kc_cli_host(true)) || arch != tr_text(kc_cli_host(false))
    selected := 0
    when build.os != "web" {
        selected = kc_native_words(cc_driver())
        cc_probe(selected, &os, &arch)
    }
    config := cc_configuration(options)
    mode := CcMode(kc_cc_mode(options))
    release := mode == CcMode.Release && !config.dev && !config.debug && !config.hot
    cache := !config.report && !config.no_cache && !cc_switch("KONTUR_NO_CACHE")
    info := config.cache_info || cc_switch("KONTUR_CACHE_INFO")
    if foreign && cc_explicit() == 0 && cc_cross() == 0 && cli_env("CC").len == 0 {
        hint := cc_hint(cc_kind(tc_text(13, 0)))
        cli_fatal((kc_english() ? "building for {os} ({arch}) requires a suitable C compiler. {hint} or set KONTUR_CC=..." : "сборка под {os} ({arch}) — нужен компилятор C под неё, здесь его нет: {hint}; или KONTUR_CC=..."))
    }
    if config.hot && (os != "linux" || foreign || config.pgo || (config.shared && !config.module)) {
        cli_fatal((kc_english() ? "--hot requires native Linux development with a separate host. Use --hot-module to build its code" : "--hot: разработка на native Linux, отдельный host; --hot-module собирает его код"))
    }
    if mode == CcMode.Release && !release {
        mode = CcMode.Debug
    }
    dev := config.dev && mode != CcMode.Address && mode != CcMode.Thread
    active := !config.hot && !config.pgo && !config.report
    isolated := false
    when build.os != "web" {
        if active && config.incremental && !config.shared && os == "linux" && !foreign && kc_native_word(selected, -1) == 1 {
            driver := tr_text(kc_cli_base(kc_native_word(selected, 0)))
            versioned := driver.len > 6 && sh_starts(&driver, "clang-") && digit(driver[6])
            isolated = driver == "cc" || driver == "clang" || versioned
        }
        kc_cli_release(selected)
    }
    split := isolated && mode == CcMode.Release && !config.native && (arch == "amd64" || arch == "arm64") &&
    kc_path_environment(tc_native_text("CCC_OVERRIDE_OPTIONS")) == 0
    ir_settings.isolated = isolated
    ir_settings.split = split
    ir_settings.info = info
    audit := kc_cc_settings(options, int(mode), dev, cache, info, terminal && release,
        (terminal || verifying) && release)
    return CcBuildPlan{
        keep: keep || mode == CcMode.Debug || config.debug || config.report,
        active: active,
        info: info,
        isolated: isolated,
        cache: cache,
        audit: audit
    }
}
