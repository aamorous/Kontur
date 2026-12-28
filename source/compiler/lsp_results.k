when build.os != "web" {
    struct LsReport {
        path, uri, body: string
        document: int
        disk: LsText
    }

    fun ls_publish_one(uri, body: &string, document: int) {
        version: string
        if document >= 0 {
            version = ",\"version\":{ls_documents[document].version}"
        }
        quoted := jv_quote(uri, false)
        ls_send("{{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{{\"uri\":{quoted}{version},\"diagnostics\":[{body}]}}}}")
    }

    fun ls_diagnostic(text: &LsText, item: int) -> string {
        line := jv_int(item, "line")
        start := ls_position(text, line > 0 ? line - 1 : 0, jv_int(item, "col"), false)
        end := start
        for end.offset >= 0 && end.offset < text.text.len {
            byte := text.text[end.offset]
            if !letter(byte) && !digit(byte) {
                break
            }
            ls_next(*end, text.text)
        }
        if end.units == start.units {
            end.units += 1
        }
        severity := jv_int(item, "severity") == 2 ? 2 : 1
        message := jv_quote(jv_text(item, "msg"), false)
        return "{{\"range\":{ls_range(start, end)},\"severity\":{severity},\"source\":\"kontur\",\"message\":{message}}}"
    }

    // Group by canonical path. Publish under the client's original URI and
    // version, including when the document was opened through a directory link.
    fun ls_publish(result: int) {
        reports: list[LsReport]
        slots: map[string, int]
        for i, doc in &ls_documents {
            if doc.project == ls_worker.project {
                slots[doc.path] = reports.len
                reports.push({path: doc.path.clone(), uri: doc.uri.clone(), document: i})
            }
        }
        items := jv_get(result, "diagnostics")
        for i in 0..kc_jv_count(items) {
            item := kc_jv_at(items, i)
            path := jv_text(item, "file")
            index := slots.get(&path) or -1
            if index < 0 {
                doc := ls_local(&path)
                if doc < 0 && kc_path_kind(tc_native_text(&path)) != 1 {
                    continue
                }
                index = reports.len
                slots[path] = index
                report := LsReport{path: path.clone(), document: doc}
                if doc < 0 {
                    report.uri = ls_uri(&path)
                    report.disk = ls_load(&path)
                } else {
                    report.uri = ls_documents[doc].uri.clone()
                }
                reports.push(report)
            }
            doc := reports[index].document
            value := doc >= 0 ? ls_diagnostic(ls_documents[doc].source, item) : ls_diagnostic(reports[index].disk, item)
            if reports[index].body.len != 0 {
                reports[index].body.push(u8(','))
            }
            reports[index].body.push(&value)
        }
        active: map[string, bool]
        for report in &reports {
            active[report.uri] = true
        }
        i := ls_published.len
        for i > 0 {
            i -= 1
            if ls_published[i].project == ls_worker.project {
                if !active.has(ls_published[i].uri) {
                    ls_publish_one(ls_published[i].uri, "", ls_doc(ls_published[i].uri))
                }
                ls_published.remove(i)
            }
        }
        for report in &reports {
            ls_publish_one(report.uri, report.body, report.document)
            if report.body.len != 0 {
                ls_published.push({uri: report.uri.clone(), project: ls_worker.project.clone()})
            }
        }
    }

    fun ls_location(definition: int) -> string {
        if !kc_jv_object(definition) {
            return "null"
        }
        file := jv_text(definition, "file")
        doc := ls_local(&file)
        line := jv_int(definition, "line")
        row := line > 0 ? line - 1 : 0
        col := jv_int(definition, "col")
        point := doc >= 0 ? ls_position(ls_documents[doc].source, row, col, false) : ls_position(ls_load(&file), row, col, false)
        uri := doc >= 0 ? ls_documents[doc].uri.clone() : ls_uri(&file)
        return "{{\"uri\":{jv_quote(&uri, false)},\"range\":{ls_range(point, point)}}}"
    }

    fun ls_items(result: int) -> string {
        out: string = "{{\"isIncomplete\":false,\"items\":["
        items := jv_get(result, "items")
        seen: map[string, bool]
        for i in 0..kc_jv_count(items) {
            item := kc_jv_at(items, i)
            label := jv_text(item, "label")
            if seen.has(&label) {
                continue
            }
            if seen.len > 0 {
                out.push(u8(','))
            }
            seen[label] = true
            detail := jv_quote(jv_text(item, "detail"), false)
            out.push("{{\"label\":{jv_quote(&label, false)},\"detail\":{detail}}}")
        }
        out.push("]}}")
        return out
    }

    fun ls_answer(request: &LsRequest, result: int, direct: &string) {
        doc := ls_doc(request.uri)
        if doc < 0 || ls_documents[doc].version != request.version {
            ls_error(request.id, -32801, "Content modified")
            return
        }
        if direct.len != 0 {
            ls_reply(request.id, direct)
            return
        }
        switch request.method {
        case "textDocument/definition":
            ls_reply(request.id, ls_location(jv_get(result, "def")))
        case "textDocument/completion":
            ls_reply(request.id, ls_items(result))
        case "textDocument/hover":
            hover := jv_text(result, "hover")
            if hover.len == 0 {
                ls_reply(request.id, "null")
            } else {
                value := jv_quote("```kontur\n{hover}\n```", false)
                ls_reply(request.id, "{{\"contents\":{{\"kind\":\"markdown\",\"value\":{value}}}}}")
            }
        default:
            ls_error(request.id, -32603, "Unexpected worker response")
        }
    }
}
