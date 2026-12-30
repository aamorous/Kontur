when build.os != "web" {
    fun host_args(words: &list[string]) -> int {
        args := kc_cli_args()
        for word in &words {
            kc_cli_push(args, tc_native_text(word))
        }
        return args
    }

    fun host_probe(words: &list[string]) -> bool = cli_capture(host_args(words)).code == 0

    fun host_run(title: &string, words: &list[string], save: &string = "") {
        result := cli_capture(host_args(words))
        if result.code != 0 {
            command := cg_join(words, " ")
            cli_fatal((kc_english() ? "{title} failed ({command}):\n{result.output}{result.errors}" : "{title} не вышло ({command}):\n{result.output}{result.errors}"))
        }
        if save.len != 0 {
            if result.output.len == 0 || !cli_save(tc_native_text(save), &result.output) {
                cli_fatal((kc_english() ? "{title}: cannot save {save}" : "{title}: не сохранить {save}"))
            }
        }
    }

    // Work in a fresh, private checkout. An optional XCC_DIR supplies only
    // Git objects, never local changes, hooks or stale build products.
    fun web_toolchain(work, here: &string) {
        revision := "631e318432aeaaf72d6d2dfc93085766934314a2"
        origin := "https://github.com/tyfkda/xcc.git"
        env := kc_path_environment(tc_native_text("XCC_DIR"))
        source := origin.clone()
        if tr_text(env).len != 0 {
            path := kc_path_full(env)
            source = tr_text(path).clone()
            if kc_path_kind(path) == 0 {
                host_run("git clone xcc", {"git", "clone", "-q", "--", origin.clone(), source.clone()})
            }
            if kc_path_kind(package_child(path, ".git")) == 0 ||
            !host_probe({"git", "-C", source.clone(), "cat-file", "-e", "{revision}^{{commit}}"}) {
                cli_fatal((kc_english() ? "kontur self web: set XCC_DIR to an XCC checkout containing revision {revision}" : "kontur self web: XCC_DIR должен указывать на копию XCC с ревизией {revision}"))
            }
        }
        host_run("git clone xcc", {"git", "clone", "-q", "--no-checkout", "--no-hardlinks", "--", source, work.clone()})
        host_run("git checkout xcc", {"git", "-C", work.clone(), "checkout", "-q", "--detach", revision.clone()})
        for name in & {"xcc-mvp-table.patch", "xcc-callbacks.patch", "xcc-inline.patch", "xcc-return.patch"} {
            host_run(name, {"git", "-C", work.clone(), "apply", "{here}/{name}"})
        }
        host_run("make wcc", {"make", "-j{kc_cp_jobs()}", "-C", work.clone(), "wcc"})
        host_run("make wcc libraries", {"make", "-C", "{work}/libsrc", "CC=../wcc", "AR=llvm-ar", "wcc-libs"})
    }

    fun web_cc_module(work: int) -> int {
        compact := package_child(work, "cc.compact.wasm")
        return kc_path_kind(compact) == 1 ? compact : package_child(work, "cc.wasm")
    }

    fun web_compiler(directory, assets, source_file, compiler: int) -> int {
        work := tr_text(directory)
        here := tr_text(assets)
        source := tr_text(source_file)
        web_toolchain(&work, &here)
        // Only the compiler instances have the bounded small-allocation cache.
        heap := "{work}/kontur_heap.o"
        host_run("wcc compiler_heap.c", {"{work}/wcc", "-I{work}", "-c", "{here}/compiler_heap.c", "-o", heap.clone()})
        host_run("make wcc-gen2", {"make", "-B", "-C", work.clone(), "HOST_TARGET=wcc", "HOST_WCC=./wcc kontur_heap.o",
            "CC=./wcc", "WCC_TARGET=", "wcc-self-hosting"})

        // The bootstrap uses host-sized pointers. Translate for the wasm32
        // ABI. The compiler itself can use WASI libc with whole-program LTO.
        // Users' C programs always use the pinned WCC and its matching libc.
        header := "{work}/kontur_files.h"
        module := "{work}/kontur_web.c"
        target: string = "{work}/kontur.wasm"
        if kc_sh_fs(9, tc_native_text(&header), self_files_header(source_file, true)) == 0 {
            cli_fatal("kontur self web: {header}")
        }
        host_run("kontur self c", {tr_text(compiler), "self", "c", "--os", "web", "--arch", "wasm32"}, &module)
        backend := tr_text(kc_path_environment(tc_native_text("KONTUR_WEB_CC")))
        if backend == "zig" {
            host_run("zig cc kontur.c", {"zig", "cc", "-target", "wasm32-wasi", "-std=gnu11", "-Oz", "-flto=full", "-g0",
                "-fwrapv", "-fno-strict-aliasing", "-mbulk-memory", "-msign-ext", "-mnontrapping-fptoint",
                "-Wno-parentheses-equality", "-Wl,-z,stack-size=4194304", "-DK_FILES=\"{header}\"", "-o", target.clone(),
                source.clone(), module.clone()})
        } else if backend.len == 0 || backend == "wcc" {
            host_run("wcc kontur.c", {"{work}/wcc", "--stack-size=4194304", "-DK_FILES=\"{header}\"", "-o", target.clone(),
                source.clone(), module.clone(), heap.clone()})
        } else {
            cli_fatal("kontur self web: KONTUR_WEB_CC = wcc | zig")
        }
        if host_probe({"wasm-opt", "--version"}) {
            compact := "{work}/kontur.compact.wasm"
            host_run("wasm-opt", {"wasm-opt", "--enable-bulk-memory", "--enable-sign-ext", "--enable-nontrapping-float-to-int", "-Oz", "--strip-debug",
                target.clone(), "-o", compact.clone()})
            host_run("wasm-opt cc.wasm", {"wasm-opt", "--enable-bulk-memory", "--enable-sign-ext", "-Oz", "--strip-debug",
                "{work}/cc.wasm", "-o", "{work}/cc.compact.wasm"})
            target = compact
        }
        if host_probe({"wasm-validate", "--version"}) {
            host_run("validate kontur.wasm", {"wasm-validate", target.clone()})
            host_run("validate cc.wasm", {"wasm-validate", tr_text(web_cc_module(directory))})
        }
        return tc_native_text(&target)
    }
}
