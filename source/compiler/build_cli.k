@safe extern fun kc_cli_compile(options: int, debug, dev, address, thread, native, size, strict, report: bool)

@safe extern fun kc_cli_link(options: int, shared, hot, module, pgo, tests, no_cache, cache_info, incremental: bool)

struct CliBuild {
    debug, dev, address, thread, native, size, strict, report: bool
    shared, hot, module, pgo, tests, no_cache, cache_info, incremental: bool
}

export fun kc_build_options(args, first, options, profile: int) -> int {
    o: CliBuild
    output := 0
    count := kc_native_word(args, -1)
    i := first
    for i < count {
        word := tr_text(kc_native_word(args, i))
        i += 1
        switch word {
        case "-o":
            if i == count || driver_arg(args, i).len == 0 || sh_starts(driver_arg(args, i), "--") {
                cli_fatal((kc_english() ? "kontur build -o: specify an output file" : "kontur build -o: укажите выходной файл"))
            }
            output = kc_native_word(args, i)
            i += 1
        case "--debug":
            o.debug = true
        case "--asan", "--tsan":
            o.address = o.address || word == "--asan"
            o.thread = o.thread || word == "--tsan"
            if o.address && o.thread {
                cli_fatal((kc_english() ? "--asan and --tsan are mutually exclusive" : "--asan и --tsan нельзя использовать одновременно"))
            }
        case "--dev":
            o.dev = true
        case "--shared":
            o.shared = true
        case "--hot":
            o.hot = true
        case "--hot-module":
            o.hot = true
            o.module = true
            o.shared = true
        case "--size":
            o.size = true
        case "--no-cache":
            o.no_cache = true
        case "--cache-info":
            o.cache_info = true
        case "--incremental":
            o.incremental = true
        case "--opt-report":
            o.report = true
        case "--cpu":
            if i >= count || tr_text(kc_native_word(args, i)) != "native" {
                cli_fatal((kc_english() ? "--cpu native is for this machine's CPU" : "--cpu native — под процессор этой машины"))
            }
            o.native = true
            i += 1
        case "--pgo":
            o.pgo = true
        case "--tests":
            o.tests = true
        case "--strict-c":
            o.strict = true
        case "--":
            for j in i..count {
                kc_cli_push(profile, kc_native_word(args, j))
            }
            i = count
        default:
            cli_fatal((kc_english() ? "unknown argument: {word}" : "непонятный аргумент: {word}"))
        }
    }
    kc_cli_compile(options, o.debug, o.dev, o.address, o.thread, o.native, o.size, o.strict, o.report)
    kc_cli_link(options, o.shared, o.hot, o.module, o.pgo, o.tests, o.no_cache, o.cache_info, o.incremental)
    return output
}
