when build.os != "web" {
    struct CheckStore {
        file, key, hits, misses: int
        previous: map[string, bool]
        next: string
    }

    checked_leaves: CheckStore

    fun check_stamp(key: int, body: &string) -> string {
        digest := kc_ir_digest()
        kc_ir_hash_text(digest, key)
        unsafe {
            kc_cache_raw(digest, int(ptr[u8](body)), body.len)
        }
        return tr_text(kc_ir_finish(digest))
    }

    // Only a complete, context-bound manifest can authorize a hit. Treat a
    // short read, a NUL, damage to any row or a different target as a miss.
    fun check_previous(store: *CheckStore) {
        input := kc_read_bounded(store.file, 16 * 1024 * 1024)
        if input == 0 {
            return
        }
        defer kc_drop_input(input)
        size := sh_read(input, 6, 1)
        bytes := sh_read(input, 6, 0)
        if size < 134 || (size - 69) % 65 != 0 || kc_cv_text_size(bytes) != size {
            return
        }
        text := tr_text(bytes)
        if text[..4] != "KCL2" || text[68] != '\n' || text[4..68] != check_stamp(store.key, text[69..]) {
            return
        }
        at := 69
        for at < text.len {
            if text[at + 64] != '\n' {
                store.previous.clear()
                return
            }
            store.previous[text[at..at + 64]] = true
            at += 65
        }
    }

    fun check_open(target: int) {
        disabled := cli_env("KONTUR_NO_CACHE")
        if disabled != "" && disabled != "0" {
            return
        }
        key := cache_context(target, true)
        if key == 0 {
            return
        }
        root := package_child(kc_sh_fs(7, 0, 0), "check-v2")
        kc_sh_fs(8, root, 0)
        checked_leaves = CheckStore{file: package_child(root, tr_text(key)), key: key}
        check_previous(*checked_leaves)
        ir_settings.check_leaves = true
    }

    fun check_match(key: int) -> bool {
        digest := tr_text(key)
        checked_leaves.next.push(&digest)
        checked_leaves.next.push("\n")
        if checked_leaves.previous.has(&digest) {
            checked_leaves.hits += 1
            return true
        }
        checked_leaves.misses += 1
        return false
    }

    fun check_finish(success, stats: bool) {
        if checked_leaves.file == 0 {
            return
        }
        ir_settings.check_leaves = false
        if stats {
            cli_write("kontur check: {checked_leaves.hits} scalar bodies reused, {checked_leaves.misses} checked from source\n", true)
        }
        if success && checked_leaves.misses > 0 {
            hash := check_stamp(checked_leaves.key, &checked_leaves.next)
            _ = cache_publish(checked_leaves.file, tc_native_text("KCL2{hash}\n{checked_leaves.next}"))
        }
        checked_leaves = {}
    }
}
