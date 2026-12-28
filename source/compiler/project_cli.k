when build.os != "web" {
    @safe extern fun kc_cli_project_kind(path: int) -> int

    @safe extern fun kc_cli_overlay(path, copy: int)

    // Once a hook has prepared its package, inspecting or testing it must
    // stay in the compiler instead of recursively running the hook.
    fun project_prepared(args, dir: int, inspecting: bool) -> bool {
        prepared := kc_path_environment(tc_native_text("KONTUR_GENERATED_FOR"))
        if prepared == 0 || tr_text(prepared).len == 0 || !path_same(kc_path_full(prepared), kc_path_full(dir)) {
            return false
        }
        if inspecting {
            return true
        }
        if driver_arg(args, 1) == "build" {
            for i in 3..kc_native_word(args, -1) {
                word := driver_arg(args, i)
                if word == "--" {
                    break
                }
                if word == "--tests" {
                    return true
                }
            }
        }
        return false
    }

    fun project_route(args: int) -> bool {
        count := kc_native_word(args, -1)
        if count < 2 {
            return false
        }
        verb := driver_arg(args, 1)
        if verb == "setup" || verb == "init" || verb == "pack" || verb == "unpack" || verb == "project-tool" || tr_text(kc_cli_base(kc_native_word(args, 0))) == "tcc" {
            return true
        }
        if verb == "self" {
            return (count == 3 && driver_arg(args, 2) == "install") || (count >= 3 && driver_arg(args, 2) == "engine")
        }
        inspecting := verb == "check" || verb == "ir" || verb == "c" || verb == "test" || verb == "analyze" || verb == "profile"
        if !inspecting && verb != "build" && verb != "run" {
            return false
        }
        if verb == "build" && count > 2 && driver_arg(args, 2) == "--all" {
            return true
        }
        dir := count > 2 && !sh_starts(driver_arg(args, 2), "-") ? kc_native_word(args, 2) : tc_native_text(".")
        if project_prepared(args, dir, inspecting) {
            return false
        }
        if kc_cli_project_kind(dir) != 2 {
            return kc_scope_game_call(dir)
        }
        if !inspecting && (kc_cli_project_kind(package_child(dir, "project.manifest")) == 1 ||
            kc_cli_project_kind(package_child(dir, "build.k")) == 1) {
            return true
        }
        entry := package_child(dir, "main.k")
        if kc_path_kind(entry) != 1 {
            return kc_scope_game_call(package_child(dir, "scripts/main.k"))
        }
        if kc_scope_game_call(entry) {
            return true
        }
        // A server next to the main application has separate build outputs.
        if !inspecting {
            folder := kc_path_full(dir)
            parent := kc_path_parent(folder)
            if !path_same(folder, parent) && tr_text(kc_cli_base(folder)) != "scripts" {
                main_file := package_child(parent, "main.k")
                return kc_scope_game_call(kc_path_kind(main_file) == 1 ? main_file : package_child(parent, "scripts/main.k"))
            }
        }
        return false
    }

    fun project_overlays() {
        owner := kc_path_environment(tc_native_text("KONTUR_PROJECT_ROOT"))
        stage := kc_path_environment(tc_native_text("KONTUR_PROJECT_PREPARE"))
        if tr_text(owner).len == 0 || tr_text(stage).len == 0 {
            return
        }
        index := package_child(stage, "overlays.txt")
        if kc_path_kind(index) != 1 {
            return
        }
        names := cli_text(index)
        if names.error != 0 || names.nul {
            cli_fatal("invalid overlay index {tr_text(index)}")
        }
        entries := sh_lines(tr_text(names.data))
        for name in &entries {
            if name.len == 0 {
                continue
            }
            if name[0] == '/' || kb_contains(name, ":") || kb_contains(name, "\\") || kb_contains(name, "..") {
                cli_fatal("invalid overlay path in {tr_text(index)}")
            }
            kc_cli_overlay(kc_path_full(package_child(owner, name)), package_child(stage, name))
        }
    }

    export fun kc_cli_project(args: int) -> bool {
        if project_route(args) {
            return true
        }
        project_overlays()
        return false
    }
}
