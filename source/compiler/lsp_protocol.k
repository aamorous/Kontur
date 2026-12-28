when build.os != "web" {
    @safe extern fun kc_ls_number(value: int) -> int

    fun ls_id(value: int) -> string {
        if kc_jv_kind(value) == 's' {
            return jv_quote(tr_text(kc_jv_text(value)), false)
        }
        if kc_jv_kind(value) == 'n' {
            return tr_text(kc_ls_number(value))
        }
        return "null"
    }

    fun ls_send(body: &string) {
        output := kc_cp_buffer()
        cp_put(output, "Content-Length: {body.len}\r\n\r\n")
        cp_put(output, body)
        _ = ed_flush(output)
    }

    fun ls_reply(id, value: &string) {
        ls_send("{{\"jsonrpc\":\"2.0\",\"id\":{id},\"result\":{value}}}")
    }

    fun ls_error(id: &string, code: int, message: &string) {
        quoted := jv_quote(message, false)
        ls_send("{{\"jsonrpc\":\"2.0\",\"id\":{id},\"error\":{{\"code\":{code},\"message\":{quoted}}}}}")
    }

    fun ls_log(message: &string) {
        quoted := jv_quote(message, false)
        ls_send("{{\"jsonrpc\":\"2.0\",\"method\":\"window/logMessage\",\"params\":{{\"type\":1,\"message\":{quoted}}}}}")
    }

    fun ls_length(line: &string, previous: int) -> int {
        prefix := "content-length:"
        if line.len < prefix.len {
            return previous
        }
        for i in 0..prefix.len {
            if cb_lower(line[i]) != prefix[i] {
                return previous
            }
        }
        if previous >= 0 {
            return -2
        }
        raw := sh_trim(line[prefix.len..])
        if raw.len == 0 {
            return -2
        }
        size := 0
        for i in 0..raw.len {
            if !digit(raw[i]) {
                return -2
            }
            size = size * 10 + int(raw[i]) - 48
            if size > (64 << 20) {
                return -2
            }
        }
        return size
    }

    // Offsets refer to the current packet. Scan each byte of a fragmented
    // header once. A zero payload offset means that the header is incomplete.
    struct LsHeader {
        first, scanned, offset, length: int
    }

    fun ls_header(header: *LsHeader, bytes: &string) -> bool {
        if header.scanned == 0 {
            header.length = -1
        }
        for i in header.scanned..bytes.len {
            if i >= 8192 || bytes[i] == 0 {
                return false
            }
            if bytes[i] != '\n' {
                continue
            }
            line := &bytes[header.first..i]
            if line.len == 0 || line == "\r" {
                header.offset = i + 1
                return header.length >= 0
            }
            header.length = ls_length(line, header.length)
            if header.length == -2 {
                return false
            }
            header.first = i + 1
        }
        header.scanned = bytes.len
        return bytes.len < 8192
    }

    fun ls_capabilities() -> string {
        result: string = "{{\"capabilities\":{{\"positionEncoding\":\"utf-16\","
        result.push("\"textDocumentSync\":{{\"openClose\":true,\"change\":2,\"save\":true}},")
        result.push("\"hoverProvider\":true,\"definitionProvider\":true,\"documentFormattingProvider\":true,\"inlayHintProvider\":true,")
        result.push("\"semanticTokensProvider\":{{\"legend\":{{\"tokenTypes\":[\"keyword\",\"function\",\"variable\",\"number\",\"string\",\"operator\",\"namespace\"],")
        result.push("\"tokenModifiers\":[\"implicitReturn\"]}},\"full\":true}},\"completionProvider\":{{\"triggerCharacters\":[\".\"]}}}},")
        result.push("\"serverInfo\":{{\"name\":\"kontur\"}}}}")
        return result
    }
}
