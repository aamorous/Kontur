when build.os != "web" {
    // Compare all bytes and require EOF. Never accept a prefix ending at
    // an unexpected NUL in a damaged generated compilation unit.
    fun cache_matches(path, code: int) -> bool {
        input := kc_stream_open(path, false)
        if input == 0 {
            return false
        }
        defer {
            _ = kc_stream_close(input)
        }
        size := kc_cv_text_size(code)
        chunk: u8[32768]
        at := 0
        unsafe {
            for at < size {
                length := size - at < chunk.len ? size - at : chunk.len
                if kc_stream_read(input, addr(chunk[0]), length) != length ||
                !kc_eb_same_text(code + at, length, addr(chunk[0]), length) {
                    return false
                }
                at += length
            }
            return kc_stream_read(input, addr(chunk[0]), 1) == 0
        }
    }

    // A private directory on the destination filesystem keeps another build
    // or an abandoned pending file from interfering with publication.
    fun cache_publish(path, code: int) -> bool {
        work := kc_cli_workdir(kc_path_parent(path))
        if work == 0 {
            return false
        }
        defer kc_cli_rmdir(work)
        tmp := package_child(work, "pending")
        if kc_sh_fs(9, tmp, code) != 0 && kc_sh_replace(tmp, path) {
            return true
        }
        kc_sh_fs(11, tmp, 0)
        return false
    }

    fun cache_cpp_source(text: int) -> int {
        if kc_sh_fs(14, 0, 0) != 0 {
            hash := kc_ir_digest()
            kc_ir_hash_text(hash, tc_native_text("kontur-cpp-bridge-v1"))
            kc_ir_hash_text(hash, text)
            root := package_child(kc_sh_fs(7, 0, 0), "cpp-v1")
            kc_sh_fs(8, root, 0)
            path := package_child(root, "{tr_text(kc_ir_finish(hash))}.cpp")
            if cache_matches(path, text) || cache_publish(path, text) {
                return path
            }
        }
        work := kc_cli_workdir(kc_cli_tmp())
        if work == 0 {
            return 0
        }
        path := package_child(work, "bridge.cpp")
        kc_cli_temporary(work, true)
        kc_cli_temporary(path, false)
        return kc_sh_fs(9, path, text) != 0 ? path : 0
    }

    fun cache_c_source(dir, code: int, part: bool, created: *bool) -> int {
        hash := kc_ir_digest()
        kc_ir_hash_text(hash, code)
        suffix := part ? ".i" : ".c"
        path := package_child(dir, "{tr_text(kc_ir_finish(hash))}{suffix}")
        created = kc_path_kind(path) == 0
        if (!created && cache_matches(path, code)) || cache_publish(path, code) {
            return path
        }
        return 0
    }
}
