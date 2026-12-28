when build.os != "web" {
    // KOC2 stores the digest of the cache key followed by the payload.
    // Preserve the on-disk format. Bound memory independently of object size.
    fun stream_text(handle: int, text: &string) -> bool {
        if text.len == 0 {
            return true
        }
        unsafe {
            return kc_stream_write(handle, ptr[u8](text), text.len)
        }
    }

    fun cc_record(input, output, key: int, publish: bool) -> bool {
        header: u8[69]
        if publish {
            if !stream_text(output, "KOC2{tr_text(key)}\n") {
                return false
            }
        } else {
            unsafe {
                if kc_stream_read(input, addr(header[0]), header.len) != header.len {
                    return false
                }
            }
            if header[0] != 'K' || header[1] != 'O' || header[2] != 'C' || header[3] != '2' || header[68] != '\n' {
                return false
            }
        }

        digest := kc_ir_digest()
        kc_cache_raw(digest, key, 64)
        buffer: u8[32768]
        count: int
        copied := false
        for {
            unsafe {
                count = kc_stream_read(input, addr(buffer[0]), buffer.len)
                if count <= 0 || !kc_stream_write(output, addr(buffer[0]), count) {
                    break
                }
                kc_cache_raw(digest, int(addr(buffer[0])), count)
            }
            copied = true
        }
        hash := tr_text(kc_ir_finish(digest))
        if !copied || count != 0 || hash.len != 64 {
            return false
        }
        if publish {
            return kc_stream_seek(output, 0) && stream_text(output, "KOC2{hash}\n")
        }
        for i in 0..64 {
            if header[4 + i] != hash[i] {
                return false
            }
        }
        return true
    }

    fun cc_cache_transfer(from, to, key: int, publish: bool) -> bool {
        if tr_text(key).len != 64 {
            return false
        }
        input := kc_stream_open(from, false)
        if input == 0 {
            return false
        }
        output := kc_stream_open(to, true)
        if output == 0 {
            _ = kc_stream_close(input)
            return false
        }
        copied := cc_record(input, output, key, publish)
        read := kc_stream_close(input)
        written := kc_stream_close(output)
        if !copied || !read || !written {
            kc_sh_fs(11, to, 0)
            return false
        }
        return true
    }
}
