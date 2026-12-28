when build.os != "web" {
    @safe extern fun kc_ls_open() -> int

    @safe extern fun kc_ls_close(saved: int)

    @safe extern fun kc_ls_wait(timeout: int, writing: bool)

    extern fun kc_ls_read(worker: bool, data: ptr[u8], limit: int) -> int

    extern fun kc_ls_write(data: ptr[u8], size: int) -> int

    enum LsFlow {
        Open,
        Closed,
        Exit,
        Invalid
    }

    struct LsInput {
        bytes: string
        header: LsHeader
        scanned, generation: int
    }

    ls_generation: int

    // Only the request arena is temporary. Documents, pending requests and
    // partially received packets own their data across polling cycles.
    fun ls_deliver(text: &string, worker: bool) -> bool {
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        body := tc_native_text(text)
        if worker {
            ls_receive(body)
            return false
        }
        return ls_handle(body, text.len)
    }

    // A worker writes one JSON value per line. Client frames count bytes,
    // including any UTF-8 sequences split between reads. Never rescan a
    // partial payload, or shift the remainder once per message in a batch.
    fun ls_packets(input: *LsInput, worker: bool) -> LsFlow {
        start := 0
        for start < input.bytes.len {
            first, end: int
            if worker {
                end = text_find(&input.bytes, "\n", input.scanned)
                if end < 0 {
                    input.scanned = input.bytes.len
                    break
                }
                first = start
            } else {
                if input.header.offset == 0 && !ls_header(*input.header, input.bytes[start..]) {
                    return LsFlow.Invalid
                }
                if input.header.offset == 0 {
                    break
                }
                first = start + input.header.offset
                end = first + input.header.length
                if end > input.bytes.len {
                    break
                }
                input.header = {}
            }
            if ls_deliver(input.bytes[first..end], worker) {
                return LsFlow.Exit
            }
            if worker && input.generation != ls_generation {
                return LsFlow.Open
            }
            start = worker ? end + 1 : end
            input.scanned = start
        }
        if start != 0 {
            if start == input.bytes.len {
                input.bytes = ""
            } else {
                tail := input.bytes[start..].clone()
                input.bytes = tail
            }
            input.scanned -= start
        }
        return LsFlow.Open
    }

    fun ls_pull(input: *LsInput, worker: bool) -> LsFlow {
        chunk: u8[16385]
        // Bound time spent on a continuously readable pipe so cancellation,
        // dependency checks and the other pipe still get a turn.
        for _ in 0..64 {
            count: int
            unsafe {
                count = kc_ls_read(worker, addr(chunk[0]), chunk.len - 1)
            }
            if count <= 0 {
                return count == 0 ? LsFlow.Open : LsFlow.Closed
            }
            if count >= chunk.len || input.bytes.len + count > (64 << 20) + 8192 + 16384 {
                return LsFlow.Invalid
            }
            chunk[count] = 0
            before := input.bytes.len
            unsafe {
                input.bytes.push(string(addr(chunk[0])))
            }
            if input.bytes.len - before != count {
                // JSON cannot contain a literal NUL. Never dispatch a prefix.
                return LsFlow.Invalid
            }
            state := ls_packets(*input, worker)
            if state != LsFlow.Open || (worker && !ls_worker.exists) {
                return state
            }
        }
        return LsFlow.Open
    }

    fun ls_flush() -> bool {
        for ls_worker.sent < ls_worker.command.len {
            left := &ls_worker.command[ls_worker.sent..]
            count: int
            unsafe {
                count = kc_ls_write(ptr[u8](left), left.len)
            }
            if count < 0 || count > left.len {
                return false
            }
            if count == 0 {
                return true
            }
            ls_worker.sent += count
        }
        ls_worker.command = ""
        ls_worker.sent = 0
        return true
    }

    fun ls_schedule(failed: bool) -> int {
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        if failed && ls_worker.exists {
            ls_failed()
        }
        return ls_tick()
    }

    fun cli_lsp(warnings: bool) -> int {
        kc_ed_flags(false, warnings, false)
        saved := kc_ls_open()
        if saved < 0 {
            return 1
        }
        defer kc_ls_close(saved)
        client, replies: LsInput
        for {
            state := ls_pull(*client, false)
            if state != LsFlow.Open {
                kc_cli_scope(true)
                invalid := state == LsFlow.Invalid || (state == LsFlow.Closed && client.bytes.len != 0)
                if invalid {
                    ls_log("Invalid LSP frame")
                }
                shutdown := ls_finish()
                kc_cli_scope(false)
                return invalid || (state == LsFlow.Exit && !shutdown) ? 1 : 0
            }
            failed := false
            if ls_worker.exists {
                if replies.generation != ls_generation {
                    replies = {generation: ls_generation}
                }
                failed = !ls_flush() || ls_pull(*replies, true) != LsFlow.Open
            }
            timeout := ls_schedule(failed)
            kc_ls_wait(timeout, ls_worker.command.len > ls_worker.sent)
        }
    }
}

when build.os == "web" {
    fun cli_lsp(warnings: bool) -> int {
        kc_cli_write(tc_native_text("kontur lsp requires a native platform\n"), true)
        return 1
    }
}
