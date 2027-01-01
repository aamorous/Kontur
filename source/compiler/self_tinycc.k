when build.os != "web" {
    // Cache only the source archive. The build always consumes a verified,
    // private copy, including when the caller supplies the archive offline.
    fun self_tcc_archive(work: int) -> bool {
        revision := "f830a1697e159056b75de40a60464bc43ee670a3"
        digest := tc_native_text("7e7bffb841e3753d9f90bdb07bfcbaca88373dcfc85f4e49205ce9add942ebb2")
        folder := package_child(kc_sh_fs(7, 0, 0), "tinycc")
        cache := package_child(folder, "{revision}.tar.gz")
        archive := package_child(work, "tinycc.tar.gz")
        offline := cli_env("KONTUR_TCC_ARCHIVE")
        file := offline.len > 0 ? tc_native_text(&offline) : cache
        download := offline.len == 0 && !packed_matches(cache, digest)
        if download {
            cli_write("kontur: downloading TinyCC sources ({revision})\n", true)
            fetch := cli_capture(host_args({"curl", "-q", "--fail", "--location", "--silent", "--show-error",
                "--proto", "=https", "--proto-redir", "=https", "--max-filesize", "8388608", "--max-time", "120",
                "--output", tr_text(archive), "https://codeload.github.com/TinyCC/tinycc/tar.gz/{revision}"}))
            if fetch.code != 0 {
                cli_write("kontur: TinyCC download failed. Set KONTUR_TCC_ARCHIVE for offline use.\n{fetch.errors}", true)
                return false
            }
        } else if kc_path_kind(file) != 1 || kc_info_size(file) > 8388608 || !cc_snapshot(file, archive) {
            cli_write("kontur: cannot read TinyCC archive {tr_text(file)}\n", true)
            return false
        }
        if !packed_matches(archive, digest) {
            cli_write("kontur: TinyCC archive SHA-256 mismatch\n", true)
            return false
        }
        if download {
            pending := kc_cli_workdir(folder)
            if pending != 0 {
                path := package_child(pending, "sources.tar.gz")
                if cc_snapshot(archive, path) {
                    kc_sh_replace(path, cache)
                }
                kc_cli_remove_tree(pending)
            }
        }
        return true
    }

    fun self_tcc_step(words: &list[string]) -> bool {
        result := cli_capture(host_args(words))
        if result.code == 0 {
            return true
        }
        cli_write("kontur: TinyCC {words[0]} failed\n{result.errors}{result.output}", true)
        return false
    }

    fun self_tcc_prepare(work, cc: int) -> bool {
        if !self_tcc_archive(work) {
            return false
        }
        source := package_child(work, "tinycc")
        kc_sh_fs(8, source, 0)
        caller := kc_path_full(tc_native_text("."))
        if !kc_cli_chdir(source) {
            cli_write("kontur: cannot enter TinyCC build directory\n", true)
            return false
        }
        cli_write("kontur: building TinyCC for Linux x86-64\n", true)
        built := self_tcc_step({"tar", "-xzf", "../tinycc.tar.gz", "--strip-components=1", "--no-same-owner"}) &&
        self_tcc_step({"./configure", "--prefix=/usr", "--cc={tr_text(cc)}",
            "--extra-cflags=-Os -ffunction-sections -fdata-sections"}) &&
        self_tcc_step({"make", "-j{kc_cp_jobs()}", "libtcc.a", "libtcc1.a"})
        if !kc_cli_chdir(caller) {
            cli_fatal("kontur: cannot restore caller directory")
        }
        if !built {
            return false
        }
        // Only data that libtcc looks up by name at link/compile time.
        // The compiler itself is linked statically, never unpacked or run.
        header := "#include \"tinycc/libtcc.h\"\nstatic const struct {{ const char *name, *data; size_t size; }} kt_files[] = {{\n".clone()
        for name in & {"libtcc1.a", "include/float.h", "include/stdalign.h", "include/stdarg.h", "include/stdatomic.h",
            "include/stdbool.h", "include/stddef.h", "include/stdnoreturn.h", "include/tccdefs.h", "include/tgmath.h", "include/varargs.h"} {
            data := asset_bytes(package_child(source, name))
            header.push("{{\"{name}\",\n\"")
            for i in 0..data.len {
                if i > 0 && i % 32 == 0 {
                    header.push("\"\n\"")
                }
                cp_octal(*header, int(data[i]))
            }
            header.push("\", {data.len}}},\n")
        }
        header.push("}};\n")
        return cli_save(package_child(work, "kontur_tcc.h"), &header)
    }
}
