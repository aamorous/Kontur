when build.os != "web" {
    fun ls_enqueue(id, method, uri: &string, params, bytes, doc: int) {
        if ls_requests.len >= 256 || ls_pending_bytes + bytes > (8 << 20) {
            ls_error(id, -32000, "Too many pending requests")
            return
        }
        if ls_worker.ready && ls_outdated() {
            ls_invalidate(true)
        }
        position := jv_get(params, "position")
        range := jv_get(params, "range")
        ls_serial = ls_serial >= 2147483647 ? 1 : ls_serial + 1
        // Retain only scalars and owned strings. The JSON tree is scoped to the
        // current message and will be reclaimed before the worker can reply.
        ls_requests.push({
            id: id.clone(), method: method.clone(), uri: uri.clone(),
            serial: ls_serial, version: ls_documents[doc].version, bytes: bytes,
            row: jv_int(position, "line"), units: jv_int(position, "character"),
            first: jv_int(jv_get(range, "start"), "line"),
            last: jv_int(jv_get(range, "end"), "line", 2147483647)
        })
        ls_pending_bytes += bytes
        ls_active = uri.clone()
        ls_due = kc_ls_now()
    }

    fun ls_handle(body, size: int) -> bool {
        message := kc_jv_parse(body)
        if message == 0 {
            ls_error("null", -32700, "Parse error")
            return false
        }
        method := jv_text(message, "method")
        if method == "exit" {
            return true
        }
        if method.len == 0 {
            return false
        }
        node := jv_get(message, "id")
        id := ls_id(node)
        if ls_shutdown {
            if node != 0 {
                ls_error(&id, -32600, "Server is shutting down")
            }
            return false
        }
        params := jv_get(message, "params")
        td := jv_get(params, "textDocument")
        uri := jv_text(td, "uri")
        switch method {
        case "initialize":
            ls_reply(&id, ls_capabilities())
        case "shutdown":
            ls_cancel_all(-32800, "Server shutting down")
            ls_stop()
            ls_shutdown = true
            ls_reply(&id, "null")
        case "$/cancelRequest":
            cancel := ls_id(jv_get(params, "id"))
            for i in 0..ls_requests.len {
                if ls_requests[i].id == cancel {
                    ls_error(&cancel, -32800, "Request cancelled")
                    if ls_worker.special == ls_requests[i].serial {
                        ls_invalidate(false)
                    }
                    ls_remove(i)
                    break
                }
            }
        case "textDocument/didOpen":
            ls_open(&uri, td)
        case "textDocument/didChange":
            ls_change(&uri, td, jv_get(params, "contentChanges"))
        case "textDocument/didSave":
            if ls_doc(&uri) >= 0 {
                ls_active = uri
                ls_invalidate(true)
            }
        case "textDocument/didClose":
            ls_close(&uri)
        case "workspace/didChangeWatchedFiles", "workspace/didChangeConfiguration":
            ls_invalidate(true)
        case "textDocument/formatting":
            doc := ls_doc(&uri)
            if doc < 0 {
                ls_reply(&id, "[]")
            } else {
                ls_reply(&id, ls_format(ls_documents[doc].source))
            }
        case "textDocument/hover", "textDocument/definition", "textDocument/completion", "textDocument/inlayHint", "textDocument/semanticTokens/full":
            if node != 0 {
                doc := ls_doc(&uri)
                if doc < 0 {
                    ls_reply(&id, "null")
                } else {
                    ls_enqueue(&id, &method, &uri, params, size, doc)
                }
            }
        default:
            if method != "initialized" && !tc_instance_starts(&method, "$/") && node != 0 {
                ls_error(&id, -32601, "Method not found")
            }
        }
        return false
    }
}
