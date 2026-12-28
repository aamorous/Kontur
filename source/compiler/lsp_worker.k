when build.os != "web" {
    @safe extern fun kc_ls_now() -> int

    @safe extern fun kc_ls_stamp(path: int) -> int

    @safe extern fun kc_ls_begin() -> int

    @safe extern fun kc_ls_overlay(index, text: int) -> int

    @safe extern fun kc_ls_spawn(command: int) -> bool

    @safe extern fun kc_ls_stderr() -> int

    @safe extern fun kc_ls_stop()

    fun ls_stop() {
        ls_generation += 1
        kc_ls_stop()
        ls_worker = {}
    }

    fun ls_invalidate(cancel: bool) {
        if cancel {
            ls_cancel_all(-32801, "Content modified")
        }
        ls_stop()
        ls_dirty = true
        ls_due = kc_ls_now() + 120
    }

    fun ls_track(path: int) {
        name := tr_text(path)
        if name.len != 0 && !ls_worker.dependencies.has(&name) {
            ls_worker.dependencies[name] = kc_ls_stamp(path)
        }
    }

    fun ls_dependencies(paths: int) {
        for i in 0..kc_jv_count(paths) {
            path := kc_jv_text(kc_jv_at(paths, i))
            if tr_text(path).len > 0 {
                ls_track(path)
                ls_track(kc_path_parent(path))
            }
        }
        ls_worker.deadline = kc_ls_now() + 500
    }

    fun ls_outdated() -> bool {
        for path, stamp in &ls_worker.dependencies {
            if kc_ls_stamp(tc_native_text(path)) != stamp {
                return true
            }
        }
        return false
    }

    // A worker owns one immutable snapshot. An incomplete selector can require
    // a distinct snapshot that is used only for the matching completion request.
    fun ls_start_worker(index, special: int, completion: &string) -> bool {
        ls_stop()
        args := kc_ls_begin()
        if args == 0 {
            return false
        }
        kc_cli_push(args, tc_native_text("check"))
        kc_cli_push(args, tc_native_text(ls_documents[index].path))
        kc_cli_push(args, tc_native_text("--lsp-worker"))
        for i, doc in &ls_documents {
            content := i == index && special != 0 ? tc_native_text(completion) : tc_native_text(doc.source.text)
            overlay := kc_ls_overlay(i, content)
            if overlay == 0 {
                return false
            }
            kc_cli_push(args, tc_native_text("--lsp-overlay"))
            kc_cli_push(args, tc_native_text(doc.path))
            kc_cli_push(args, overlay)
        }
        if !kc_ls_spawn(args) {
            return false
        }
        ls_worker.exists = true
        ls_worker.project = ls_documents[index].project.clone()
        ls_worker.special = special
        ls_dirty = false
        return true
    }

    fun ls_failed() {
        message := tr_text(kc_ls_stderr())
        if message.len == 0 {
            ls_log("Kontur analysis worker stopped unexpectedly")
        } else {
            end := message.len < 2000 ? message.len : 2000
            for end > 0 && ls_continuation(&message, end) {
                end -= 1
            }
            ls_log(message[..end])
        }
        ls_cancel_all(-32603, "Analysis worker failed")
        ls_stop()
        ls_dirty = false
    }

    fun ls_received(serial, result: int, direct: &string) {
        if serial == 0 || serial != ls_worker.inflight {
            return
        }
        ls_worker.inflight = 0
        ls_worker.direct = false
        for i in 0..ls_requests.len {
            if ls_requests[i].serial == serial {
                ls_answer(ls_requests[i], result, direct)
                ls_remove(i)
                break
            }
        }
        if ls_worker.special != 0 || ls_worker.queries >= 256 {
            ls_invalidate(false)
        }
    }

    fun ls_receive(body: int) {
        // Inlay hints and tokens are already valid JSON from ed_direct in this
        // executable. Check the worker envelope and the exact outstanding id,
        // then forward the array or object without allocating a JSON tree.
        if ls_worker.direct && ls_worker.inflight != 0 {
            id := ls_worker.inflight
            prefix := ed_reply_prefix(id)
            packet := tr_text(body)
            end := packet.len
            if end > 0 && packet[end - 1] == '\r' {
                end -= 1
            }
            if end < prefix.len + 3 || packet[end - 1] != '}' || !sh_starts(&packet, &prefix) {
                ls_failed()
                return
            }
            payload := &packet[prefix.len..end - 1]
            if (payload[0] != '[' || payload[payload.len - 1] != ']') && (payload[0] != '{' || payload[payload.len - 1] != '}') {
                ls_failed()
                return
            }
            ls_received(id, 0, payload)
            return
        }
        msg := kc_jv_parse(body)
        if msg == 0 {
            ls_failed()
            return
        }
        if kc_jv_true(jv_get(msg, "ready")) {
            ls_worker.ready = true
            ls_worker.checked = kc_jv_true(jv_get(msg, "checked"))
            ls_dependencies(jv_get(msg, "sources"))
            if ls_worker.special == 0 {
                ls_publish(msg)
            }
            return
        }
        ls_received(jv_int(msg, "id"), jv_get(msg, "result"), "")
    }

    fun ls_dispatch() {
        if ls_requests.len == 0 {
            return
        }
        request := &ls_requests[0]
        index := ls_doc(request.uri)
        if index < 0 {
            ls_reply(request.id, "null")
            ls_remove(0)
            return
        }
        doc := &ls_documents[index]
        if ls_worker.exists && (ls_worker.project != doc.project || (ls_worker.special != 0 && ls_worker.special != request.serial)) {
            ls_stop()
        }
        if !ls_worker.exists && !ls_start_worker(index, 0, "") {
            ls_failed()
            return
        }
        if !ls_worker.ready || ls_worker.inflight != 0 {
            return
        }
        point := ls_position(doc.source, request.row, request.units, true)
        mode: string = "at"
        switch request.method {
        case "textDocument/semanticTokens/full":
            mode = "lsp-tokens"
        case "textDocument/inlayHint":
            mode = "lsp-hints"
        case "textDocument/completion":
            mode = "names"
            if member := ls_member(doc.source, point) {
                mode = "complete"
                point = member.point
                if !ls_worker.checked && ls_worker.special == 0 {
                    if !ls_start_worker(index, request.serial, ls_overlay(doc.source.text, member)) {
                        ls_failed()
                    }
                    return
                }
            }
        }
        path := jv_quote(doc.path, false)
        command := "{{\"id\":{request.serial},\"file\":{path},\"mode\":\"{mode}\",\"line\":{point.row + 1},\"col\":{point.column},\"first\":{request.first},\"last\":{request.last}}}\n"
        if ls_worker.command.len != 0 || command.len > (64 << 20) + 8192 + 16384 {
            ls_failed()
            return
        }
        ls_worker.command = command
        ls_worker.inflight = request.serial
        ls_worker.direct = mode == "lsp-tokens" || mode == "lsp-hints"
        ls_worker.queries += 1
    }

    // Return the wait until the next timer. Pipe activity always wakes the poll.
    fun ls_tick() -> int {
        now := kc_ls_now()
        if ls_worker.ready && now >= ls_worker.deadline {
            ls_worker.deadline = now + 500
            if ls_outdated() {
                ls_invalidate(true)
            }
        }
        if ls_shutdown {
            return -1
        }
        ls_dispatch()
        if ls_requests.len == 0 && ls_dirty && ls_active.len > 0 && now >= ls_due {
            doc := ls_doc(&ls_active)
            if doc >= 0 && !ls_start_worker(doc, 0, "") {
                ls_failed()
            }
        }
        if !ls_worker.ready && (!ls_dirty || ls_active.len == 0) {
            return -1
        }
        delay := (ls_worker.ready ? ls_worker.deadline : ls_due) - kc_ls_now()
        return delay > 0 ? delay : 0
    }

    fun ls_finish() -> bool {
        ls_stop()
        ls_cancel_all(-32800, "Server stopped")
        ls_requests = {}
        ls_documents = {}
        ls_published = {}
        ls_active = ""
        return ls_shutdown
    }
}
