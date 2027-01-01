when build.os != "web" {
    @safe extern fun kc_self_language_only() -> bool

    @safe extern fun kc_self_normalize(text: int) -> int

    struct SelfBuild {
        source, output, work, unit, stage: int
        debug, check, language_only, minimal, with_web, with_tcc: bool
    }

    fun self_foreign() -> bool =
    tc_text(13, 0) != tr_text(kc_cli_host(true)) || tc_text(14, 0) != tr_text(kc_cli_host(false))

    fun self_build_options(root, args, first: int) -> SelfBuild {
        plan := SelfBuild{source: package_child(root, "kontur.c"), language_only: kc_self_language_only()}
        count := kc_native_word(args, -1)
        i := first
        for i < count {
            arg := driver_arg(args, i)
            if arg == "--debug" {
                plan.debug = true
            } else if arg == "--with-web" {
                plan.with_web = true
            } else if arg == "--with-tcc" {
                plan.with_tcc = true
            } else if arg == "--minimal" {
                plan.minimal = true
                plan.language_only = true
                plan.check = true
            } else if arg == "--check" {
                plan.check = true
            } else if arg == "-o" && plan.output == 0 && i + 1 < count && !sh_starts(driver_arg(args, i + 1), "--") {
                i += 1
                plan.output = kc_native_word(args, i)
            } else {
                cli_fatal((kc_english() ? "kontur self build [--minimal [--with-tcc] | --with-web] [--check] [--debug] [-o program]" : "kontur self build [--minimal [--with-tcc] | --with-web] [--check] [--debug] [-o программа]"))
            }
            i += 1
        }
        if plan.with_web && plan.language_only {
            cli_fatal((kc_english() ? "kontur self build: --with-web requires the full build" : "kontur self build: --with-web требует полную сборку"))
        }
        if self_foreign() {
            cli_fatal((kc_english() ? "kontur self build: select the host platform" : "kontur self build: укажите платформу текущей машины"))
        }
        if plan.with_tcc && (!plan.minimal || tc_text(13, 0) != "linux" || tc_text(14, 0) != "amd64") {
            cli_fatal("kontur self build: --with-tcc requires --minimal on Linux x86-64")
        }
        if plan.output == 0 {
            plan.output = package_child(root, plan.minimal ? "kontur-mini" : "kontur")
        }
        name := tr_text(plan.output)
        if name.len == 0 {
            cli_fatal((kc_english() ? "kontur self build: empty program name" : "kontur self build: пустое имя программы"))
        }
        if kc_path_kind(plan.output) == 2 || path_suffix(&name, ".c") || path_suffix(&name, ".k") ||
        path_same(kc_path_full(plan.output), kc_path_full(plan.source)) {
            cli_fatal((kc_english() ? "kontur self build: invalid output file {name}" : "kontur self build: неверный выходной файл {name}"))
        }
        if kc_sp_host_windows() && !path_suffix(&name, ".exe") {
            plan.output = tc_native_text("{name}.exe")
        }
        return plan
    }

    // Asking a bootstrap executable to run "pack" would first build the
    // entire hosted compiler, including the engine. Use the system XZ
    // encoder when available for a direct TinyCC bootstrap.
    fun self_mini_header(plan: &SelfBuild) -> int {
        direct := plan.with_tcc && (kc_self_bootstrap() || kc_self_language_only()) && kc_host_program(tc_native_text("xz"), false)
        if !direct && kc_self_language_only() {
            return kc_self_files(plan.source)
        }
        library := self_library(plan.source, false)
        path := package_child(plan.work, "library")
        if !cli_save(path, &library) {
            cli_fatal((kc_english() ? "kontur self build --minimal: cannot save library" : "kontur self build --minimal: не сохранить библиотеку"))
        }
        file := tr_text(path)
        compressed := "{file}.xz"
        if direct {
            host_run("xz", {"xz", "--threads=1", "--check=crc32", "-6", "--keep", "--", file.clone()})
        } else {
            host_run("kontur pack", {tr_text(kc_sh_fs(6, 0, 0)), "pack", file.clone(), "-o", compressed.clone()})
        }
        packed := asset_bytes(tc_native_text(&compressed))
        if packed.len == 0 || packed.len >= library.len {
            return kc_self_files(plan.source)
        }
        out := "#define K_LIBRARY_SIZE {library.len}\nstatic const unsigned char SELF_XZ[] =\n"
        for i in 0..packed.len {
            if i % 32 == 0 {
                out.push("\t\"")
            }
            cp_octal(*out, int(packed[i]))
            if i % 32 == 31 || i + 1 == packed.len {
                out.push("\"\n")
            }
        }
        out.push("\t\"\";\n")
        return tc_native_text(&out)
    }

    // LTO can drop host-only CLI paths across the C and Kontur units.
    // Probe a real link: a present ld.lld may not accept this Clang's bitcode.
    fun self_mini_lto(work: int, driver: &string) -> bool {
        if tc_text(13, 0) != "linux" || self_foreign() || !kb_contains(driver, "clang") {
            return false
        }
        path := package_child(work, "probe.c")
        if !cli_save(path, "int main(void) {{ return 0; }}\n") {
            return false
        }
        return host_probe({driver.clone(), "-flto=full", "-fuse-ld=lld", "-Wl,--icf=safe",
            tr_text(path), "-o", tr_text(package_child(work, "probe"))})
    }

    fun self_build_stage(plan: &SelfBuild, code: int) -> bool {
        cc := plan.with_tcc && cc_explicit() == 0 && cli_env("CC").len == 0 ? bootstrap_driver() : cc_driver()
        cmd := kc_native_words(cc)
        defer kc_cli_release(cmd)
        if kc_native_word(cmd, -1) == 0 {
            return false
        }
        driver := tr_text(kc_cli_base(kc_native_word(cmd, 0)))
        if plan.minimal && !plan.debug && kc_native_word(cmd, -1) == 1 && self_mini_lto(plan.work, tr_text(kc_native_word(cmd, 0))) {
            cli_words(cmd, "-flto=full -fuse-ld=lld -Wl,--icf=safe")
        }
        cli_word(cmd, "-std=c99")
        size_flag := kb_contains(&driver, "clang") ? "-Oz" : "-Os"
        cli_word(cmd, plan.debug ? "-O0" : plan.minimal ? size_flag : "-O2")
        if plan.minimal {
            header := package_child(plan.work, "kontur_files.h")
            if kc_sh_fs(9, header, self_mini_header(plan)) == 0 {
                return false
            }
            cli_word(cmd, "-I")
            kc_cli_push(cmd, plan.work)
            cli_word(cmd, "-DK_FILES=\"kontur_files.h\"")
            if !plan.debug {
                cli_word(cmd, "-ffunction-sections")
                cli_word(cmd, "-fdata-sections")
                if tc_text(13, 0) == "linux" {
                    cli_word(cmd, "-fno-unwind-tables")
                    cli_word(cmd, "-fno-asynchronous-unwind-tables")
                }
                if tc_text(13, 0) == "macos" {
                    cli_word(cmd, "-Wl,-dead_strip")
                } else {
                    cli_word(cmd, "-Wl,--gc-sections")
                    cli_word(cmd, "-s")
                }
            }
        }
        if plan.with_web {
            web_embed(kc_path_parent(plan.source), plan.work)
            cli_word(cmd, "-DKONTUR_WEB_ARCHIVE")
        }
        if plan.with_tcc {
            if !self_tcc_prepare(plan.work, cc) {
                return false
            }
            cli_words(cmd, "-DKONTUR_EMBED_TCC -Wl,-z,relro,-z,now,-z,noexecstack")
        }
        cli_word(cmd, "-fwrapv")
        cli_word(cmd, "-fno-strict-aliasing")
        if kb_contains(&driver, "clang") {
            cli_word(cmd, "-Wno-parentheses-equality")
        }
        if !kc_sp_host_windows() {
            cli_word(cmd, "-pthread")
        }
        cli_word(cmd, "-DKONTUR_SELF_HOSTED")
        if plan.language_only {
            cli_word(cmd, "-DKONTUR_LANGUAGE_ONLY")
        } else {
            cli_word(cmd, "-I")
            kc_cli_push(cmd, plan.work)
        }
        kc_cli_push(cmd, plan.source)
        kc_cli_push(cmd, plan.unit)
        if plan.with_tcc {
            kc_cli_push(cmd, package_child(plan.work, "tinycc/libtcc.a"))
            cli_word(cmd, "-ldl")
        }
        cli_words(cmd, !plan.language_only && kc_sp_host_windows() ? "-lm -lbcrypt" : "-lm")
        cli_word(cmd, "-o")
        kc_cli_push(cmd, plan.stage)
        return kc_sh_fs(9, plan.unit, code) != 0 && kc_cli_here(cmd) == 0 && kc_path_kind(plan.stage) == 1
    }

    fun self_reproduce(plan: &SelfBuild, code, project: int) -> bool {
        command := kc_cli_args()
        kc_cli_push(command, plan.stage)
        cli_word(command, "self")
        cli_word(command, "c")
        if plan.debug {
            cli_word(command, "--debug")
        }
        cli_append(command, kc_cli_target_list(int(CliInputs.Define)), 0)
        next := self_capture(command)
        if next == 0 || !kc_bf_text_equal(code, next) {
            cli_write((kc_english() ? "kontur self build: recompilation did not reproduce the generated C\n" : "kontur self build: повторная компиляция не воспроизвела C\n"), true)
            return false
        }
        if !plan.language_only {
            other := self_project_c(plan.stage, plan.work)
            if other == 0 || !kc_bf_text_equal(project, other) {
                cli_write("kontur self build: project builder fixed point mismatch\n", true)
                return false
            }
        }
        return true
    }

    fun self_prepare_project(plan: &SelfBuild, input: int) -> int {
        unsafe {
            if !self_project_sources(plan.work, string(ptr[u8](kc_self_normalize(input)))) {
                return 0
            }
        }
        project := self_project_c(kc_sh_fs(6, 0, 0), plan.work)
        if project == 0 || kc_sh_fs(9, package_child(plan.work, "kontur-project.c"), project) == 0 {
            return 0
        }
        return project
    }

    export fun kc_self_build(root, args, first: int) -> int {
        plan := self_build_options(root, args, first)
        input := self_input(plan.source)
        code := self_generate(input, plan.source)
        plan.work = kc_cli_workdir(kc_path_full(kc_path_parent(plan.output)))
        if plan.work == 0 {
            cli_fatal((kc_english() ? "kontur self build: cannot create a working directory next to {tr_text(plan.output)}" : "kontur self build: нет рабочей папки рядом с {tr_text(plan.output)}"))
        }
        defer kc_cli_remove_tree(plan.work)
        plan.unit = package_child(plan.work, "compiler.c")
        plan.stage = package_child(plan.work, kc_sp_host_windows() ? "stage.exe" : "stage")
        project := 0
        if !plan.language_only {
            project = self_prepare_project(&plan, input)
            if project == 0 {
                cli_write("kontur self build: cannot compile the embedded project builder\n", true)
                return 1
            }
        }
        if !self_build_stage(&plan, code) || (plan.check && !self_reproduce(&plan, code, project)) ||
        !kc_sh_replace(plan.stage, plan.output) {
            cli_write((kc_english() ? "kontur self build: cannot build {tr_text(plan.output)}\n" : "kontur self build: не удалось собрать {tr_text(plan.output)}\n"), true)
            return 1
        }
        suffix := plan.check ? (kc_english() ? ": self c matches" : ": self c совпадает") : ""
        cli_write("{tr_text(plan.output)}{suffix}\n")
        return 0
    }
}
