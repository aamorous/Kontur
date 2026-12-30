@safe extern fun kc_cli_host(os: bool) -> int

@safe extern fun kc_cli_jobs(text: int)

cli_asset_mode: int

@safe extern fun kc_cli_target(os, arch, cc: int, os_given, arch_given, debug: bool)

@safe extern fun kc_cli_target_list(kind: int) -> int

@safe extern fun kc_cli_unique(items, text: int)

enum CliInputs {
    Include
    LibDir
    Lib
    Flag
    Asset
    Define
}

fun cli_input(kind: CliInputs, raw: int) {
    list_id := kc_cli_target_list(int(kind))
    if kind == CliInputs.Flag || kind == CliInputs.Define {
        kc_cli_push(list_id, raw)
    } else {
        kc_cli_unique(list_id, raw)
    }
}

fun cli_arch(value: int) -> int {
    switch tr_text(value) {
    case "x64", "x86_64", "x86-64":
        return tc_native_text("amd64")
    case "aarch64":
        return tc_native_text("arm64")
    case "wasm":
        return tc_native_text("wasm32")
    }
    return value
}

fun cli_default_arch(os: int) -> int {
    name := tr_text(os)
    if name == "web" {
        return tc_native_text("wasm32")
    }
    if (name == "android" || name == "ios") && name != tr_text(kc_cli_host(true)) {
        return tc_native_text("arm64")
    }
    return kc_cli_host(false)
}

fun cli_fatal(message: &string) {
    kc_cli_fatal(tc_native_text(message))
}

fun cli_platform(value: int, os: bool, option: &string) -> int {
    selected := os ? value : cli_arch(value)
    name := tr_text(selected)
    if !file_platform(&name, os) {
        valid := os ? TargetSystems : TargetMachines
        cli_fatal((kc_english() ? "{option} {name}: expected one of {valid}" : "{option} {name}: не знаю такой; есть {valid}"))
    }
    return selected
}

// Strip global flags once. An argument after -- belongs to the program,
// even when it looks like a compiler flag.
export fun kc_select_target(args, rest: int) {
    os, arch, cc, assets: int
    debug := false
    count := kc_native_word(args, -1)
    i := 0
    for i < count {
        raw := kc_native_word(args, i)
        word := tr_text(raw)
        i += 1
        if i > 1 && word == "--" {
            for j in i - 1..count {
                kc_cli_push(rest, kc_native_word(args, j))
            }
            break
        }
        if word.len > 2 && tc_instance_starts(&word, "-D") {
            cli_define(word[2..])
            cli_input(CliInputs.Define, raw)
            continue
        }
        switch word {
        case "--c-include", "--c-libdir", "--c-lib", "--c-flag", "--asset", "--asset-mode":
            if i >= count {
                cli_fatal((kc_english() ? "{word} requires a nonempty value" : "{word}: нужно непустое значение"))
                return
            }
            value := kc_native_word(args, i)
            i += 1
            text := tr_text(value)
            if text.len == 0 {
                cli_fatal((kc_english() ? "{word} requires a nonempty value" : "{word}: нужно непустое значение"))
            }
            switch word {
            case "--c-include":
                cli_input(CliInputs.Include, value)
            case "--c-libdir":
                cli_input(CliInputs.LibDir, value)
            case "--c-lib":
                cli_input(CliInputs.Lib, value)
            case "--c-flag":
                cli_input(CliInputs.Flag, value)
            case "--asset":
                cli_input(CliInputs.Asset, value)
            case "--asset-mode":
                if text != "preload" && text != "embed" && text != "none" {
                    cli_fatal((kc_english() ? "--asset-mode expects preload, embed or none" : "--asset-mode: preload, embed или none"))
                }
                assets = value
            }
        case "--jobs", "-j":
            if i >= count {
                cli_fatal((kc_english() ? "--jobs expects a process count or auto" : "--jobs: число процессов или auto"))
                return
            }
            kc_cli_jobs(kc_native_word(args, i))
            i += 1
        case "--os", "--arch", "--cc":
            if i >= count {
                kc_cli_push(rest, raw)
                continue
            }
            value := kc_native_word(args, i)
            i += 1
            if word == "--os" {
                os = cli_platform(value, true, &word)
            } else if word == "--arch" {
                arch = cli_platform(value, false, &word)
            } else {
                cc = value
            }
        default:
            if word == "--debug" || word == "--dev" || word == "--asan" || word == "--tsan" {
                debug = true
            }
            kc_cli_push(rest, raw)
        }
    }
    system := os == 0 ? kc_cli_host(true) : os
    machine := arch == 0 ? cli_default_arch(system) : arch
    cli_asset_mode = assets
    kc_cli_target(system, machine, cc, os != 0, arch != 0, debug)
}

// The test runner and the language server spawn the same compiler. Forward
// each selected setting once, including the driver's resolved path.
fun cli_forward_list(command: int, kind: CliInputs, option: &string) {
    items := kc_cli_target_list(int(kind))
    flag := option.len != 0 ? tc_native_text(option) : 0
    for index in 0..kc_native_word(items, -1) {
        if flag != 0 {
            kc_cli_push(command, flag)
        }
        kc_cli_push(command, kc_native_word(items, index))
    }
}

export fun kc_forward_options(command, os, arch, cc: int) {
    kc_cli_push(command, tc_native_text("--os"))
    kc_cli_push(command, os)
    kc_cli_push(command, tc_native_text("--arch"))
    kc_cli_push(command, arch)
    if cc != 0 {
        kc_cli_push(command, tc_native_text("--cc"))
        kc_cli_push(command, cc)
    }
    cli_forward_list(command, CliInputs.Define, "")
    cli_forward_list(command, CliInputs.Include, "--c-include")
    cli_forward_list(command, CliInputs.LibDir, "--c-libdir")
    cli_forward_list(command, CliInputs.Lib, "--c-lib")
    cli_forward_list(command, CliInputs.Flag, "--c-flag")
}
