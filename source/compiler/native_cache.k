when build.os != "web" {
    @safe extern fun kc_snapshot_hash(path: int) -> int

    struct NativeUnit {
        base, source, object, prepared, identity: int
        cpp, preprocessed, verify, info: bool
    }

    fun cc_unmodified(unit: &NativeUnit) -> CliProcess {
        if unit.info {
            cli_write("kontur: cache bypass: {tr_text(unit.source)}\n", true)
        }
        command := kc_cli_args()
        cli_append(command, unit.base, 0)
        cli_word(command, "-x")
        cli_word(command, unit.cpp ? "c++" : unit.preprocessed ? "cpp-output" : "c")
        cli_word(command, "-c")
        kc_cli_push(command, unit.source)
        cli_word(command, "-o")
        kc_cli_push(command, unit.object)
        return cli_capture(command)
    }

    fun cc_snapshot(source, pre: int) -> bool {
        data, size: int
        unsafe {
            data = kc_cli_binary(source, addr(size))
        }
        if size <= 0 || data == 0 {
            return false
        }
        defer kc_cli_drop_binary(data)
        unsafe {
            return kc_cli_save(pre, ptr[u8](data), size)
        }
    }

    fun cc_preprocess(base, source, pre: int, cpp: bool) -> bool {
        command := kc_cli_args()
        cli_append(command, base, 0)
        cli_word(command, "-x")
        cli_word(command, cpp ? "c++" : "c")
        cli_word(command, "-E")
        // Preserve comments affecting diagnostics, e.g. fallthrough markers.
        cli_word(command, "-CC")
        kc_cli_push(command, source)
        cli_word(command, "-o")
        kc_cli_push(command, pre)
        run := cli_capture(command)
        return run.code == 0 && run.output.len == 0 && run.errors.len == 0
    }

    fun cc_precompiled(base, pre, object: int, cpp: bool) -> CliProcess {
        command := kc_cli_args()
        kc_cli_push(command, kc_native_word(base, 0))
        i := 1
        for i < kc_native_word(base, -1) {
            raw := kc_native_word(base, i)
            arg := tr_text(raw)
            i += 1
            if cc_preprocessor_option(&arg) {
                i += 1
                continue
            }
            if sh_starts(&arg, "-I") || sh_starts(&arg, "-D") || sh_starts(&arg, "-U") || sh_starts(&arg, "-F") {
                continue
            }
            kc_cli_push(command, raw)
        }
        cli_word(command, "-x")
        cli_word(command, cpp ? "c++-cpp-output" : "cpp-output")
        if object == 0 {
            // Cache hits still run LLVM and its verifier on the exact snapshot.
            cli_word(command, "-emit-llvm")
        }
        cli_word(command, "-c")
        kc_cli_push(command, pre)
        cli_word(command, "-o")
        if object == 0 {
            cli_word(command, kc_sp_host_windows() ? "NUL" : "/dev/null")
        } else {
            kc_cli_push(command, object)
        }
        return cli_capture(command)
    }

    fun cc_object_key(unit: &NativeUnit, hash: int) -> int {
        key := kc_ir_digest()
        kc_ir_hash_text(key, tc_native_text(unit.preprocessed ? "kontur-native-ir-unit-v1" : "kontur-native-object-v1"))
        kc_ir_hash_text(key, unit.identity)
        kc_ir_hash_text(key, kc_path_full(tc_native_text(".")))
        kc_ir_hash_text(key, hash)
        return kc_ir_finish(key)
    }

    // The private file is both the cache input and the actual compiler input.
    // A source edit during compilation cannot associate different bytes with
    // this key. Never reuse an unverified cache entry after a failed verifier.
    fun cc_cached(unit: &NativeUnit, root, work: int) -> CliProcess? {
        pre := unit.prepared
        if pre == 0 {
            pre = package_child(work, unit.cpp ? "source.ii" : "source.i")
            ready := unit.preprocessed ? cc_snapshot(unit.source, pre) : cc_preprocess(unit.base, unit.source, pre, unit.cpp)
            if !ready {
                return none
            }
        }
        hash := kc_snapshot_hash(pre)
        if hash == 0 {
            return none
        }
        key := cc_object_key(unit, hash)
        entry := package_child(root, "{tr_text(key)}.kobj")
        if cc_cache_transfer(entry, unit.object, key, false) {
            if unit.info {
                cli_write("kontur: cache hit: {tr_text(unit.source)}\n", true)
            }
            if unit.verify {
                return cc_precompiled(unit.base, pre, 0, unit.cpp)
            }
            return CliProcess{code: 0}
        }
        if unit.info {
            cli_write("kontur: cache miss: {tr_text(unit.source)}\n", true)
        }
        result: CliProcess
        if unit.preprocessed && unit.prepared != 0 && kc_sh_replace(tc_native_text("{tr_text(pre)}.o"), unit.object) {
            if unit.info {
                cli_write("kontur: compiled during preprocessing: {tr_text(unit.source)}\n", true)
            }
        } else {
            result = cc_precompiled(unit.base, pre, unit.object, unit.cpp)
        }
        if result.code != 0 {
            // A comment before #define may be interpreted differently with
            // -CC. The direct retry retains all mandatory verification flags.
            return none
        }
        part := package_child(work, "object.kobj")
        if cc_cache_transfer(unit.object, part, key, true) {
            _ = kc_sh_replace(part, entry)
        }
        return result
    }

    fun cc_native_object(unit: &NativeUnit) -> CliProcess {
        if unit.identity != 0 {
            root := package_child(kc_sh_fs(7, 0, 0), "native-v1")
            work := kc_cli_workdir(root)
            if work != 0 {
                defer kc_cli_remove_tree(work)
                if cached := cc_cached(unit, root, work) {
                    return cached
                }
            }
        }
        return cc_unmodified(unit)
    }
}
