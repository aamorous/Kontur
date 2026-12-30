@safe extern fun kc_cli_usage(stderr: bool)

export fun kc_dispatch(args, os, arch, cc: int, keep: bool) -> int {
    count := kc_native_word(args, -1)
    if count < 2 {
        kc_cli_usage(true)
        return 2
    }
    cmd := driver_arg(args, 1)
    when build.os != "web" {
        switch cmd {
        case "build", "build-source":
            return cli_build(args, keep)
        case "run", "debug":
            return cli_run(args, cmd == "debug", keep)
        case "profile":
            return measure_run(args, keep)
        case "analyze":
            return analyze_source(args)
        case "test":
            return kc_test_cli(args, 2, os, arch, cc)
        case "verify":
            return kc_verify_cli(args)
        case "compare":
            return kc_compare_cli(args)
        case "ir":
            return kc_ir_cli(args)
        case "shader":
            return kc_shader_cli(args)
        case "audit":
            return kc_audit_cli(args)
        case "db":
            return cli_db(args, keep)
        case "migrate-returns":
            return kc_migrate_returns(args)
        }
    }
    switch cmd {
    case "c":
        kc_export_cli(args)
    case "fmt", "format":
        return kc_fmt_cli(args, 2)
    case "check":
        return kc_editor_check(args, 2)
    case "lsp":
        warn := false
        for i in 2..count {
            warn = warn || driver_arg(args, i) == "--warn-discarded-errors"
        }
        return cli_lsp(warn)
    case "bind":
        if count < 4 {
            cli_fatal((kc_english() ? "kontur bind \"header.h\" name, for example kontur bind \"SDL3/SDL.h\" sdl" : "kontur bind \"заголовок.h\" имя — например: kontur bind \"SDL3/SDL.h\" sdl"))
        }
        kc_ed_project(tc_native_text("."))
        kc_cli_write(kc_bind_header(kc_native_word(args, 2), kc_native_word(args, 3)), false)
    case "info":
        return cli_info(args, os, arch)
    case "self":
        return cli_self(args)
    case "jit":
        cli_fatal("direct MIR to LLVM is disabled. Use kontur run FILE.k.")
    case "help", "-h", "--help":
        kc_cli_usage(false)
    default:
        kc_cli_usage(true)
        return 2
    }
    return 0
}

