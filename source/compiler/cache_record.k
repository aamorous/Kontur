when build.os != "web" {
    // One non-owning byte range in a bounded file or a live emitter buffer.
    // Only validated text copied into the compiler arena escapes the reader.
    struct CachePart {
        data, size: int
    }

    struct CacheRecord {
        parts: CachePart[5]
    }

    enum CacheLayout {
        Scalar,
        Region,
        Fragment,
    }

    fun cache_tag(layout: CacheLayout) -> string =
    layout == CacheLayout.Fragment ? "KCF1" : layout == CacheLayout.Region ? "KRG1" : "KIR1"

    const cache_part_limit = 2 * 1024 * 1024
    const fragment_limit = 8 * 1024 * 1024
    const plan_limit = 2 * cache_part_limit + 128
    const record_limit = 5 * cache_part_limit + 144

    fun cache_open_text(path, limit: int) -> int {
        input := kc_read_bounded(path, limit)
        if input != 0 && kc_cv_text_size(sh_read(input, 6, 0)) != sh_read(input, 6, 1) {
            kc_drop_input(input)
            return 0
        }
        return input
    }

    fun cache_bytes(input: int) -> CachePart =
    CachePart{data: sh_read(input, 6, 0), size: sh_read(input, 6, 1)}

    fun cache_copy(part: CachePart) -> int {
        unsafe {
            return kc_sh_store(ptr[u8](part.data), part.size)
        }
    }

    fun cache_digest(key: int, record: &CacheRecord, layout: CacheLayout) -> string {
        digest := kc_ir_digest()
        if layout != CacheLayout.Scalar {
            ir_key_text(digest, layout == CacheLayout.Fragment ? "kontur-c-fragment-v1" : "kontur-region-plan-v1")
            kc_ir_hash_text(digest, key)
            for i in 0..2 {
                part := record.parts[i]
                kc_ir_hash_number(digest, part.size)
                kc_cache_raw(digest, part.data, part.size)
            }
        } else {
            kc_ir_hash_text(digest, key)
            for i in 0..5 {
                ir_key_text(digest, "{record.parts[i].size}")
            }
            for i in 0..5 {
                part := record.parts[i]
                kc_cache_raw(digest, part.data, part.size)
            }
        }
        return tr_text(kc_ir_finish(digest))
    }

    fun cache_header(key: int, record: &CacheRecord, layout: CacheLayout) -> string {
        tag := cache_tag(layout)
        text := "{tag} {cache_digest(key, record, layout)}"
        count := layout == CacheLayout.Scalar ? 5 : 2
        for i in 0..count {
            text.push(" {record.parts[i].size}")
        }
        text.push("\n")
        return text
    }

    // The header ends at the first newline. Inspect at most the header
    // budget, even inside a pack where records have no trailing NUL.
    fun cache_prefix(bytes: CachePart, limit: int) -> string {
        text: string
        end := bytes.size < limit ? bytes.size : limit
        text.reserve(end)
        unsafe {
            for i in 0..end {
                byte := ptr[u8](bytes.data)[i]
                if byte == '\n' {
                    return text
                }
                if byte < ' ' || byte > '~' {
                    break
                }
                text.push(byte)
            }
        }
        return ""
    }

    fun cache_decode(key: int, bytes: CachePart, layout: CacheLayout, record: *CacheRecord) -> bool {
        fragment := layout == CacheLayout.Fragment
        if bytes.size > (fragment ? fragment_limit + 128 : layout == CacheLayout.Region ? plan_limit : record_limit) {
            return false
        }
        header := cache_prefix(bytes, layout == CacheLayout.Scalar ? 144 : 128)
        if header.len < 73 || header[..4] != cache_tag(layout) || header[4] != ' ' {
            return false
        }
        count := layout == CacheLayout.Scalar ? 5 : 2
        limit := fragment ? fragment_limit : cache_part_limit
        cursor := 69
        start := header.len + 1
        if fragment && bytes.size - start > fragment_limit {
            return false
        }
        for i in 0..count {
            if cursor + 1 >= header.len || header[cursor] != ' ' || !digit(header[cursor + 1]) {
                return false
            }
            cursor += 1
            size := 0
            for cursor < header.len && digit(header[cursor]) {
                size = size * 10 + int(header[cursor]) - 48
                if size > limit {
                    return false
                }
                cursor += 1
            }
            if (size == 0 && (i != 0 || layout == CacheLayout.Region)) || size > bytes.size - start {
                return false
            }
            record.parts[i] = CachePart{data: bytes.data + start, size: size}
            start += size
        }
        return start == bytes.size && cursor == header.len && header[5..69] == cache_digest(key, &record, layout)
    }

    fun cache_write_record(writer: int, header: &string, record: &CacheRecord, count: int) -> bool {
        if !stream_text(writer, header) {
            return false
        }
        for i in 0..count {
            part := record.parts[i]
            unsafe {
                if part.size != 0 && !kc_stream_write(writer, ptr[u8](part.data), part.size) {
                    return false
                }
            }
        }
        return true
    }

    fun cache_record_path(group: &string, key: int) -> int =
    kc_path_join(package_child(ir_settings.cache, group), key)

    fun cache_save_record(path: int, header: &string, record: &CacheRecord, count: int) {
        work := kc_cli_workdir(kc_path_parent(path))
        if work == 0 {
            return
        }
        defer kc_cli_rmdir(work)
        tmp := package_child(work, "pending")
        writer := kc_stream_open(tmp, true)
        if writer == 0 {
            return
        }
        written := cache_write_record(writer, header, record, count)
        if !kc_stream_close(writer) || !written || !kc_sh_replace(tmp, path) {
            kc_sh_fs(11, tmp, 0)
        }
    }
}
