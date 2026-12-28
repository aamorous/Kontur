when build.os != "web" {
    // Group large scalar programs into a single sequential file. Readers
    // hold one immutable buffer and decode the requested records lazily.
    const pack_limit = 64 * 1024 * 1024
    const pack_prefix = 72

    struct CachePack {
        path, file, work, tmp, writer, written: int
        entries: map[string, CachePart]
    }

    ir_pack: CachePack

    fun cache_pack_index(bytes: &string, base: int) -> bool {
        if !kf_prefix(bytes, 0, "KIP1\n") {
            return false
        }
        at := 5
        for at < bytes.len {
            if bytes.len - at < pack_prefix {
                return false
            }
            for i in 0..64 {
                c := bytes[at + i]
                if !digit(c) && (c < 'a' || c > 'f') {
                    return false
                }
            }
            length := 0
            for i in 64..pack_prefix {
                c := bytes[at + i]
                if !digit(c) {
                    return false
                }
                length = length * 10 + int(c) - 48
            }
            name := &bytes[at..at + 64]
            at += pack_prefix
            if length < 84 || length > record_limit || length > bytes.len - at || ir_pack.entries.has(name) {
                return false
            }
            ir_pack.entries[name.clone()] = CachePart{data: base + at, size: length}
            at += length
        }
        return at > 5
    }

    fun cache_pack_open(key: int) {
        ir_pack.path = cache_record_path("packs", key)
        file := cache_open_text(ir_pack.path, pack_limit)
        if file == 0 {
            return
        }
        data := sh_read(file, 6, 0)
        unsafe {
            if cache_pack_index(string(ptr[u8](data)), data) {
                ir_pack.file = file
                return
            }
        }
        ir_pack.entries.clear()
        kc_drop_input(file)
    }

    fun cache_pack_begin() {
        if ir_pack.path == 0 || ir_pack.file != 0 {
            return
        }
        count := 0
        for i in 0..cp_count(CpTable.Procedures) {
            if hir_callable(cp_item(CpTable.Procedures, i)) {
                count += 1
                if count >= 256 {
                    break
                }
            }
        }
        if count < 256 {
            return
        }
        ir_pack.work = kc_cli_workdir(kc_path_parent(ir_pack.path))
        if ir_pack.work != 0 {
            ir_pack.tmp = package_child(ir_pack.work, "pending")
            ir_pack.writer = kc_stream_open(ir_pack.tmp, true)
            if ir_pack.writer != 0 && stream_text(ir_pack.writer, "KIP1\n") {
                ir_pack.written = 5
            }
        }
    }

    fun cache_pack_write(key: int, header: &string, record: &CacheRecord) -> bool {
        if ir_pack.writer == 0 || ir_pack.written == 0 {
            return false
        }
        size := header.len
        for i in 0..5 {
            size += record.parts[i].size
        }
        if ir_pack.written + pack_prefix + size > pack_limit {
            return false
        }
        // Exactly eight decimal digits, including any leading zeroes.
        digits := "{100000000 + size}"
        prefix := "{tr_text(key)}{digits[1..]}"
        if prefix.len != pack_prefix || !stream_text(ir_pack.writer, &prefix) ||
        !cache_write_record(ir_pack.writer, header, record, 5) {
            ir_pack.written = 0
            return false
        }
        ir_pack.written += pack_prefix + size
        return true
    }

    fun cache_pack_close() {
        if ir_pack.writer != 0 {
            if !kc_stream_close(ir_pack.writer) || ir_pack.written <= 5 || !kc_sh_replace(ir_pack.tmp, ir_pack.path) {
                kc_sh_fs(11, ir_pack.tmp, 0)
            }
        }
        if ir_pack.work != 0 {
            kc_cli_rmdir(ir_pack.work)
        }
        if ir_pack.file != 0 {
            kc_drop_input(ir_pack.file)
        }
        ir_pack = {}
    }
}
