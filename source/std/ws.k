// WebSocket clients on POSIX, Windows and browsers; POSIX also supports listen.
// Values own one connection. Drop releases it; ordinary calls use explicit &.
package ws

import "std:build"
import "std:crypto"
import "std:strings"
import "std:time"

when build.os != "web" && build.os != "windows" {
    import "std:net"
}

pub enum State {
    Connecting,
    Open,
    Closed,
    Failed
}

pub struct Message {
    pub text: string
    pub binary: bool
}

when build.os == "web" || build.os == "windows" {
    struct Native {
        id: u64
    }
    pub struct Server {
        unavailable: bool
    }
} else {
    struct Native {
        conn: net.Conn
    }
    pub struct Server {
        lis: net.Listener
        pending, ready: list[Socket]
        protocols: list[string]
        message_limit, queued_limit: int
        timeout: f64
        live: bool
    }
}

pub struct Socket {
    native: Native
    raw, frag: string
    inbox: list[Message]
    state: int
    live, server, fragmented, frag_binary, close_sent: bool
    accept_key, selected, fail: string
    offered: list[string]
    message_limit, queued_limit, inbox_bytes: int
    deadline: i64
}

// A closed socket without a transport, suitable for deferred initialization.
pub fun empty_socket() -> Socket {
    return {
        native: empty_native(), state: 2
    }
}

fun empty_native() -> Native {
    when build.os == "web" || build.os == "windows" {
        return {}
    }
    else {
        return {
            conn: net.empty_conn()
        }
    }
}
const DEFAULT_LIMIT = 16 * 1024 * 1024
const MAX_LIMIT = 256 * 1024 * 1024
const HEAD_LIMIT = 64 * 1024
const MAX_INBOX = 1024
const GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

// Browser custom headers fail explicitly: use cookies or subprotocols there.
pub fun connect(url: &string, headers: &map[string, string] = {}, protocols: &list[string] = {},
    message_limit: int = DEFAULT_LIMIT, queued_limit: int = DEFAULT_LIMIT, timeout: f64 = 30) -> Socket {
    s: Socket = {native: empty_native(), message_limit: message_limit, queued_limit: queued_limit, offered: protocols.clone()}
    if !limits_ok(message_limit, queued_limit, timeout) {
        s.state = 3
        s.fail = "ws.connect: invalid limits or timeout"
        return s
    }
    switch result_value in header_text(headers) {
    case fail:
        invalid := result_value

        s.state = 3
        s.fail = "{invalid}".clone()
        return s

    case ok:
        encoded := result_value
        names: string
        switch result_value_1 in protocol_text(protocols) {
        case ok:
            value := result_value_1
            names = value
        case fail:
            reason := result_value_1
            s.state = 3
            s.fail = reason
            return s
        }
        switch result_value_2 in parse_url(url) {
        case fail:
            bad_url := result_value_2

            s.state = 3
            s.fail = "{bad_url}".clone()
            return s

        case ok:
            target := result_value_2
            s.deadline = time.now() + i64(timeout * 1000000000)
            when build.os == "web" || build.os == "windows" {
                when build.os == "web" {
                    if headers.len > 0 {
                        s.state = 3
                        s.fail = "browser WebSocket cannot set custom headers; use cookies or a subprotocol"
                        return s
                    }
                }
                s.native.id = k_client_ws_connect(url, &encoded, &names, message_limit, queued_limit, int(timeout * 1000))
                s.live = s.native.id != 0
                if !s.live {
                    s.state = 3
                    s.fail = "WebSocket backend could not allocate a connection"
                }
            } else {
                s.native.conn = net.dial(target.address, tls: target.tls)
                s.live = true
                if !net.set_limits(s.native.conn, HEAD_LIMIT + wire_limit(&s), HEAD_LIMIT) {
                    mark_failed(*s, "WebSocket transport limits failed")
                    return s
                }
                key := crypto.base64(crypto.random(16))
                s.accept_key = accept_of(&key)
                request := "GET {target.path} HTTP/1.1\r\nHost: {target.host}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\nUser-Agent: kontur\r\n".clone()
                if names != "" {
                    request.push("Sec-WebSocket-Protocol: {names}\r\n")
                }
                request.push(encoded)
                request.push("\r\n")
                if request.len > HEAD_LIMIT {
                    mark_failed(*s, "WebSocket handshake exceeds transport limit")
                } else if !net.send(s.native.conn, &request) {
                    // The dial can finish before the handshake is enqueued.
                    // Keep the same transport error as the asynchronous path.
                    mark_failed(*s, net.error(s.native.conn) or "WebSocket handshake exceeds transport limit")
                }
            }
            return s
        }
    }
}

// Transport release preserves the socket's messages and failure details.
fun release_socket(s: *Socket) {
    when build.os == "web" || build.os == "windows" {
        if s.native.id != 0 {
            k_client_ws_release(s.native.id)
            s.native.id = 0
        }
    } else {
        if s.live {
            if s.close_sent || s.state == 2 {
                net.close(s.native.conn)
            }
            else {
                net.abort(s.native.conn)
            }
            s.native.conn = net.empty_conn()
        }
    }
    s.live = false
}

@drop
fun drop_socket(s: *Socket) {
    release_socket(*s)
}

pub fun state(s: *Socket) -> State {
    pump(*s)
    return !s.live && s.state == 0 ? State.Closed : State(s.state)
}

pub fun error(s: *Socket) -> string? {
    pump(*s)
    if s.state == 3 {
        return s.fail.clone()
    }
    return none
}

pub fun protocol(s: *Socket) -> string {
    pump(*s)
    return s.selected.clone()
}

pub fun buffered(s: *Socket) -> int {
    if !s.live {
        return 0
    }
    when build.os == "web" || build.os == "windows" {
        return k_client_ws_buffered(s.native.id)
    }
    else {
        return net.buffered(s.native.conn)
    }
}

pub fun poll(s: *Socket) {
    pump(*s)
}

@discardable
pub fun send(s: *Socket, text: &string) -> bool {
    if !utf8(text) {
        mark_failed(*s, "WebSocket text is not UTF-8")
        return false
    }
    return send_data(*s, text, false)
}

@discardable
pub fun send_binary(s: *Socket, data: &string) -> bool {
    return send_data(*s, data, true)
}

fun send_data(s: *Socket, data: &string, binary: bool) -> bool {
    pump(*s)
    if s.state != 1 || !s.live {
        return false
    }
    if data.len > s.message_limit {
        mark_failed(*s, "WebSocket message exceeds message_limit")
        return false
    }
    when build.os == "web" || build.os == "windows" {
        return k_client_ws_send(s.native.id, data, binary)
    }
    else {
        return send_frame(*s, binary ? 2 : 1, data)
    }
}

pub fun receive(s: *Socket) -> list[Message] {
    pump(*s)
    s.inbox_bytes = 0
    return s.inbox.take()
}

pub fun wait(s: *Socket) {
    before := s.state
    pump(*s)
    if s.inbox.len > 0 || s.state != before || s.state >= 2 || !s.live {
        return
    }
    when build.os == "web" || build.os == "windows" {
        k_client_wait()
        pump(*s)
    }
    else {
        if s.state == 0 {
            time.sleep(0.005)
            pump(*s)
        }
        else {
            net.wait(s.native.conn)
        }
    }
}

pub fun close(s: *Socket, code: int = 1000, reason: &string = "") {
    if !valid_code(code) || reason.len > 123 || !utf8(reason) || strings.contains(reason, "\x00") {
        mark_failed(*s, "WebSocket close needs a valid code and UTF-8 reason of at most 123 bytes")
        return
    }
    if !s.live || s.state >= 2 {
        return
    }
    if s.state == 0 {
        release_socket(*s)
        s.state = 2
        return
    }
    when build.os == "web" || build.os == "windows" {
        k_client_ws_close(s.native.id, code, reason)
        s.close_sent = true
        if k_client_ws_state(s.native.id) == 3 {
            s.fail = k_client_ws_error(s.native.id)
            s.state = 3
        }
        k_client_ws_release(s.native.id)
        s.native.id = 0
        s.live = false
    }
    else {
        if s.state == 1 && !s.close_sent {
            payload: string
            payload.push(u8(code >> 8))
            payload.push(u8(code & 255))
            payload.push(reason)
            if !send_frame(*s, 8, &payload) {
                mark_failed(*s, "WebSocket close frame exceeds outgoing queue")
                return
            }
            s.close_sent = true
        }
        net.close(s.native.conn)
    }
    if s.state != 3 {
        s.state = 2
    }
}

fun mark_failed(s: *Socket, why: &string) {
    s.state = 3
    s.fail = why.clone()
    s.raw = ""
    s.frag = ""
    s.fragmented = false
    release_socket(*s)
}

fun enqueue(s: *Socket, data: string, binary: bool) -> bool {
    if s.inbox.len >= MAX_INBOX || data.len > s.queued_limit - s.inbox_bytes {
        mark_failed(*s, "WebSocket inbox exceeds queued_limit")
        return false
    }
    s.inbox_bytes += data.len
    s.inbox.push({text: data, binary: binary})
    return true
}
when build.os == "web" || build.os == "windows" {
    fun pump(s: *Socket) {
        if !s.live || s.state >= 2 {
            return
        }
        previous := s.state
        s.state = k_client_ws_state(s.native.id)
        if s.state == 3 {
            s.fail = k_client_ws_error(s.native.id)
            release_socket(*s)
            return
        }
        if previous == 0 && s.state >= 1 {
            s.selected = k_client_ws_protocol(s.native.id)
        }
        for {
            data: string
            binary: bool
            if !k_client_ws_receive(s.native.id, *data, *binary) {
                break
            }
            if data.len > s.message_limit {
                mark_failed(*s, "WebSocket message exceeds message_limit")
                return
            }
            if !binary && !utf8(&data) {
                mark_failed(*s, "WebSocket text is not UTF-8")
                return
            }
            if !enqueue(*s, data, binary) {
                return
            }
        }
        if s.state == 2 {
            release_socket(*s)
        }
    }

    @safe extern fun k_client_ws_connect(url: &string, headers: &string, protocols: &string, message_limit: int, queued_limit: int, timeout_ms: int) -> u64

    @safe extern fun k_client_ws_state(id: u64) -> int

    @safe extern fun k_client_ws_error(id: u64) -> string

    @safe extern fun k_client_ws_send(id: u64, data: &string, binary: bool) -> bool

    @safe extern fun k_client_ws_receive(id: u64, data: *string, binary: *bool) -> bool

    @safe extern fun k_client_ws_buffered(id: u64) -> int

    @safe extern fun k_client_ws_protocol(id: u64) -> string

    @safe extern fun k_client_ws_close(id: u64, code: int, reason: &string)

    @safe extern fun k_client_ws_release(id: u64)

    @safe extern fun k_client_wait()
}
when build.os != "web" && build.os != "windows" {
    fun send_frame(s: *Socket, op: int, data: &string) -> bool {
        if s.state != 1 || !s.live {
            return false
        }
        overhead := (data.len < 126 ? 2 : data.len < 65536 ? 4 : 10) + (s.server ? 0 : 4)
        if data.len > s.queued_limit - overhead || net.buffered(s.native.conn) > s.queued_limit - data.len - overhead {
            return false
        }
        f: string
        f.reserve(data.len + overhead)
        f.push(u8(128 | op))
        mask: u8 = s.server ? 0 : 128
        n := data.len
        if n < 126 {
            f.push(mask | u8(n))
        }
        else if n < 65536 {
            f.push(mask | 126)
            f.push(u8(n >> 8))
            f.push(u8(n & 255))
        }
        else {
            f.push(mask | 127)
            length := u64(n)
            for i in 0..8 {
                f.push(u8((length >> u64(56 - 8 * i)) & 255))
            }
        }
        if s.server {
            f.push(data)
        }
        else {
            key := crypto.random(4)
            for i in 0..4 {
                f.push(key[i])
            }
            for i in 0..n {
                f.push(data[i] ^ key[i % 4])
            }
        }
        return net.send(s.native.conn, &f)
    }

    fun pump(s: *Socket) {
        if !s.live || s.state >= 2 {
            return
        }
        st := net.state(s.native.conn)
        bound := (s.state == 0 ? HEAD_LIMIT : 0) + wire_limit(s)
        net.recv_into(s.native.conn, *s.raw)
        if s.raw.len > bound {
            mark_failed(*s, "WebSocket transport buffer exceeds limit")
            return
        }
        if st == net.State.Failed {
            mark_failed(*s, net.error(s.native.conn) or "WebSocket transport failed")
            return
        }
        if s.state == 0 && !s.server {
            end := strings.index(s.raw, "\r\n\r\n") or -1
            if end > HEAD_LIMIT {
                mark_failed(*s, "WebSocket handshake header exceeds limit")
                return
            }
            if end < 0 {
                if s.raw.len > HEAD_LIMIT {
                    mark_failed(*s, "WebSocket handshake header exceeds limit")
                    return
                }
                if time.now() > s.deadline {
                    mark_failed(*s, "WebSocket handshake timed out")
                }
                else if st == net.State.Closed {
                    mark_failed(*s, "сервер закрыл соединение до ответа")
                }
                return
            }
            lines := strings.split(s.raw[0..end], "\r\n")
            if lines.len == 0 || !(lines[0] == "HTTP/1.1 101" || strings.starts(lines[0], "HTTP/1.1 101 ")) {
                mark_failed(*s, "сервер не перешёл на WebSocket")
                return
            }
            switch result_value_3 in parse_headers(&lines) {
            case fail:
                invalid := result_value_3

                mark_failed(*s, "{invalid}")
                return

            case ok:
                headers := result_value_3
                if (headers.get("sec-websocket-accept") or "") != s.accept_key || !has_token(headers.get("connection") or "", "upgrade") || strings.to_lower(headers.get("upgrade") or "") != "websocket" {
                    mark_failed(*s, "WebSocket handshake has invalid accept/upgrade/connection headers")
                    return
                }
                chosen := headers.get("sec-websocket-protocol") or ""
                if chosen != "" && (!token(chosen) || !offered(s.offered, chosen)) {
                    mark_failed(*s, "server selected an unoffered WebSocket subprotocol")
                    return
                }
                if (headers.get("sec-websocket-extensions") or "") != "" {
                    mark_failed(*s, "unsupported WebSocket extension")
                    return
                }
                s.selected = chosen.clone()
                s.raw = bytes(s.raw, end + 4, s.raw.len)
                s.state = 1
                if !net.set_limits(s.native.conn, wire_limit(s), s.queued_limit) {
                    mark_failed(*s, "WebSocket transport limits failed")
                    return
                }
            }
        }
        for read_frame(*s) {}
        if st == net.State.Closed && s.state < 2 {
            if s.raw.len > 0 || s.fragmented {
                mark_failed(*s, "WebSocket closed in the middle of a message")
                return
            }
            s.state = 2
            net.close(s.native.conn)
        }
    }

    fun read_frame(s: *Socket) -> bool {
        if s.state != 1 || s.raw.len < 2 {
            return false
        }
        fin := (s.raw[0] & 128) != 0
        op := int(s.raw[0] & 15)
        masked := (s.raw[1] & 128) != 0
        if (s.raw[0] & 112) != 0 || masked != s.server || !(op == 0 || op == 1 || op == 2 || op == 8 || op == 9 || op == 10) {
            mark_failed(*s, "invalid WebSocket RSV/opcode/masking")
            return false
        }
        length := u64(s.raw[1] & 127)
        at := 2
        if length == 126 {
            if s.raw.len < 4 {
                return false
            }
            length = (u64(s.raw[2]) << 8) | u64(s.raw[3])
            at = 4
            if length < 126 {
                mark_failed(*s, "noncanonical WebSocket length")
                return false
            }
        } else if length == 127 {
            if s.raw.len < 10 {
                return false
            }
            length = 0
            for i in 2..10 {
                length = (length << 8) | u64(s.raw[i])
            }
            at = 10
            if length < 65536 || length > u64(MAX_LIMIT) {
                mark_failed(*s, "invalid WebSocket 64-bit length")
                return false
            }
        }
        control := op >= 8
        if (control && (!fin || length > 125)) || (!control && length > u64(s.message_limit)) {
            mark_failed(*s, "WebSocket control/message length exceeds limit")
            return false
        }
        if masked {
            at += 4
        }
        n := int(length)
        if s.raw.len < at + n {
            return false
        }
        data: string
        data.reserve(n)
        for i in 0..n {
            data.push(masked ? (s.raw[at + i] ^ s.raw[at - 4 + i % 4]) : s.raw[at + i])
        }
        s.raw = bytes(s.raw, at + n, s.raw.len)
        switch op {
        case 0:
            if !s.fragmented || data.len > s.message_limit - s.frag.len {
                mark_failed(*s, "invalid/oversized WebSocket continuation")
                return false
            }
            s.frag.push(data)
            if fin {
                s.fragmented = false
                if !s.frag_binary && !utf8(s.frag) {
                    mark_failed(*s, "WebSocket text is not UTF-8")
                    return false
                }
                if !enqueue(*s, s.frag.take(), s.frag_binary) {
                    return false
                }
            }
        case 1, 2:
            if s.fragmented {
                mark_failed(*s, "new WebSocket data frame before continuation completed")
                return false
            }
            if fin {
                if op == 1 && !utf8(&data) {
                    mark_failed(*s, "WebSocket text is not UTF-8")
                    return false
                }
                if !enqueue(*s, data, op == 2) {
                    return false
                }
            } else {
                s.frag = data.take()
                s.frag_binary = op == 2
                s.fragmented = true
            }
        case 8:
            if data.len == 1 {
                mark_failed(*s, "invalid WebSocket close payload")
                return false
            }
            if data.len >= 2 {
                code := int(data[0]) << 8 | int(data[1])
                if !valid_code(code) || !utf8(bytes(&data, 2, data.len)) {
                    mark_failed(*s, "invalid WebSocket close code/reason")
                    return false
                }
            }
            if !s.close_sent {
                if !send_frame(*s, 8, &data) {
                    mark_failed(*s, "WebSocket close reply exceeds outgoing queue")
                    return false
                }
                s.close_sent = true
            }
            s.state = 2
            net.close(s.native.conn)
            return false
        case 9:
            if !send_frame(*s, 10, &data) {
                mark_failed(*s, "WebSocket pong exceeds outgoing queue")
                return false
            }
        case 10:
        }
        return true
    }
}

struct Target {
    address, host, path: string
    tls: bool
}

fun wire_limit(s: &Socket) -> int {
    return (s.message_limit > s.queued_limit ? s.message_limit : s.queued_limit) + 14
}

fun limits_ok(message_limit, queued_limit: int, timeout: f64) -> bool {
    return message_limit > 0 && message_limit <= MAX_LIMIT && queued_limit >= 128 && queued_limit <= MAX_LIMIT && timeout >= 0.001 && timeout <= 600
}

fun token(s: &string) -> bool {
    if s.len == 0 {
        return false
    }
    for i in 0..s.len {
        c := s[i]
        if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') {
            continue
        }
        if c >= 128 || !strings.contains("!#$%&'*+-.^_`|~", string(s[i..i + 1])) {
            return false
        }
    }
    return true
}

fun header_text(headers: &map[string, string]) -> string or string {
    result: string
    seen: map[string, bool]
    if headers.len > 64 {
        return fail "too many WebSocket headers"
    }
    for name, value in &headers {
        lower := strings.to_lower(name)
        if !token(name) || seen.has(lower) {
            return fail "invalid/duplicate WebSocket header name"
        }
        seen[lower] = true
        if lower == "host" || lower == "connection" || lower == "upgrade" || lower == "content-length" || lower == "transfer-encoding" || strings.starts(&lower, "sec-websocket-") {
            return fail "reserved WebSocket handshake header: {name}"
        }
        for i in 0..value.len {
            if value[i] == 127 || (value[i] < 32 && value[i] != 9) {
                return fail "control character in WebSocket header"
            }
        }
        result.push("{name}: {value}\r\n")
        if result.len > HEAD_LIMIT / 2 {
            return fail "WebSocket headers exceed limit"
        }
    }
    return ok result
}

fun protocol_text(protocols: &list[string]) -> string or string {
    result: string
    seen: map[string, bool]
    if protocols.len > 32 {
        return fail "too many WebSocket subprotocols"
    }
    for name in &protocols {
        if !token(name) || name.len > 128 || seen.has(name) {
            return fail "invalid/duplicate WebSocket subprotocol"
        }
        seen[name] = true
        if result != "" {
            result.push(",")
        }
        result.push(name)
        if result.len > 4096 {
            return fail "WebSocket subprotocol list exceeds 4096 bytes"
        }
    }
    return ok result
}

fun parse_url(url: &string) -> Target or string {
    result: Target
    if strings.starts(url, "wss://") {
        result.tls = true
    }
    else if !strings.starts(url, "ws://") {
        return fail "адрес — ws://… или wss://…, а здесь «{url}»"
    }
    if url.len > 8192 || strings.contains(url, "#") {
        return fail "WebSocket URL is oversized or contains a fragment"
    }
    for i in 0..url.len {
        if url[i] <= 32 || url[i] == 127 {
            return fail "control/space in WebSocket URL"
        }
    }
    offset := result.tls ? 6 : 5
    rest := url[offset..url.len]
    end := strings.index(rest, "/") or rest.len
    query := strings.index(rest, "?") or rest.len
    if query < end {
        end = query
    }
    authority := rest[0..end]
    if authority == "" || strings.contains(authority, "@") {
        return fail "WebSocket URL needs a host without userinfo"
    }
    result.host = authority.clone()
    result.path = end == rest.len ? "/".clone() : rest[end] == '?' ? "/{rest[end..rest.len]}".clone() : rest[end..rest.len].clone()
    host: string
    port := result.tls ? 443 : 80
    if authority[0] == '[' {
        closing := strings.index(authority, "]") or -1
        if closing <= 1 {
            return fail "invalid bracketed WebSocket host"
        }
        host = authority[0..closing + 1].clone()
        if closing + 1 < authority.len {
            if authority[closing + 1] != ':' {
                return fail "invalid WebSocket port"
            }
            switch result_value_4 in strings.parse_int(authority[closing + 2..authority.len]) {
            case fail:
                bad := result_value_4

                return fail bad

            case ok:
                parsed := result_value_4
                port = parsed
            }
        }
    } else {
        colon := strings.index(authority, ":") or -1
        host = (colon >= 0 ? authority[0..colon] : authority).clone()
        if colon >= 0 {
            switch result_value_5 in strings.parse_int(authority[colon + 1..authority.len]) {
            case fail:
                bad := result_value_5

                return fail bad

            case ok:
                parsed := result_value_5
                port = parsed
            }
        }
        if strings.contains(&host, ":") || strings.contains(&host, "[") || strings.contains(&host, "]") {
            return fail "IPv6 WebSocket host needs brackets"
        }
    }
    if host == "" || port < 1 || port > 65535 {
        return fail "invalid WebSocket host/port"
    }
    result.address = "{host}:{port}".clone()
    return ok result
}

fun valid_code(code: int) -> bool {
    return code >= 3000 && code <= 4999 || code == 1000 || code == 1001 || code == 1002 || code == 1003 || (code >= 1007 && code <= 1014)
}

fun utf8(data: &string) -> bool {
    i := 0
    for i < data.len {
        c := int(data[i])
        count := 0
        value := 0
        minimum := 0
        if c < 128 {
            i += 1
            continue
        }
        if c >= 194 && c <= 223 {
            count = 2
            value = c & 31
            minimum = 128
        }
        else if c >= 224 && c <= 239 {
            count = 3
            value = c & 15
            minimum = 2048
        }
        else if c >= 240 && c <= 244 {
            count = 4
            value = c & 7
            minimum = 65536
        }
        else {
            return false
        }
        if count > data.len - i {
            return false
        }
        for k in 1..count {
            byte := int(data[i + k])
            if (byte & 192) != 128 {
                return false
            }
            value = value << 6 | (byte & 63)
        }
        if value < minimum || value > 1114111 || (value >= 55296 && value <= 57343) {
            return false
        }
        i += count
    }
    return true
}

fun offered(protocols: &list[string], name: &string) -> bool {
    for protocol in &protocols {
        if protocol == name {
            return true
        }
    }
    return false
}

fun has_token(value, name: &string) -> bool {
    for part in &strings.split(value, ",") {
        if strings.to_lower(strings.trim(part)) == name {
            return true
        }
    }
    return false
}

fun has_protocol(value, name: &string) -> bool {
    for part in &strings.split(value, ",") {
        if strings.trim(part) == name {
            return true
        }
    }
    return false
}

fun bytes(value: &string, first, last: int) -> string {
    unsafe {
        return value[first..last].clone()
    }
}

fun accept_of(key: &string) -> string {
    return crypto.base64(crypto.sha1("{key}{GUID}"))
}

fun parse_headers(lines: &list[string]) -> map[string, string] or string {
    result: map[string, string]
    for i in 1..lines.len {
        line := &lines[i]
        colon := strings.index(line, ":") or -1
        if colon <= 0 || !token(line[0..colon]) {
            return fail "invalid WebSocket HTTP header"
        }
        name := strings.to_lower(line[0..colon])
        value := strings.trim(line[colon + 1..line.len])
        for k in 0..value.len {
            if value[k] == 127 || (value[k] < 32 && value[k] != 9) {
                return fail "control character in WebSocket HTTP header"
            }
        }
        if result.has(name) {
            if strings.starts(&name, "sec-websocket-") || name == "upgrade" || name == "host" {
                return fail "duplicate WebSocket handshake header"
            }
            result[name].push(",")
            result[name].push(value)
        } else {
            result[name] = value.clone()
        }
    }
    return ok result
}
when build.os == "web" || build.os == "windows" {
    pub fun listen(addr: &string, protocols: &list[string] = {}, message_limit: int = DEFAULT_LIMIT, queued_limit: int = DEFAULT_LIMIT, timeout: f64 = 30) -> Server or string {
        return fail "ws.listen is unavailable on this platform; WebSocket clients are supported"
    }

    pub fun port(s: &Server) -> int {
        return 0
    }

    pub fun accept(s: *Server) -> Socket? {
        return none
    }

    pub fun poll(s: *Server) -> list[Socket] {
        return {}
    }

    pub fun close(s: *Server) {
        s.unavailable = false
    }
} else {
    pub fun listen(addr: &string, protocols: &list[string] = {}, message_limit: int = DEFAULT_LIMIT, queued_limit: int = DEFAULT_LIMIT, timeout: f64 = 30) -> Server or string {
        if !limits_ok(message_limit, queued_limit, timeout) {
            return fail "invalid WebSocket listener limits"
        }
        _ = protocol_text(protocols)?
        listener := net.listen(addr)?
        return ok Server{lis: listener, protocols: protocols.clone(), message_limit: message_limit, queued_limit: queued_limit, timeout: timeout, live: true}
    }

    pub fun port(s: &Server) -> int {
        return net.port(s.lis)
    }

    pub fun accept(s: *Server) -> Socket? {
        shake(*s)
        return s.ready.pop()
    }

    pub fun poll(s: *Server) -> list[Socket] {
        shake(*s)
        return s.ready.take()
    }

    @drop
    fun drop_server(s: *Server) {
        close(*s)
    }

    pub fun close(s: *Server) {
        if !s.live {
            return
        }
        for p in *s.pending {
            release_socket(*p)
        }
        for p in *s.ready {
            close(*p, 1001, "server shutdown")
        }
        s.pending.clear()
        s.ready.clear()
        net.close(s.lis)
        s.lis = net.empty_listener()
        s.live = false
    }

    fun shake(s: *Server) {
        if !s.live {
            return
        }
        for s.pending.len + s.ready.len < 128 {
            conn := net.accept(s.lis) or break
            socket: Socket = {native: {conn: conn}, live: true, server: true, message_limit: s.message_limit, queued_limit: s.queued_limit, deadline: time.now() + i64(s.timeout * 1000000000)}
            if !net.set_limits(conn, HEAD_LIMIT + wire_limit(&socket), HEAD_LIMIT) {
                release_socket(*socket)
                continue
            }
            s.pending.push(socket)
        }
        i := 0
        for i < s.pending.len {
            st := net.state(s.pending[i].native.conn)
            net.recv_into(s.pending[i].native.conn, *s.pending[i].raw)
            if s.pending[i].raw.len > HEAD_LIMIT + wire_limit(s.pending[i]) {
                _ = s.pending.remove(i)
                continue
            }
            end := strings.index(s.pending[i].raw, "\r\n\r\n") or -1
            if end > HEAD_LIMIT {
                _ = s.pending.remove(i)
                continue
            }
            if end < 0 {
                if s.pending[i].raw.len > HEAD_LIMIT || st == net.State.Closed || st == net.State.Failed || time.now() > s.pending[i].deadline {
                    _ = s.pending.remove(i)
                }
                else {
                    i += 1
                }
                continue
            }
            lines := strings.split(s.pending[i].raw[0..end], "\r\n")
            headers: map[string, string]
            switch result_value_6 in parse_headers(&lines) {
            case ok:
                value := result_value_6
                headers = value
            case fail:
                net.send(s.pending[i].native.conn, "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                net.close(s.pending[i].native.conn)
                s.pending[i].live = false
                _ = s.pending.remove(i)
                continue
            }
            key := headers.get("sec-websocket-key") or ""
            decoded := crypto.unbase64(key) or ""
            if decoded.len != 16 || lines.len == 0 || !strings.starts(lines[0], "GET /") || !strings.ends(lines[0], " HTTP/1.1") || !headers.has("host") || (headers.get("sec-websocket-version") or "") != "13" || strings.to_lower(headers.get("upgrade") or "") != "websocket" || !has_token(headers.get("connection") or "", "upgrade") {
                net.send(s.pending[i].native.conn, "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                net.close(s.pending[i].native.conn)
                s.pending[i].live = false
                _ = s.pending.remove(i)
                continue
            }
            chosen: string
            for candidate in &s.protocols {
                if has_protocol(headers.get("sec-websocket-protocol") or "", candidate) {
                    chosen = candidate.clone()
                    break
                }
            }
            reply := "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept_of(key)}\r\n".clone()
            if chosen != "" {
                reply.push("Sec-WebSocket-Protocol: {chosen}\r\n")
            }
            reply.push("\r\n")
            net.send(s.pending[i].native.conn, &reply)
            s.pending[i].selected = chosen
            s.pending[i].raw = bytes(s.pending[i].raw, end + 4, s.pending[i].raw.len)
            s.pending[i].state = 1
            _ = net.set_limits(s.pending[i].native.conn, wire_limit(s.pending[i]), s.queued_limit)
            next := s.pending.remove(i)
            s.ready.push(next)
        }
    }
}
