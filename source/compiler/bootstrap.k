when build.os != "web" {
    @safe extern fun kc_cache_file(path: int) -> int

    @safe extern fun kc_cli_chdir(path: int) -> bool

    // A boot executable can sit next to a different checkout from the one
    // selected for an installed compiler. Prefer its own source when present.
    fun bootstrap_root() -> int {
        folder := kc_path_parent(kc_sh_fs(6, 0, 0))
        if kc_path_kind(package_child(folder, "kontur.c")) == 1 {
            return kc_path_full(folder)
        }
        source := kc_path_parent(kc_path_full(kc_self_origin()))
        if kc_path_kind(package_child(source, "kontur.c")) == 1 {
            return source
        }
        return kc_self_root()
    }

    // The compiler seed and the hosted compiler are portable C. This choice
    // concerns only self-hosting, never the driver for native applications.
    fun bootstrap_driver() -> int {
        clang := cc_host_clang()
        if clang != 0 {
            return clang
        }
        for name in & {"gcc", "cc"} {
            command := tc_native_text(name)
            if kc_host_program(command, false) {
                return command
            }
        }
        cli_fatal("install GCC or Clang to build the hosted Kontur compiler")
        return 0
    }

    fun bootstrap_stage(root, hosted: int) -> int {
        cli_write("kontur: building the hosted compiler once\n", true)
        command := kc_cli_args()
        kc_cli_push(command, kc_sh_fs(6, 0, 0))
        cli_word(command, "self")
        cli_word(command, "build")
        cli_word(command, "--cc")
        kc_cli_push(command, bootstrap_driver())
        cli_word(command, "-o")
        kc_cli_push(command, hosted)
        cli_word(command, "--check")
        caller := kc_path_full(tc_native_text("."))
        if !kc_cli_chdir(root) {
            cli_fatal("kontur: cannot enter bootstrap source directory")
        }
        // LSP frames, JSON diagnostics and generated source own stdout.
        result := cli_capture(command)
        if !kc_cli_chdir(caller) {
            cli_fatal("kontur: cannot restore caller directory")
        }
        cli_write(&result.errors, true)
        cli_write(&result.output, true)
        return result.code
    }

    export fun kc_bootstrap(actual, args: int) -> int {
        if driver_arg(args, 1) == "self" {
            sub := kc_native_word(args, -1) >= 3 ? driver_arg(args, 2) : ""
            if sub != "engine" && sub != "install" {
                return -1
            }
        }
        root := bootstrap_root()
        kc_cli_environment(tc_native_text("KONTUR_ROOT"), root)
        hash := kc_cache_file(package_child(root, "kontur.c"))
        if hash == 0 {
            cli_fatal("kontur: cannot identify bootstrap source")
        }
        dir := package_child(kc_sh_fs(7, 0, 0), "kontur-bootstrap")
        kc_sh_fs(8, dir, 0)
        suffix := kc_sp_host_windows() ? ".exe" : ".host"
        hosted := package_child(kc_path_full(dir), "{tr_text(hash)}{suffix}")
        if kc_path_kind(hosted) != 1 {
            code := bootstrap_stage(root, hosted)
            if code != 0 {
                return code
            }
        }
        // Pass the original argument vector, including target options that
        // were already consumed when dispatching the bootstrap command.
        command := kc_cli_args()
        defer kc_cli_release(command)
        kc_cli_push(command, hosted)
        cli_append(command, actual, 1)
        return kc_cli_here(command)
    }
}

