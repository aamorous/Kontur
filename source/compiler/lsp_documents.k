when build.os != "web" {
    struct LsDocument {
        uri, path, project: string
        version: int
        source: LsText
    }

    struct LsPublished {
        uri, project: string
    }

    struct LsRequest {
        id, method, uri: string
        serial, version, bytes: int
        row, units, first, last: int
    }

    struct LsWorker {
        project: string
        command: string
        sent: int
        exists, ready, checked, direct: bool
        special, inflight, queries, deadline: int
        dependencies: map[string, int]
    }

    ls_documents: list[LsDocument]
    ls_published: list[LsPublished]
    ls_requests: list[LsRequest]
    ls_active: string
    ls_pending_bytes: int
    ls_serial: int
    ls_due: int
    ls_dirty: bool
    ls_shutdown: bool
    ls_worker: LsWorker

    fun ls_doc(uri: &string) -> int {
        for i, doc in &ls_documents {
            if doc.uri == uri {
                return i
            }
        }
        return -1
    }

    fun ls_local(path: &string) -> int {
        for i, doc in &ls_documents {
            if doc.path == path {
                return i
            }
        }
        return -1
    }

    fun ls_load(path: &string) -> LsText {
        input := cli_text(tc_native_text(path))
        return ls_index(tr_text(input.data))
    }

    fun ls_remove(index: int) {
        ls_pending_bytes -= ls_requests[index].bytes
        ls_requests.remove(index)
    }

    fun ls_cancel_all(code: int, reason: &string) {
        for request in &ls_requests {
            ls_error(request.id, code, reason)
        }
        ls_requests.clear()
        ls_pending_bytes = 0
    }

    fun ls_open(uri: &string, td: int) {
        if kc_jv_kind(jv_get(td, "text")) != 's' {
            ls_log("Invalid document text")
            return
        }
        text := jv_text(td, "text")
        if text.len > (64 << 20) {
            ls_log("Document exceeds the 64 MiB limit")
            return
        }
        version := kc_jv_signed(jv_get(td, "version"))
        index := ls_doc(uri)
        if index < 0 {
            if ls_documents.len >= 256 {
                ls_log("Too many open documents")
                return
            }
            decoded := ls_decode_uri(uri, kc_sp_host_windows()) or ""
            if decoded.len == 0 {
                ls_log("Invalid document URI")
                return
            }
            path := kc_path_full(tc_native_text(&decoded))
            project := kc_path_full(kc_editor_target(path))
            ls_documents.push({uri: uri.clone(), path: tr_text(path), project: tr_text(project), version: version, source: ls_index(text)})
        } else {
            ls_documents[index].source = ls_index(text)
            ls_documents[index].version = version
        }
        ls_active = uri.clone()
        ls_invalidate(true)
    }

    fun ls_change(uri: &string, td, changes: int) {
        index := ls_doc(uri)
        if index < 0 {
            return
        }
        field := jv_get(td, "version")
        current := ls_documents[index].version
        version := field == 0 ? current + 1 : kc_jv_signed(field)
        if version <= current {
            return
        }
        if source := ls_changed(ls_documents[index].source, changes) {
            ls_documents[index].source = source
            ls_documents[index].version = version
            ls_active = uri.clone()
            ls_invalidate(true)
        } else {
            ls_log("Invalid incremental document change")
        }
    }

    fun ls_close(uri: &string) {
        index := ls_doc(uri)
        project: string
        ls_publish_one(uri, "", index)
        if index >= 0 {
            project = ls_documents[index].project.take()
            ls_documents.remove(index)
        }
        open := false
        for doc in &ls_documents {
            if doc.project == project {
                open = true
                break
            }
        }
        i := ls_published.len
        for i > 0 {
            i -= 1
            if ls_published[i].uri == uri || (!open && ls_published[i].project == project) {
                if ls_published[i].uri != uri {
                    ls_publish_one(ls_published[i].uri, "", ls_doc(ls_published[i].uri))
                }
                ls_published.remove(i)
            }
        }
        if ls_active == uri {
            ls_active = ls_documents.len == 0 ? "" : ls_documents[ls_documents.len - 1].uri.clone()
        }
        ls_invalidate(true)
    }
}
