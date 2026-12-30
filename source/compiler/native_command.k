// The builder records native paths and flags in declaration order. The
// compiler keeps that order when deriving both compile and link arguments.
enum CcMode {
    Release
    Debug
    Address
    Thread
}

@safe extern fun kc_cc_mode(options: int) -> int

@safe extern fun kc_cc_flag(options, index: int) -> bool

@safe extern fun kc_cc_inputs(kind: int, project: bool) -> int

@safe extern fun kc_cc_root() -> int

fun cc_path(raw: int) -> int = native_path(kc_cc_root(), raw)

@safe extern fun kc_cc_files(owner: int) -> int

@safe extern fun kc_cc_headers(owner: int) -> bool

@safe extern fun kc_cc_packed() -> int

fun cc_configuration(options: int) -> CliBuild {
    return CliBuild{
        debug: kc_cc_flag(options, 0),
        native: kc_cc_flag(options, 1),
        size: kc_cc_flag(options, 2),
        strict: kc_cc_flag(options, 3),
        report: kc_cc_flag(options, 4),
        shared: kc_cc_flag(options, 5),
        hot: kc_cc_flag(options, 6),
        module: kc_cc_flag(options, 7),
        incremental: kc_cc_flag(options, 8),
        dev: kc_cc_flag(options, 9),
        pgo: kc_cc_flag(options, 10),
        no_cache: kc_cc_flag(options, 11),
        cache_info: kc_cc_flag(options, 12)
    }
}

fun cc_release(command: int, config: &CliBuild, os: &string, tiny: bool) {
    cli_word(command, config.size ? "-Os" : "-O3")
    if tiny || config.hot || config.module {
        return
    }
    switch os {
    case "linux", "android", "windows":
        cli_word(command, "-ffunction-sections")
        cli_word(command, "-fdata-sections")
        cli_word(command, "-Wl,--gc-sections")
        // The machine-code verifier needs the final symbol table.
        if config.size && !config.shared && os != "android" && kc_required_contracts() == 0 {
            cli_word(command, "-Wl,-s")
        }
    case "macos", "ios":
        cli_word(command, "-Wl,-dead_strip")
    }
}

fun cc_flags(command: int, mode: CcMode, config: &CliBuild, os: &string, verify, tiny, arm_clang: bool) {
    if (mode == CcMode.Address || mode == CcMode.Thread) && tiny {
        cli_fatal((kc_english() ? "TinyCC does not support --asan or --tsan. Select GCC or Clang with --cc" : "TinyCC не поддерживает --asan и --tsan, укажите GCC или Clang через --cc"))
    }
    cli_word(command, "-std=c99")
    if verify {
        cli_word(command, "-Xclang")
        cli_word(command, "-llvm-verify-each")
    }
    cli_word(command, "-fwrapv")
    cli_word(command, "-fno-strict-aliasing")
    if config.strict && !tiny {
        for flag in & {
            "-Wall", "-Wextra", "-Werror", "-Wno-missing-braces", "-Wno-missing-field-initializers",
            "-Wno-unused-parameter", "-Wno-unused-function", "-Wno-unused-variable", "-Wno-unused-but-set-variable",
            "-Wno-unused-value", "-Wno-sign-compare", "-Wno-pointer-sign", "-Wno-parentheses-equality"
        } {
            cli_word(command, flag)
        }
    } else {
        cli_word(command, "-w")
    }
    switch mode {
    case CcMode.Release:
        cc_release(command, config, os, tiny)
    case CcMode.Debug:
        cli_word(command, "-O0")
        cli_word(command, "-g")
    case CcMode.Address, CcMode.Thread:
        cli_word(command, config.debug ? "-O0" : "-O1")
        cli_word(command, "-g")
        cli_word(command, mode == CcMode.Address ? "-fsanitize=address,undefined" : "-fsanitize=thread")
        cli_word(command, "-fno-omit-frame-pointer")
        if mode == CcMode.Address {
            cli_word(command, "-fno-sanitize-recover=undefined")
        }
    }
    if config.report {
        cli_word(command, "-Rpass=loop-vectorize")
        cli_word(command, "-Rpass-missed=loop-vectorize")
        cli_word(command, "-Rpass-analysis=loop-vectorize")
    }
    if config.native && !tiny {
        cli_word(command, arm_clang ? "-mcpu=native" : "-march=native")
    }
    if config.shared {
        cli_word(command, "-shared")
        if os != "windows" {
            cli_word(command, "-fPIC")
        }
    }
    if config.hot && !config.module {
        cli_word(command, "-fPIC")
        cli_word(command, "-rdynamic")
    }
}

fun cc_inputs(command: int, kind: CliInputs, project: bool, prefix: &string) {
    inputs := kc_cc_inputs(int(kind), project)
    for i in 0..kc_native_word(inputs, -1) {
        raw := kc_native_word(inputs, i)
        if project && (kind == CliInputs.Include || kind == CliInputs.LibDir) {
            raw = cc_path(raw)
        }
        if prefix.len == 0 {
            kc_cli_push(command, raw)
        } else {
            cli_word(command, "{prefix}{tr_text(raw)}")
        }
    }
}

struct CcLinks {
    headers, sources, cpp, objc, process, net: bool
}

// Deduplicate source paths only. Repeated libraries and framework pairs
// may be intentional and follow all input objects.
fun cc_sources(command: int) -> CcLinks {
    links: CcLinks
    seen: map[string, bool]
    libraries: list[int]
    for i in 0..cp_count(CpTable.Packages) {
        owner := cp_item(CpTable.Packages, i)
        links.headers = links.headers || kc_cc_headers(owner)
        if kc_sp_package(owner, 0) != 0 {
            switch tc_text(10, owner) {
            case "process":
                links.process = true
            case "net":
                links.net = true
            }
        }
        files := kc_cc_files(owner)
        for j in 0..kc_native_word(files, -1) {
            raw := kc_native_word(files, j)
            name := tr_text(raw)
            links.sources = true
            links.cpp = links.cpp || import_source(&name) == ImportSource.Cpp
            links.objc = links.objc || path_suffix(&name, ".m")
            if command == 0 {
                continue
            }
            if sh_starts(&name, "-l") {
                libraries.push(raw)
            } else {
                full := kc_path_full(raw)
                key := tr_text(full)
                if !seen.has(&key) {
                    kc_cli_push(command, full)
                    seen[key] = true
                }
            }
        }
    }
    for item in &libraries {
        kc_cli_push(command, item)
    }
    return links
}

export fun kc_cc_uses(cpp: bool) -> bool {
    links := cc_sources(0)
    return cpp ? links.cpp : links.headers || links.sources
}

fun cc_libraries(command: int, os: &string, tiny, release: bool) {
    links := cc_sources(command)
    if links.objc {
        cli_word(command, "-lobjc")
    }
    cc_inputs(command, CliInputs.Lib, true, "-l")
    cc_inputs(command, CliInputs.Lib, false, "-l")
    if os != "windows" || !tiny {
        cli_word(command, "-lm")
    }
    if os == "windows" && !tiny {
        cli_word(command, "-lbcrypt")
        cli_word(command, "-static")
    }
    if os == "android" && cp_flag(CpFlag.Compute) {
        cli_word(command, "-DKONTUR_GLES31")
        cli_word(command, "-lEGL")
        cli_word(command, "-lGLESv3")
    }
    threads := cp_flag(CpFlag.Threads) || cp_flag(CpFlag.Tasks) || cp_flag(CpFlag.SingleMaps)
    if os != "web" && (threads || links.cpp || (links.process && os != "windows")) {
        cli_word(command, "-pthread")
    }
    if links.net && (os == "linux" || os == "android") {
        cli_word(command, "-ldl")
    }
    if os == "web" {
        cli_word(command, "-sALLOW_MEMORY_GROWTH=1")
        if cp_flag(CpFlag.Tasks) || kc_sp_context(1, 0, false) != 0 {
            cli_word(command, "-sASYNCIFY")
        }
        if release {
            cli_word(command, "-msimd128")
        }
    }
}

fun cc_arguments(command, driver, profile: int, mode: CcMode, config: &CliBuild, os: &string, verify, tiny, arm_clang: bool) {
    cli_append(command, driver, 0)
    cc_flags(command, mode, config, os, verify, tiny, arm_clang)
    if profile != 0 {
        // This is one LLVM option even if its profile directory contains spaces.
        kc_cli_push(command, profile)
    }
    cc_inputs(command, CliInputs.Include, true, "-I")
    cc_inputs(command, CliInputs.Include, false, "-I")
    cc_inputs(command, CliInputs.LibDir, true, "-L")
    when build.os != "web" {
        packed := packed_folder(kc_cc_packed())
        if packed != 0 {
            cli_word(command, "-I{tr_text(packed)}")
        }
    }
    cc_inputs(command, CliInputs.LibDir, false, "-L")
    cc_inputs(command, CliInputs.Flag, true, "")
    cc_inputs(command, CliInputs.Flag, false, "")
}

export fun kc_cc_command(command, driver, options, system, arch, output, file, profile, units: int, verify, tiny, clang: bool) {
    config := cc_configuration(options)
    mode := CcMode(kc_cc_mode(options))
    os := tr_text(system)
    cc_arguments(command, driver, profile, mode, &config, &os, verify, tiny, clang && tr_text(arch) == "arm64")
    cli_word(command, "-o")
    kc_cli_push(command, output)
    kc_cli_push(command, file)
    if config.incremental {
        cli_append(command, units, 0)
    }
    if config.module {
        if os != "windows" || !tiny {
            cli_word(command, "-lm")
        }
        return
    }
    cc_libraries(command, &os, tiny, mode == CcMode.Release)
    when build.os != "web" {
        if os == "web" && !config.shared {
            web_assets(command)
        }
    }
}
