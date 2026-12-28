when build.os != "web" {
    @safe extern fun kc_jv_kind(value: int) -> int

    fun ls_next(point: *LsPoint, text: &string) {
        byte := text[point.offset]
        if byte == '\n' {
            point.offset += 1
            point.row += 1
            point.column = 1
            point.units = 0
            return
        }
        width := byte < 128 ? 1 : cp_utf8_width(text, point.offset, int(byte))
        point.offset += width > 0 ? width : 1
        point.units += width == 4 ? 2 : 1
        point.column += 1
    }

    fun ls_at(source: &LsText, offset: int) -> LsPoint {
        left, right := 0, source.blocks.len
        for left + 1 < right {
            mid := (left + right) / 2
            if source.blocks[mid] <= offset {
                left = mid
            } else {
                right = mid
            }
        }
        point := LsPoint{row: left * 16, column: 1, offset: source.blocks[left]}
        for point.offset < offset && point.offset < source.text.len {
            ls_next(*point, source.text)
        }
        return point
    }

    fun ls_position(source: &LsText, row, target: int, by_units: bool) -> LsPoint {
        point := LsPoint{row: row, column: 1, offset: ls_start(source, row)}
        if point.offset < 0 {
            return point
        }
        for point.offset < source.text.len && (by_units ? point.units : point.column) < target {
            byte := source.text[point.offset]
            if byte == '\n' || (byte == '\r' && point.offset + 1 < source.text.len && source.text[point.offset + 1] == '\n') {
                break
            }
            ls_next(*point, source.text)
        }
        return point
    }

    fun ls_offset(source: &LsText, position: int) -> int {
        row := jv_int(position, "line", -1)
        units := jv_int(position, "character", -1)
        point := ls_position(source, row, units, true)
        return point.units == units ? point.offset : -1
    }

    fun ls_point(point: LsPoint) -> string = "{{\"line\":{point.row},\"character\":{point.units}}}"

    fun ls_range(first, last: LsPoint) -> string = "{{\"start\":{ls_point(first)},\"end\":{ls_point(last)}}}"

    fun ls_edit(source: &LsText, change: int) -> LsText? {
        value := jv_get(change, "text")
        if kc_jv_kind(value) != 's' {
            return none
        }
        text := tr_text(kc_jv_text(value))
        if text.len > (64 << 20) {
            return none
        }
        range := jv_get(change, "range")
        if range == 0 {
            return ls_index(text)
        }
        first := ls_offset(source, jv_get(range, "start"))
        last := ls_offset(source, jv_get(range, "end"))
        if first < 0 || last < first {
            return none
        }
        size := source.text.len - (last - first) + text.len
        if size > (64 << 20) {
            return none
        }
        updated: string
        updated.reserve(size)
        updated.push(source.text[..first])
        updated.push(&text)
        updated.push(source.text[last..])
        return ls_index(updated)
    }

    // Each range addresses the result of the previous edit in the batch. Commit
    // only after every range, including the final UTF-16 boundary, has validated.
    fun ls_changed(source: &LsText, changes: int) -> LsText? {
        if kc_jv_kind(changes) != 'a' {
            return none
        }
        count := kc_jv_count(changes)
        if count == 0 {
            return ls_index(source.text.clone())
        }
        result := ls_edit(source, kc_jv_at(changes, 0))?
        for i in 1..count {
            next := ls_edit(&result, kc_jv_at(changes, i))?
            result = next
        }
        return result
    }

    fun ls_split_crlf(text: &string, at: int) -> bool {
        return at > 0 && at < text.len && text[at - 1] == '\r' && text[at] == '\n'
    }

    fun ls_continuation(text: &string, at: int) -> bool {
        return at < text.len && (text[at] & u8(0xc0)) == 0x80
    }

    fun ls_format(source: &LsText) -> string {
        old := &source.text
        formatted := kf_format(old)
        if formatted == old || !kf_same_tokens(old, &formatted) {
            return "[]"
        }
        first, tail := 0, 0
        for first < old.len && first < formatted.len && old[first] == formatted[first] {
            first += 1
        }
        for first > 0 && (ls_continuation(old, first) || ls_continuation(&formatted, first)) {
            first -= 1
        }
        if ls_split_crlf(old, first) || ls_split_crlf(&formatted, first) {
            first -= 1
        }
        for tail < old.len - first && tail < formatted.len - first && old[old.len - 1 - tail] == formatted[formatted.len - 1 - tail] {
            tail += 1
        }
        for tail > 0 && (ls_continuation(old, old.len - tail) || ls_continuation(&formatted, formatted.len - tail)) {
            tail -= 1
        }
        if ls_split_crlf(old, old.len - tail) || ls_split_crlf(&formatted, formatted.len - tail) {
            tail -= 1
        }
        range := ls_range(ls_at(source, first), ls_at(source, old.len - tail))
        text := jv_quote(formatted[first..formatted.len - tail], false)
        return "[{{\"range\":{range},\"newText\":{text}}}]"
    }

    fun ls_decode_uri(uri: &string, windows: bool) -> string? {
        i := tc_instance_starts(uri, "file://") ? 7 : 0
        path: string
        path.reserve(uri.len)
        if i > 0 && tc_instance_starts(uri[i..], "localhost/") {
            i += 9
        } else if windows && i > 0 && i < uri.len && uri[i] != '/' {
            path.push("\\\\")
        }
        for i < uri.len {
            byte := uri[i]
            i += 1
            if byte == '%' && i + 1 < uri.len {
                high, low := hex_digit(uri[i]), hex_digit(uri[i + 1])
                if high >= 0 && low >= 0 {
                    byte = u8(high * 16 + low)
                    i += 2
                }
            }
            if byte == 0 {
                return none
            }
            path.push(windows && byte == '/' ? u8('\\') : byte)
        }
        if path.len == 0 {
            return none
        }
        i = 0
        for i < path.len {
            width := path[i] < 128 ? 1 : cp_utf8_width(&path, i, int(path[i]))
            if width == 0 {
                return none
            }
            i += width
        }
        if windows && path.len >= 3 && path[0] == '\\' && path[2] == ':' {
            return path[1..].clone()
        }
        return path
    }

    fun ls_encode_uri(path: &string, windows: bool) -> string {
        hex := "0123456789ABCDEF"
        uri: string = "file://"
        first := 0
        if windows {
            if tc_instance_starts(path, "\\\\") || tc_instance_starts(path, "//") {
                first = 2
            } else {
                uri.push(u8('/'))
            }
        }
        for i in first..path.len {
            byte := path[i]
            if windows && byte == '\\' {
                uri.push(u8('/'))
            } else if (byte < 128 && letter(byte)) || digit(byte) || byte == '/' || byte == '-' || byte == '.' || byte == '~' || (windows && i == 1 && byte == ':') {
                uri.push(byte)
            } else {
                uri.push(u8('%'))
                uri.push(hex[int(byte) >> 4])
                uri.push(hex[int(byte) & 15])
            }
        }
        return uri
    }

    fun ls_uri(path: &string) -> string = ls_encode_uri(path, kc_sp_host_windows())

    struct LsMember {
        point: LsPoint
        dot, end: int
    }

    // Keep the receiver position and blank only the incomplete selector in the
    // private overlay. All later byte offsets remain valid for that worker.
    fun ls_member(source: &LsText, cursor: LsPoint) -> LsMember? {
        text := &source.text
        start := cursor.offset
        for start > 0 && (letter(text[start - 1]) || digit(text[start - 1])) {
            start -= 1
        }
        if start <= 0 || text[start - 1] != '.' {
            return none
        }
        dot := start - 1
        receiver := dot
        for receiver > 0 && (text[receiver - 1] == ' ' || text[receiver - 1] == '\t') {
            receiver -= 1
        }
        if receiver == 0 {
            return none
        }
        receiver -= 1
        for receiver > 0 && ls_continuation(text, receiver) {
            receiver -= 1
        }
        end := cursor.offset
        for end < text.len && (letter(text[end]) || digit(text[end])) {
            end += 1
        }
        return LsMember{point: ls_at(source, receiver), dot: dot, end: end}
    }

    fun ls_overlay(text: &string, member: LsMember) -> string {
        result: string
        result.reserve(text.len)
        result.push(text[..member.dot])
        for _ in member.dot..member.end {
            result.push(u8(' '))
        }
        result.push(text[member.end..])
        return result
    }

    fun verify_toolchain() {
        assert(cc_newer("27.10", "27.9"))
        assert(!cc_newer("27.9.99", "27.10.1"))
        assert(cc_newer("100000000000000000000", "99999999999999999999"))
        assert(!cc_newer("27.001", "27.1"))
        assert(!cc_newer("27.1", "27.1"))
        for path in & {"/SDK for tests/clang", r"C:\Android SDK\bin\clang.exe", "my 'SDK'/clang", "a\"b"} {
            cmd := kc_cli_args()
            defer kc_cli_release(cmd)
            cli_words(cmd, cc_quote_path(tc_native_text(path)))
            assert(kc_native_word(cmd, -1) == 1 && tr_text(kc_native_word(cmd, 0)) == path)
        }
    }

    fun kc_verify_lsp_text() {
        assert(pp_marker("1 \"/tmp/\\321\\217.h\" 1", 0).file == "/tmp/я.h")
        assert(pp_marker("line 23 \"shaders/light.k\"", 0).file == "shaders/light.k")
        assert(pp_marker("1 \"bad\\000path\"", 0).file == "")
        assert(pp_marker("9 \"no end", 0).end == 0)
        for path in & {"/tmp/тест 🚀.k", "/a/#%?+.k"} {
            assert((ls_decode_uri(ls_encode_uri(path, false), false) or "") == path)
        }
        for path in & {r"C:\я\тест.k", r"\\server\shared\test.k"} {
            assert((ls_decode_uri(ls_encode_uri(path, true), true) or "") == path)
        }
        assert((ls_decode_uri("file:///a%00b", false) or "") == "")
        assert((ls_decode_uri("file:///bad%FF", false) or "") == "")
        assert((ls_decode_uri("file://localhost/a", false) or "") == "/a")
        header: LsHeader
        assert(ls_header(*header, "Content-Length: 123\r\n") && header.offset == 0)
        for packet in & {"Content-Length: 5\r\n\r\nhello", "cOnTeNt-LeNgTh: 5\n\nhello"} {
            for cut in 0..packet.len - 5 {
                header = {}
                assert(ls_header(*header, packet[..cut]) && header.offset == 0)
                assert(ls_header(*header, packet))
                assert(header.offset == packet.len - 5 && header.length == 5)
            }
        }
        for bad in & {"Content-Length: 5x\r\n\r\n", "Content-Length: 5\r\nContent-Length: 5\r\n\r\n",
            "Content-Length: 67108865\r\n\r\n", "Content-Length: \r\n\r\n", "\n"} {
            header = {}
            assert(!ls_header(*header, bad))
        }
        packet := "{{\"method\":\"initialized\",\"name\":\"а🚀\"}}"
        framed := "Content-Length: {packet.len}\r\n\r\n{packet}"
        for cut in 0..framed.len + 1 {
            stream := LsInput{bytes: "{framed}{framed[..cut]}"}
            assert(ls_packets(*stream, false) == LsFlow.Open)
            stream.bytes.push(framed[cut..])
            assert(ls_packets(*stream, false) == LsFlow.Open)
            assert(stream.bytes.len == 0 && stream.header.offset == 0)
        }
        text: string
        for i in 0..65 {
            text.push("строка {i}\r\n")
        }
        text.push("а🔎.член\r\n")
        source := ls_index(text)
        point := ls_position(&source, 65, 4, true)
        assert(point.units == 4 && point.column == 4)
        assert(ls_at(&source, point.offset).units == 4)
        assert(ls_start(&source, 66) == source.text.len && ls_start(&source, 67) == -1)
        if member := ls_member(&source, point) {
            assert(member.point.row == 65 && member.point.column == 2 && member.point.units == 1)
            assert(ls_overlay(source.text, member).len == source.text.len)
        } else {
            assert(false)
        }
        batch := kc_jv_parse(tc_native_text("{{\"changes\":[{{\"text\":\"😀\\r\\nβ\"}},{{\"range\":{{\"start\":{{\"line\":0,\"character\":2}},\"end\":{{\"line\":1,\"character\":0}}}},\"text\":\"=\"}}]}}"))
        if result := ls_changed(&source, jv_get(batch, "changes")) {
            assert(result.text == "😀=β")
        } else {
            assert(false)
        }
        bad := kc_jv_parse(tc_native_text("{{\"changes\":[{{\"text\":\"😀\"}},{{\"range\":{{\"start\":{{\"line\":0,\"character\":1}},\"end\":{{\"line\":0,\"character\":2}}}},\"text\":\"x\"}}]}}"))
        if changed := ls_changed(&source, jv_get(bad, "changes")) {
            _ = changed
            assert(false)
        }
        assert(ls_start(&source, 66) == source.text.len)
    }
}
