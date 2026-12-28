when build.os != "web" {
    @safe extern fun kc_sh_cached(job, input, reflection: int)

    @safe extern fun kc_cache_raw(digest, bytes, length: int)

    // Keep the on-disk format stable. The key and reflection are length-
    // prefixed UTF-8. The last part is raw binary and can contain NUL bytes.
    fun sv_digest(key, data: int, size: int = -1, reflection: int = 0) -> int {
        digest := kc_ir_digest()
        kc_ir_hash_text(digest, key)
        kc_ir_hash_text(digest, reflection)
        kc_cache_raw(digest, data, size < 0 ? kc_cv_text_size(data) : size)
        return kc_ir_finish(digest)
    }

    fun sv_cached(job, path, key: int) -> int {
        file := kc_read_bounded(sh_store("{tr_text(path)}.meta"), 16 * 1024 * 1024)
        if file == 0 {
            return 0
        }
        defer {
            kc_drop_input(file)
        }
        bytes := sh_read(file, 6, 0)
        length := sh_read(file, 6, 1)
        if length < 65 || !sh_utf8(bytes, length) {
            return 0
        }
        meta := tr_text(bytes)
        if meta[64] != '\n' {
            return 0
        }
        input := kc_read_bounded(path, 128 * 1024 * 1024)
        if input == 0 {
            return 0
        }
        reflection := sh_store(meta[65..])
        data := sh_read(input, 6, 0)
        actual := sv_digest(key, data, sh_read(input, 6, 1), reflection)
        if meta[..64] != tr_text(actual) {
            kc_drop_input(input)
            return 0
        }
        // Commit only after both files were read and checked in memory.
        kc_sh_cached(job, input, reflection)
        return data
    }

    fun sv_publish(job, tmp, out, key, data, reflection: int) -> bool {
        digest := sv_digest(key, data, kc_shader_job_size(job), reflection)
        pending := sh_store("{tr_text(tmp)}.meta")
        final := sh_store("{tr_text(out)}.meta")
        text := "{tr_text(digest)}\n{tr_text(reflection)}"
        return sh_filesystem(9, pending, sh_store(&text)) != 0 &&
        kc_sh_replace(tmp, out) && kc_sh_replace(pending, final)
    }
}
