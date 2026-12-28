// std:http: owned, bounded HTTP clients; POSIX servers.
package http

import (
    codec "std:json"
    "std:strings"
    "std:time"
    uri "std:url"
)

pub struct Response {
    pub status: int
    pub headers: map[string, string]
    pub body: string
}

when build.os == "web" || build.os == "windows" {
    struct Transport {
        id: u64
    }
    pub struct Incoming {
        pub method, path: string
        pub params: map[string, string]
        pub query_pairs: list[uri.Pair]
        pub headers: map[string, string]
        pub body: string
    }
    pub struct Server {
        unsupported: bool
    }

    @safe extern fun k_client_http_start(method, url, headers, body: &string, byte_limit, timeout_ms: int, credentials: bool) -> u64

    @safe extern fun k_client_http_state(id: u64) -> int

    @safe extern fun k_client_http_status(id: u64) -> int

    @safe extern fun k_client_http_body(id: u64) -> string

    @safe extern fun k_client_http_headers(id: u64) -> string

    @safe extern fun k_client_http_error(id: u64) -> string

    @safe extern fun k_client_http_received(id: u64) -> int

    @safe extern fun k_client_http_total(id: u64) -> int

    @safe extern fun k_client_http_cancel(id: u64)

    @safe extern fun k_client_http_release(id: u64)

    @safe extern fun k_client_http_set_limit(id: u64, bytes: int) -> bool

    @safe extern fun k_client_http_set_timeout(id: u64, timeout_ms: int) -> bool

    @safe extern fun k_client_wait()
} else {
    import "std:net"
    import "std:temp"
    struct Transport {
        conn: net.Conn
    }
    pub struct Incoming {
        pub method, path: string
        pub params: map[string, string]
        pub query_pairs: list[uri.Pair]
        pub headers: map[string, string]
        pub body: string
        conn: net.Conn
    }
    pub struct Server {
        lis: net.Listener
        peers: list[Peer]
    }
    struct Peer {
        conn: net.Conn
        raw: string
        since: i64
        at, scanned, body_at, size: int
        pending: Incoming?
        reuse: bool
    }
}

fun empty_transport() -> Transport {
    when build.os == "web" || build.os == "windows" {
        return {}
    }
    else {
        return {
            conn: net.empty_conn()
        }
    }
}

pub struct Request {
    transport: Transport
    raw: string
    limit, outgoing, received, total, state: int
    fail: string?
    started: i64
    timeout: f64
    head: bool
}

// A consumed, inactive request for explicit deferred initialization.
pub fun empty_request() -> Request {
    return {
        transport: empty_transport(), state: 2
    }
}
const HEAD_MAX = 65536
const BODY_MAX = 67108864
const LIMIT_MAX = 268435456
const WIRE_EXTRA = 131072
const IDLE = 30.0
const HEX = "0123456789ABCDEF"

struct Url {
    tls: bool
    host, port, authority, address, path, full: string
}

struct HeaderBlock {
    text: string
    user_agent: bool
}

fun token(value: &string) -> bool {
    if value.len == 0 {
        return false
    }
    for i in 0..value.len {
        b := value[i]
        if (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') {
            continue
        }
        punctuation := false
        for mark in &"!#$%&'*+-.^_`|~" {
            if mark == rune(b) {
                punctuation = true
                break
            }
        }
        if !punctuation {
            return false
        }
    }
    return true
}

fun header_value(value: &string) -> bool {
    for i in 0..value.len {
        if (value[i] < ' ' && value[i] != '\t') || value[i] == 127 {
            return false
        }
    }
    return true
}

fun managed_header(name: &string) -> bool {
    return name == "host" || name == "content-length" || name == "connection" || name == "transfer-encoding" || name == "accept-encoding" || name == "te" || name == "trailer" || name == "upgrade" || name == "expect" || name == "proxy-connection"
}

fun prepare_headers(content_type: &string, headers: &map[string, string]) -> HeaderBlock or string {
    result: HeaderBlock
    seen: map[string, bool]
    chosen_type := content_type.clone()
    explicit_type := false
    if headers.len > 256 {
        return fail "HTTP: more than 256 request headers"
    }
    for name, value in &headers {
        if !token(name) || !header_value(value) {
            return fail "HTTP: invalid header name or value"
        }
        lower := strings.to_lower(name)
        if seen.has(lower) {
            return fail "HTTP: duplicate header ignoring case: {name}"
        }
        seen[lower] = true
        if managed_header(&lower) {
            return fail "HTTP: header is managed by the transport: {name}"
        }
        if lower == "content-type" {
            chosen_type = value.clone()
            explicit_type = true
            continue
        }
        if name.len + value.len + 4 > HEAD_MAX - result.text.len {
            return fail "HTTP: request headers exceed 64 KiB"
        }
        result.text.push("{name}: {value}\r\n")
        if lower == "user-agent" {
            result.user_agent = true
        }
    }
    if !header_value(&chosen_type) {
        return fail "тип тела с переводом строки: «{chosen_type}»"
    }
    if explicit_type || chosen_type.len > 0 {
        if chosen_type.len + 16 > HEAD_MAX - result.text.len {
            return fail "HTTP: request headers exceed 64 KiB"
        }
        result.text.push("Content-Type: {chosen_type}\r\n")
    }
    return ok result
}

fun ipv4(value: &string) -> bool {
    parts := strings.split(value, ".")
    if parts.len != 4 {
        return false
    }
    for part in &parts {
        if part.len == 0 || part.len > 3 || (part.len > 1 && part[0] == '0') {
            return false
        }
        n := 0
        for i in 0..part.len {
            if part[i] < '0' || part[i] > '9' {
                return false
            }
            n = n * 10 + int(part[i] - '0')
        }
        if n > 255 {
            return false
        }
    }
    return true
}

fun ipv6(value: &string) -> bool {
    if value.len < 2 {
        return false
    }
    at, units := 0, 0
    compressed := false
    if value[0] == ':' {
        if value[1] != ':' {
            return false
        }
        compressed = true
        at = 2
        if at == value.len {
            return true
        }
    }
    for at < value.len {
        start := at
        for at < value.len && value[at] != ':' {
            at += 1
        }
        part := value[start..at]
        if strings.contains(part, ".") {
            if !ipv4(part) || at != value.len {
                return false
            }
            units += 2
        } else {
            if part.len < 1 || part.len > 4 {
                return false
            }
            for i in 0..part.len {
                if !((part[i] >= '0' && part[i] <= '9') || (part[i] >= 'a' && part[i] <= 'f') || (part[i] >= 'A' && part[i] <= 'F')) {
                    return false
                }
            }
            units += 1
        }
        if at == value.len {
            break
        }
        at += 1
        if at == value.len {
            return false
        }
        if value[at] == ':' {
            if compressed {
                return false
            }
            compressed = true
            at += 1
            if at == value.len {
                break
            }
        }
    }
    return compressed ? units < 8 : units == 8
}

fun clean_path(path: &string) -> string {
    result: string
    for i in 0..path.len {
        b := path[i]
        if b <= ' ' || b >= 127 || b == '\\' {
            result.push('%')
            result.push(HEX[int(b >> 4)])
            result.push(HEX[int(b & 15)])
        } else {
            result.push(b)
        }
    }
    return result
}

fun parse_url(url: &string) -> Url or string {
    result: Url
    fragment := strings.index(url, "#") or url.len
    clean := url[0..fragment]
    scheme_end := strings.index(clean, "://") or -1
    if scheme_end < 0 {
        return fail "адрес — http://… или https://…, а здесь «{url}»"
    }
    scheme := strings.to_lower(clean[0..scheme_end])
    if scheme != "http" && scheme != "https" {
        return fail "адрес — http://… или https://…, а здесь «{url}»"
    }
    if clean.len > HEAD_MAX {
        return fail "HTTP: URL exceeds 64 KiB"
    }
    result.tls = scheme == "https"
    rest := clean[scheme_end + 3..]
    split := rest.len
    for i in 0..rest.len {
        if rest[i] == '/' || rest[i] == '?' {
            split = i
            break
        }
    }
    authority := rest[0..split]
    if authority.len == 0 || strings.contains(authority, "@") {
        return fail "HTTP: empty host or unsupported URL userinfo"
    }
    port_text: string = ""
    bracketed := strings.starts(authority, "[")
    if bracketed {
        close := strings.index(authority, "]") or -1
        if close <= 1 {
            return fail "HTTP: invalid bracketed IPv6 address"
        }
        result.host = authority[1..close].clone()
        if !ipv6(result.host) {
            return fail "HTTP: invalid IPv6 literal"
        }
        if close + 1 < authority.len {
            if authority[close + 1] != ':' {
                return fail "HTTP: invalid text after IPv6 address"
            }
            port_text = authority[close + 2..].clone()
            if port_text == "" {
                return fail "HTTP: empty port"
            }
        }
    } else {
        colon := strings.index(authority, ":") or -1
        if colon >= 0 {
            result.host = authority[0..colon].clone()
            port_text = authority[colon + 1..].clone()
            if port_text == "" {
                return fail "HTTP: empty port"
            }
        } else {
            result.host = authority.clone()
        }
        if result.host.len == 0 || result.host.len > 253 {
            return fail "HTTP: invalid hostname"
        }
        for i in 0..result.host.len {
            b := result.host[i]
            if !((b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '-' || b == '_' || b == '.') {
                return fail "HTTP: invalid hostname; IPv6 must be bracketed"
            }
        }
    }
    port := result.tls ? 443 : 80
    if port_text != "" {
        if port_text.len > 5 {
            return fail "HTTP: invalid port"
        }
        port = 0
        for i in 0..port_text.len {
            if port_text[i] < '0' || port_text[i] > '9' {
                return fail "HTTP: port must be decimal"
            }
            port = port * 10 + int(port_text[i] - '0')
        }
        if port < 1 || port > 65535 {
            return fail "HTTP: port outside 1..65535"
        }
    }
    result.port = "{port}"
    host_text: string
    if bracketed {
        host_text = "[{result.host}]"
    }
    else {
        host_text = result.host.clone()
    }
    result.authority = host_text.clone()
    if port != (result.tls ? 443 : 80) {
        result.authority.push(":{port}")
    }
    result.address = "{host_text}:{port}"
    if split == rest.len {
        result.path = "/"
    }
    else if rest[split] == '/' {
        result.path = clean_path(rest[split..])
    }
    else {
        result.path = "/{clean_path(rest[split..])}"
    }
    result.full = "{scheme}://{result.authority}{result.path}"
    return ok result
}

fun timeout_milliseconds(seconds: f64) -> int {
    value := int(seconds * 1000)
    return value < 1 ? 1 : value
}

fun stop_transport(r: *Request) {
    when build.os == "web" || build.os == "windows" {
        if r.transport.id != 0 {
            k_client_http_cancel(r.transport.id)
            k_client_http_release(r.transport.id)
            r.transport.id = 0
        }
    } else {
        net.abort(r.transport.conn)
        r.transport.conn = net.empty_conn()
    }
}

fun failed(r: *Request, message: &string) -> Response or string {
    stop_transport(*r)
    r.raw = ""
    r.state = 2
    return fail message.clone()
}

pub fun request(method, url: &string, body: &string = "", content_type: &string = "", headers: &map[string, string] = {}, timeout: f64 = 30, max_bytes: int = 16777216, credentials: bool = false) -> Request {
    result: Request = {transport: empty_transport(), limit: max_bytes, started: time.now(), timeout: timeout, head: method == "HEAD"}
    if !token(method) || !(timeout > 0 && timeout <= 600) || max_bytes < 0 || max_bytes > LIMIT_MAX || body.len > LIMIT_MAX {
        result.state = 1
        result.fail = "HTTP: invalid method, timeout or byte limit"
        return result
    }
    target: Url
    switch result_value in parse_url(url) {
    case ok:
        value := result_value
        target = value
    case fail:
        reason := result_value
        result.state = 1
        result.fail = reason
        return result
    }
    block: HeaderBlock
    switch result_value_1 in prepare_headers(content_type, headers) {
    case ok:
        value := result_value_1
        block = value
    case fail:
        reason := result_value_1
        result.state = 1
        result.fail = reason
        return result
    }
    when build.os == "web" || build.os == "windows" {
        result.transport.id = k_client_http_start(method, target.full, block.text, body, max_bytes, timeout_milliseconds(timeout), credentials)
        if result.transport.id == 0 {
            result.state = 1
            result.fail = "HTTP: platform request could not start"
        }
    } else {
        head := "{method} {target.path} HTTP/1.1\r\nHost: {target.authority}\r\nAccept-Encoding: identity\r\nConnection: close\r\n"
        if !block.user_agent {
            head.push("User-Agent: kontur\r\n")
        }
        head.push(block.text)
        if body.len > 0 || method == "POST" || method == "PUT" {
            head.push("Content-Length: {body.len}\r\n")
        }
        head.push("\r\n")
        if head.len > HEAD_MAX {
            result.state = 1
            result.fail = "HTTP: request headers exceed 64 KiB"
            return result
        }
        result.outgoing = body.len + HEAD_MAX
        result.transport.conn = net.dial(target.address, tls: target.tls)
        if !net.set_limits(result.transport.conn, max_bytes + WIRE_EXTRA, result.outgoing) {
            stop_transport(*result)
            result.state = 1
            result.fail = "HTTP: could not set connection limits"
            return result
        }
        head.push(body)
        net.send(result.transport.conn, &head)
    }
    return result
}

pub fun get(url: &string, headers: &map[string, string] = {}, timeout: f64 = 30, max_bytes: int = 16777216, credentials: bool = false) -> Request {
    return request("GET", url, headers: headers, timeout: timeout, max_bytes: max_bytes, credentials: credentials)
}

pub fun post(url, body: &string, content_type: &string = "application/json", headers: &map[string, string] = {}, timeout: f64 = 30, max_bytes: int = 16777216, credentials: bool = false) -> Request {
    return request("POST", url, body, content_type, headers, timeout, max_bytes, credentials)
}

@drop
file fun drop_request(r: *Request) {
    stop_transport(*r)
}

pub fun cancel(r: *Request) {
    if r.state == 2 {
        return
    }
    stop_transport(*r)
    r.raw = ""
    r.fail = "HTTP request canceled"
    r.state = 1
}

pub fun set_limit(r: *Request, bytes: int) -> void or string {
    if bytes < 0 || bytes > LIMIT_MAX {
        return fail "HTTP body limit: 0..268435456"
    }
    if r.state == 2 {
        return fail "HTTP: request is already finished"
    }
    r.limit = bytes
    if r.state == 0 {
        when build.os == "web" || build.os == "windows" {
            if !k_client_http_set_limit(r.transport.id, bytes) {
                return fail "HTTP: could not update response limit"
            }
        } else {
            if r.raw.len > bytes + WIRE_EXTRA || !net.set_limits(r.transport.conn, bytes + WIRE_EXTRA - r.raw.len, r.outgoing) {
                stop_transport(*r)
                r.state = 1
                r.fail = "HTTP response exceeds byte limit"
                return fail "HTTP response exceeds byte limit"
            }
        }
    }
    return ok
}

pub fun set_timeout(r: *Request, seconds: f64) -> void or string {
    if !(seconds > 0 && seconds <= 600) {
        return fail "HTTP timeout: finite seconds in (0,600]"
    }
    if r.state == 2 {
        return fail "HTTP: request is already finished"
    }
    when build.os == "web" || build.os == "windows" {
        if r.state == 0 && !k_client_http_set_timeout(r.transport.id, timeout_milliseconds(seconds)) {
            return fail "HTTP: could not update timeout"
        }
    }
    r.started = time.now()
    r.timeout = seconds
    return ok
}

pub fun progress(r: &Request) -> int, int {
    if r.state == 2 {
        return r.received, r.total
    }
    when build.os == "web" || build.os == "windows" {
        if r.transport.id != 0 {
            return k_client_http_received(r.transport.id), k_client_http_total(r.transport.id)
        }
        return r.received, r.total
    } else {
        return response_progress(r.raw, r.head)
    }
}

pub fun done(r: *Request) -> (Response or string)? {
    if r.state == 2 {
        return none
    }
    if r.state == 1 {
        r.state = 2
        return fail r.fail.take() or "HTTP request failed"
    }
    if time.since(r.started) >= r.timeout {
        return failed(*r, "HTTP request timed out")
    }
    when build.os == "web" || build.os == "windows" {
        state := k_client_http_state(r.transport.id)
        r.received = k_client_http_received(r.transport.id)
        r.total = k_client_http_total(r.transport.id)
        if state == 1 {
            return none
        }
        if state != 2 {
            message := k_client_http_error(r.transport.id)
            return failed(*r, message == "" ? "HTTP platform request failed" : message)
        }
        response: Response = {status: k_client_http_status(r.transport.id), body: k_client_http_body(r.transport.id)}
        head := k_client_http_headers(r.transport.id)
        lines := strings.split(&head, "\r\n")
        first := lines.len > 0 && strings.starts(lines[0], "HTTP/") ? 1 : 0
        switch reason in read_headers(*response.headers, &lines, first) {
        case ok:
            {}
        case fail:
            stop_transport(*r)
            r.state = 2
            return fail reason
        }
        stop_transport(*r)
        r.state = 2
        if response.body.len > r.limit {
            return fail "HTTP body exceeds byte limit"
        }
        return ok response
    } else {
        remaining := r.limit + WIRE_EXTRA - r.raw.len
        if remaining < 0 || !net.set_limits(r.transport.conn, remaining, r.outgoing) {
            return failed(*r, "HTTP response exceeds byte limit")
        }
        read := net.recv_into(r.transport.conn, *r.raw)
        state := net.state(r.transport.conn)
        if read > remaining {
            return failed(*r, "HTTP response exceeds byte limit")
        }
        r.received, r.total = response_progress(r.raw, r.head)
        // Framing can complete before an unclean TLS EOF. A transport failure
        // never completes a close-delimited response successfully.
        if response := parse_response(r.raw, state == net.State.Closed, r.head, r.limit) {
            stop_transport(*r)
            r.raw = ""
            r.state = 2
            return response
        }
        if state == net.State.Failed {
            problem := net.error(r.transport.conn) or "HTTP transport failed"
            stop_transport(*r)
            r.raw = ""
            r.state = 2
            return fail problem
        }
        return none
    }
}

pub fun wait(r: *Request) -> Response or string {
    if r.state == 2 {
        return fail "HTTP response already consumed"
    }
    for {
        if response := done(*r) {
            return response
        }
        when build.os == "web" || build.os == "windows" {
            k_client_wait()
        } else {
            if task.stopping() {
                return failed(*r, "HTTP request cancelled")
            }
            net.wait_for(r.transport.conn, r.timeout - time.since(r.started))
        }
    }
}

fun read_header(headers: *map[string, string], line: &string) -> void or string {
    if line == "" {
        return ok
    }
    colon := strings.index(line, ":") or -1
    if colon < 1 || !token(line[0..colon]) || !header_value(line[colon + 1..]) {
        return fail "HTTP: malformed header"
    }
    name := strings.to_lower(line[0..colon])
    value := strings.trim(line[colon + 1..])
    if headers.has(name) && (name == "content-length" || name == "transfer-encoding") {
        return fail "HTTP: duplicate framing header"
    }
    if name == "connection" && headers.has(name) {
        headers[name].push(", ")
        headers[name].push(value)
    } else {
        headers[name] = value.clone()
    }
    return ok
}

fun read_headers(headers: *map[string, string], lines: &list[string], first: int = 1) -> void or string {
    if lines.len - first > 256 {
        return fail "HTTP: more than 256 response headers"
    }
    for i in first..lines.len {
        read_header(*headers, lines[i])?
    }
    return ok
}

fun content_length(value: &string) -> int or string {
    if value == "" {
        return fail "непонятная длина тела"
    }
    for i in 0..value.len {
        if value[i] < '0' || value[i] > '9' {
            return fail "непонятная длина тела"
        }
    }
    number := strings.parse_int(value)?
    return ok number
}

fun parse_hex(value: &string) -> int, bool {
    if value.len == 0 || value.len > 15 {
        return 0, false
    }
    result := 0
    for i in 0..value.len {
        byte := value[i]
        digit := 0
        if byte >= '0' && byte <= '9' {
            digit = int(byte - '0')
        }
        else if byte >= 'a' && byte <= 'f' {
            digit = int(byte - 'a') + 10
        }
        else if byte >= 'A' && byte <= 'F' {
            digit = int(byte - 'A') + 10
        }
        else {
            return 0, false
        }
        result = result * 16 + digit
    }
    return result, true
}

fun incomplete(closed: bool) -> (Response or string)? {
    if closed {
        return fail "ответ оборвался на середине"
    }
    return none
}

fun response_progress(raw: &string, head: bool) -> int, int {
    start := 0
    for round in 0..16 {
        relative := strings.index(raw[start..], "\r\n\r\n") or -1
        if relative < 0 {
            return 0, 0
        }
        end := start + relative
        lines := strings.split(raw[start..end], "\r\n")
        words := strings.fields(lines[0])
        if words.len < 2 {
            return 0, 0
        }
        status := strings.parse_int(words[1]) or 0
        start = end + 4
        if status >= 100 && status < 200 && status != 101 {
            continue
        }
        if head || status == 204 || status == 205 || status == 304 {
            return 0, 0
        }
        total := 0
        for i in 1..lines.len {
            colon := strings.index(lines[i], ":") or -1
            if colon > 0 && strings.to_lower(lines[i][0..colon]) == "content-length" {
                total = strings.parse_int(strings.trim(lines[i][colon + 1..])) or 0
            }
        }
        return raw.len - start, total
    }
    return 0, 0
}

fun parse_response(raw: &string, closed, head: bool, limit: int) -> (Response or string)? {
    start := 0
    for round in 0..16 {
        relative := strings.index(raw[start..], "\r\n\r\n") or -1
        if relative < 0 {
            if raw.len - start > HEAD_MAX {
                return fail "HTTP response headers exceed 64 KiB"
            }
            if closed {
                return fail "ответ оборвался: нет заголовков"
            }
            return none
        }
        end := start + relative
        if relative > HEAD_MAX {
            return fail "HTTP response headers exceed 64 KiB"
        }
        response: Response
        lines := strings.split(raw[start..end], "\r\n")
        words := strings.fields(lines[0])
        if words.len < 2 || (words[0] != "HTTP/1.1" && words[0] != "HTTP/1.0") || words[1].len != 3 {
            return fail "это не ответ HTTP: «{lines[0]}»"
        }
        status := content_length(words[1]) or -1
        if status < 100 || status > 599 {
            return fail "непонятный код ответа: «{words[1]}»"
        }
        response.status = status
        switch problem in read_headers(*response.headers, &lines) {
        case fail:

            return fail problem.take()

        case ok:
            at := end + 4
            if status >= 100 && status < 200 {
                if status == 101 {
                    return fail "HTTP upgrade requires std:ws"
                }
                start = at
                continue
            }
            length := -1
            if response.headers.has("content-length") {
                switch result_value_2 in content_length(response.headers["content-length"]) {
                case fail:
                    failure := result_value_2

                    return fail failure.take()

                case ok:
                    number := result_value_2
                    length = number
                }
            }
            if response.headers.has("transfer-encoding") && length >= 0 {
                return fail "HTTP: conflicting response framing"
            }
            if head || status == 204 || status == 205 || status == 304 {
                return ok response
            }
            if response.headers.has("transfer-encoding") {
                if strings.to_lower(strings.trim(response.headers["transfer-encoding"])) != "chunked" {
                    return fail "HTTP: unsupported transfer encoding"
                }
                for {
                    line_end := strings.index(raw[at..], "\r\n") or -1
                    if line_end < 0 {
                        return incomplete(closed)
                    }
                    size_text := raw[at..at + line_end]
                    if size_text.len > HEAD_MAX || !header_value(size_text) {
                        return fail "HTTP: invalid chunk size line"
                    }
                    semi := strings.index(size_text, ";") or size_text.len
                    size, valid := parse_hex(strings.trim(size_text[0..semi]))
                    if !valid {
                        return fail "непонятный размер куска: «{size_text}»"
                    }
                    at += line_end + 2
                    if size == 0 {
                        if raw.len - at < 2 {
                            return incomplete(closed)
                        }
                        if raw[at] == '\r' && raw[at + 1] == '\n' {
                            return ok response
                        }
                        trailers_end := strings.index(raw[at..], "\r\n\r\n") or -1
                        if trailers_end < 0 {
                            return incomplete(closed)
                        }
                        if trailers_end > HEAD_MAX {
                            return fail "HTTP: trailers exceed 64 KiB"
                        }
                        trailers: map[string, string]
                        trailer_lines := strings.split(raw[at..at + trailers_end], "\r\n")
                        switch read_headers(*trailers, &trailer_lines, 0) {
                        case ok:
                            {}
                        case fail:
                            return fail "HTTP: invalid trailers"
                        }
                        if trailers.has("content-length") || trailers.has("transfer-encoding") {
                            return fail "HTTP: invalid trailers"
                        }
                        return ok response
                    }
                    if size > limit - response.body.len {
                        return fail "HTTP body exceeds byte limit"
                    }
                    if size + 2 > raw.len - at {
                        return incomplete(closed)
                    }
                    if raw[at + size] != '\r' || raw[at + size + 1] != '\n' {
                        return fail "HTTP: invalid chunk terminator"
                    }
                    response.body.push(raw[at..at + size])
                    at += size + 2
                }
            }
            if length >= 0 {
                if length > limit {
                    return fail "HTTP body exceeds byte limit"
                }
                if length > raw.len - at {
                    return incomplete(closed)
                }
                response.body.push(raw[at..at + length])
                return ok response
            }
            if raw.len - at > limit {
                return fail "HTTP body exceeds byte limit"
            }
            if !closed {
                return none
            }
            response.body.push(raw[at..])
            return ok response
        }
    }
    return fail "HTTP: too many informational responses"
}

when build.os != "web" && build.os != "windows" {
    // --- сервер ---

    // Принимать запросы на «:порт» или «адрес:порт».
    pub fun listen(addr: &string, defer_accept: bool = false) -> Server or string {
        listener := net.listen(addr, defer_accept)?
        return ok Server{lis: listener}
    }

    pub fun port(s: &Server) -> int {
        return net.port(s.lis)
    }

    // Запросы, пришедшие целиком с прошлого раза (не ждёт). Ответ на каждый — respond.
    pub fun poll(s: *Server) -> list[Incoming] {
        out: list[Incoming]
        for {
            c := net.accept(s.lis) or break
            s.peers.push({conn: c, since: time.now()})
        }
        i := 0
        for i < s.peers.len {
            st := net.state(s.peers[i].conn)
            _ = recv_peer(*s.peers[i])
            q, status := parse_request(*s.peers[i], BODY_MAX)
            if status == 0 && time.since(s.peers[i].since) > IDLE {
                status = 408
            }
            if status != 0 {
                reject(s.peers[i].conn, status)
                net.close(s.peers[i].conn)
                drop_peer(*s.peers, i)
                continue
            }
            if got := q.take() {
                out.push(got)
                drop_peer(*s.peers, i)
                continue
            }
            if st != net.State.Open && st != net.State.Connecting {
                net.close(s.peers[i].conn)
                drop_peer(*s.peers, i)
                continue
            }
            i += 1
        }
        return out
    }

    fun drop_peer(ps: *list[Peer], i: int) {
        if last := ps.pop() {
            if i < ps.len {
                ps[i] = last
            }
        }
    }

    // Never parse a partial body as a second request. For fragmented headers
    // only the last three bytes can begin the next CRLF CRLF match.
    fun parse_request(peer: *Peer, max_body: int) -> Incoming?, int {
        if peer.body_at == 0 {
            start := peer.at + peer.scanned
            end := strings.index(peer.raw[start..], "\r\n\r\n") or -1
            if end < 0 {
                count := peer.raw.len - peer.at
                peer.scanned = count > 3 ? count - 3 : 0
                return none, count > HEAD_MAX + 3 ? 431 : 0
            }
            end += peer.scanned
            if end > HEAD_MAX {
                return none, 431
            }
            q := Incoming{conn: peer.conn}
            // Borrow each line while parsing the block. Only request fields
            // that survive the next receive need their own storage.
            count := 0
            for line in &strings.each_split(peer.raw[peer.at..peer.at + end], "\r\n") {
                if count == 0 {
                    fields := strings.empty_fields()
                    method := &strings.each_field(line, *fields) or ""
                    path := &strings.each_field(line, *fields) or ""
                    version := &strings.each_field(line, *fields) or ""
                    if !token(method) || path == "" || (version != "HTTP/1.1" && version != "HTTP/1.0") || strings.each_field(line, *fields) != none {
                        return none, 400
                    }
                    q.method = method.clone()
                    q.path = path.clone()
                    peer.reuse = version == "HTTP/1.1"
                } else {
                    if count > 256 {
                        return none, 400
                    }
                    switch read_header(*q.headers, line) {
                    case ok:
                        {}
                    case fail:
                        return none, 400
                    }
                }
                count += 1
            }
            if q.headers.has("transfer-encoding") {
                return none, q.headers.has("content-length") ? 400 : 501
            }
            if q.headers.has("expect") {
                return none, 417
            }
            size := 0
            if length := &q.headers.get("content-length") {
                size = content_length(length) or -1
                if size < 0 {
                    return none, 400
                }
                if size > max_body {
                    return none, 413
                }
            }
            if connection := &q.headers.get("connection") {
                for option in &strings.each_split(connection, ",") {
                    if strings.to_lower(strings.trim(option)) == "close" {
                        peer.reuse = false
                    }
                }
            }
            peer.body_at = end + 4
            peer.size = size
            peer.pending = q
        }
        at := peer.at + peer.body_at
        if peer.raw.len - at < peer.size {
            return none, 0
        }
        if got := peer.pending.take() {
            if peer.size > 0 {
                got.body.push(peer.raw[at..at + peer.size])
            }
            peer.at = at + peer.size
            peer.body_at = 0
            peer.scanned = 0
            return got, 0
        }
        return none, 400
    }

    fun recv_peer(peer: *Peer) -> int {
        if peer.at > 0 {
            if peer.at == peer.raw.len {
                peer.raw.clear()
            } else {
                peer.raw = peer.raw[peer.at..].clone()
            }
            peer.at = 0
        }
        return net.recv_into(peer.conn, *peer.raw)
    }

    fun reject(conn: &net.Conn, status: int) {
        net.send(conn, "HTTP/1.1 {status} {reason(status)}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
    }

    // Framing belongs to the transport. Invalid responses end the connection.
    fun send_reply(q: &Incoming, status: int, body, content_type: &string, headers: &map[string, string], keep_alive: bool) -> bool {
        head := response_head(status, body.len, content_type, headers, keep_alive) or ""
        if head == "" {
            net.send(q.conn, "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            return false
        }
        if q.method == "HEAD" || status == 204 || status == 205 || status == 304 {
            return net.send(q.conn, &head)
        } else if body.len <= 8192 {
            head.push(body)
            return net.send(q.conn, &head)
        }
        return net.send(q.conn, &head) && net.send(q.conn, body)
    }

    pub fun respond(q: &Incoming, status: int, body: &string, content_type: &string = "text/plain; charset=utf-8", headers: &map[string, string] = {}) {
        defer net.close(q.conn)
        _ = send_reply(q, status, body, content_type, headers, false)
    }

    pub fun send_response(q: &Incoming, response: &Response) {
        defer net.close(q.conn)
        _ = send_reply(q, response.status, response.body, "", response.headers, false)
    }

    pub fun close(s: *Server) {
        for p in &s.peers {
            net.close(p.conn)
        }
        s.peers.clear()
        net.close(s.lis)
    }
} else {
    pub fun listen(address: &string, defer_accept: bool = false) -> Server or string {
        return fail "HTTP server is unavailable on this platform"
    }

    pub fun port(server: &Server) -> int {
        return 0
    }

    pub fun poll(server: *Server) -> list[Incoming] {
        return {}
    }

    pub fun respond(q: &Incoming, status: int, body: &string, content_type: &string = "text/plain; charset=utf-8", headers: &map[string, string] = {}) {}

    pub fun send_response(q: &Incoming, response: &Response) {}

    pub fun close(server: *Server) {}
}

// Shared options, with no global state. A missing limit uses the default,
// while max_bytes: 0 allows only an empty response.
pub struct Client {
    pub headers: map[string, string]
    pub timeout: f64?
    pub max_bytes: int?
    pub credentials: bool
}

// Like request, with reusable options. Per-request headers override defaults
// case-insensitively. Each input still has to be unambiguous on its own.
pub fun start(client: &Client, method, url: &string, body: &string = "", content_type: &string = "", headers: &map[string, string] = {}) -> Request {
    timeout := client.timeout or 30.0
    limit := client.max_bytes or 16777216
    if headers.len == 0 {
        return request(method, url, body, content_type, client.headers, timeout, limit, client.credentials)
    }
    if client.headers.len == 0 {
        return request(method, url, body, content_type, headers, timeout, limit, client.credentials)
    }
    switch result in combined_headers(client.headers, headers) {
    case fail:
        return Request{transport: empty_transport(), state: 1, fail: result}
    case ok:
        return request(method, url, body, content_type, &result, timeout, limit, client.credentials)
    }
}

fun combined_headers(defaults, overrides: &map[string, string]) -> map[string, string] or string {
    merged: map[string, string]
    merge_headers(*merged, defaults)?
    merge_headers(*merged, overrides)?
    return ok merged
}

fun merge_headers(merged: *map[string, string], headers: &map[string, string]) -> void or string {
    if headers.len > 256 {
        return fail "HTTP: more than 256 request headers"
    }
    seen: map[string, bool]
    size := 0
    for name, value in &headers {
        size += name.len + value.len + 4
        if size > HEAD_MAX || !token(name) || !header_value(value) {
            return fail "HTTP: oversized or invalid request header"
        }
        lower := strings.to_lower(name)
        if seen.has(lower) {
            return fail "HTTP: duplicate header ignoring case"
        }
        seen[lower] = true
        merged[lower] = value.clone()
    }
    return ok
}

// HTTP status codes (including 4xx and 5xx) are normal responses here.
pub fun fetch(url: &string, method: &string = "GET", body: &string = "", content_type: &string = "", headers: &map[string, string] = {}, client: &Client = {}) -> Response or string {
    pending := start(client, method, url, body, content_type, headers)
    return wait(*pending)
}

// Decode the body independently of status. The result owns its data.
pub fun read_json[T](response: &Response) -> T or string {
    value: T
    codec.decode(response.body, *value)?
    return ok value
}

pub fun read_json[T](incoming: &Incoming) -> T or string {
    value: T
    codec.decode(incoming.body, *value)?
    return ok value
}

fun successful_json[T](response: &Response) -> T or string {
    if response.status < 200 || response.status >= 300 {
        return fail "HTTP {response.status}"
    }
    value: T = read_json(response)?
    return ok value
}

pub fun get_json[T](url: &string, client: &Client = {}, headers: &map[string, string] = {}) -> T or string {
    response := fetch(url, client: client, headers: headers)?
    value: T = successful_json(&response)?
    return ok value
}

pub fun post_json[Q, R](url: &string, value: &Q, client: &Client = {}, headers: &map[string, string] = {}) -> R or string {
    response := fetch(url, method: "POST", body: codec.encode(value), content_type: "application/json", client: client, headers: headers)?
    result: R = successful_json(&response)?
    return ok result
}

fun response_head(status, body_size: int, content_type: &string, headers: &map[string, string], keep_alive: bool) -> string or string {
    if status < 200 || status > 599 {
        return fail "HTTP: expected a final response status"
    }
    block := prepare_headers(content_type, headers)?
    head := "HTTP/1.1 {status} {reason(status)}\r\n"
    head.push(block.text)
    if status != 204 && status != 304 {
        length := status == 205 ? 0 : body_size
        head.push("Content-Length: {length}\r\n")
    }
    head.push(keep_alive ? "\r\n" : "Connection: close\r\n\r\n")
    if head.len > HEAD_MAX {
        return fail "HTTP: response headers exceed 64 KiB"
    }
    return ok head
}

fun reason(status: int) -> string {
    switch status {
    case 200:
        return "OK"
    case 201:
        return "Created"
    case 202:
        return "Accepted"
    case 204:
        return "No Content"
    case 205:
        return "Reset Content"
    case 206:
        return "Partial Content"
    case 301:
        return "Moved Permanently"
    case 302:
        return "Found"
    case 304:
        return "Not Modified"
    case 400:
        return "Bad Request"
    case 401:
        return "Unauthorized"
    case 403:
        return "Forbidden"
    case 404:
        return "Not Found"
    case 405:
        return "Method Not Allowed"
    case 408:
        return "Request Timeout"
    case 413:
        return "Content Too Large"
    case 414:
        return "URI Too Long"
    case 415:
        return "Unsupported Media Type"
    case 417:
        return "Expectation Failed"
    case 422:
        return "Unprocessable Content"
    case 429:
        return "Too Many Requests"
    case 431:
        return "Request Header Fields Too Large"
    case 500:
        return "Internal Server Error"
    case 501:
        return "Not Implemented"
    case 503:
        return "Service Unavailable"
    }
    return "Status"
}

// One request in, one owned Response out. Routes belong to the caller.
pub struct Router {
    routes: list[Route]
}

struct Segment {
    key, literal: string
}

struct Route {
    method: string
    parts: list[Segment]
    specificity: int
    handler: fun(&Incoming) -> Response
}

const MAX_SEGMENTS = 128

pub fun text(body: &string, status: int = 200, content_type: &string = "text/plain; charset=utf-8") -> Response {
    reply := Response{status: status, body: body.clone()}
    reply.headers["content-type"] = content_type.clone()
    return reply
}

pub fun json[T](value: &T, status: int = 200) -> Response {
    reply := Response{status: status, body: codec.encode(value)}
    reply.headers["content-type"] = "application/json"
    return reply
}

fun find_header(headers: &map[string, string], name: &string) -> string? {
    lower := strings.to_lower(name)
    if value := &headers.get(lower) {
        return value.clone()
    }
    for key, value in &headers {
        if strings.to_lower(key) == lower {
            return value.clone()
        }
    }
    return none
}

pub fun header(q: &Incoming, name: &string) -> string? {
    return find_header(q.headers, name)
}

pub fun header(response: &Response, name: &string) -> string? {
    return find_header(response.headers, name)
}

pub fun param(q: &Incoming, name: &string) -> string? {
    if value := &q.params.get(name) {
        return value.clone()
    }
    return none
}

// First value, including an explicitly empty value. All values and repeated
// keys remain available in q.query_pairs in their original order.
pub fun query(q: &Incoming, name: &string) -> string? {
    for pair in &q.query_pairs {
        if pair.key == name {
            return pair.value.clone()
        }
    }
    return none
}

fun valid_key(name: &string) -> bool {
    for i in 0..name.len {
        b := name[i]
        if b != '_' && !(b >= 'A' && b <= 'Z') && !(b >= 'a' && b <= 'z') && !(i > 0 && b >= '0' && b <= '9') {
            return false
        }
    }
    return name.len != 0
}

fun accepts(method, actual: &string) -> bool {
    return method == "" || method == actual || (method == "GET" && actual == "HEAD")
}

// A segment matches either a literal or a nonempty value. If two routes
// overlap, one must be a strict subset of the other (including the method).
fun conflict(a, b: &Route) -> bool {
    if a.parts.len != b.parts.len {
        return false
    }
    narrower := !accepts(a.method, b.method)
    wider := !accepts(b.method, a.method)
    if narrower && wider {
        return false
    }
    for i in 0..a.parts.len {
        x := &a.parts[i]
        y := &b.parts[i]
        if x.key == "" && y.key == "" {
            if x.literal != y.literal {
                return false
            }
        } else if x.key == "" {
            if x.literal == "" {
                return false
            }
            narrower = true
        } else if y.key == "" {
            if y.literal == "" {
                return false
            }
            wider = true
        }
    }
    return narrower == wider
}

fun valid_path(path: &string) -> bool {
    if path.len == 0 || path[0] != '/' || path.len > HEAD_MAX {
        return false
    }
    for i in 0..path.len {
        if path[i] <= ' ' || path[i] == 127 || path[i] == '#' || path[i] == '?' {
            return false
        }
    }
    return true
}

// Patterns are exact paths, optionally preceded by a method. Split first,
// then unescape each segment once so that %2F cannot add a segment.
pub fun handle(router: *Router, pattern: &string, handler: fun(&Incoming) -> Response) -> void or string {
    if pattern.len > HEAD_MAX {
        return fail "HTTP: route pattern too long"
    }
    route := Route{handler: handler}
    at := 0
    if !strings.starts(pattern, "/") {
        for at < pattern.len && pattern[at] != ' ' && pattern[at] != '\t' {
            at += 1
        }
        if !token(pattern[..at]) {
            return fail "HTTP: invalid route method"
        }
        route.method = pattern[..at].clone()
        route.specificity = route.method == "HEAD" ? 2 : 1
        for at < pattern.len && (pattern[at] == ' ' || pattern[at] == '\t') {
            at += 1
        }
    }
    path := &pattern[at..]
    if !valid_path(path) {
        return fail "HTTP: expected a path beginning with /"
    }
    names: map[string, bool]
    for part in &strings.each_split(path[1..], "/") {
        if route.parts.len >= MAX_SEGMENTS {
            return fail "HTTP: too many route segments"
        }
        if part.len >= 2 && part[0] == '{' && part[part.len - 1] == '}' {
            key := &part[1..part.len - 1]
            if !valid_key(key) || names.has(key) {
                return fail "HTTP: invalid or repeated route parameter"
            }
            names[key] = true
            route.parts.push({key: key.clone()})
        } else {
            if strings.contains(part, r"{") || strings.contains(part, r"}") {
                return fail "HTTP: a parameter must occupy an entire segment"
            }
            route.parts.push({literal: uri.decode_percent(part)?})
            route.specificity += 1
        }
    }
    for other in &router.routes {
        if conflict(&route, other) {
            return fail "HTTP: duplicate or ambiguous route {pattern}"
        }
    }
    router.routes.push(route)
    return ok
}

fun matches(route: &Route, path: &list[string]) -> bool {
    if path.len != route.parts.len {
        return false
    }
    for i in 0..path.len {
        if route.parts[i].key == "" {
            if path[i] != route.parts[i].literal {
                return false
            }
        } else if path[i].len == 0 {
            return false
        }
    }
    return true
}

fun route_request(router: &Router, q: *Incoming) -> Response {
    end := strings.index(q.path, "?") or q.path.len
    if !token(q.method) || !valid_path(q.path[..end]) || q.path.len > HEAD_MAX || strings.contains(q.path, "#") {
        return text("Bad Request", 400)
    }
    path: list[string]
    for part in &strings.each_split(q.path[1..end], "/") {
        if path.len == MAX_SEGMENTS {
            return text("URI Too Long", 414)
        }
        decoded := uri.decode_percent(part) or return text("Bad Request", 400)
        path.push(decoded)
    }
    if end < q.path.len {
        for i in end + 1..q.path.len {
            if q.path[i] <= ' ' || q.path[i] == 127 {
                return text("Bad Request", 400)
            }
        }
        q.query_pairs = uri.query_parse(q.path[end + 1..], form: true, max_input: HEAD_MAX, max_pairs: 1024) or return text("Bad Request", 400)
    }
    winner := -1
    score := -1
    allowed: list[string]
    for i in 0..router.routes.len {
        route := &router.routes[i]
        if route.specificity <= score || !matches(route, &path) {
            continue
        }
        if accepts(route.method, q.method) {
            winner = i
            score = route.specificity
        } else if winner < 0 {
            allow(*allowed, route.method)
            if route.method == "GET" {
                allow(*allowed, "HEAD")
            }
        }
    }
    if winner < 0 {
        if allowed.len == 0 {
            return text("Not Found", 404)
        }
        reply := text("Method Not Allowed", 405)
        reply.headers["allow"] = strings.join(&allowed, ", ")
        return reply
    }
    match := &router.routes[winner]
    for i in 0..path.len {
        key := &match.parts[i].key
        if key != "" {
            q.params[key] = path[i].clone()
        }
    }
    return match.handler(q)
}

fun allow(methods: *list[string], name: &string) {
    for method in &methods {
        if method == name {
            return
        }
    }
    methods.push(name.clone())
}

// Exercise the same handler and routing rules without opening a socket.
pub fun dispatch(router: &Router, method, target: &string, body: &string = "", headers: &map[string, string] = {}) -> Response {
    incoming := Incoming{method: method.clone(), path: target.clone(), body: body.clone()}
    switch merge_headers(*incoming.headers, headers) {
    case fail:
        return text("Bad Request", 400)
    case ok:
        {}
    }
    response := route_request(router, *incoming)
    // Apply the same final status, header validation and length rules as
    // the socket transport, including the would-be body length on HEAD.
    head := response_head(response.status, response.body.len, "", response.headers, true) or return Response{status: 500}
    response.headers.clear()
    lines := strings.split(head[..head.len - 4], "\r\n")
    switch read_headers(*response.headers, &lines) {
    case fail:
        return Response{status: 500}
    case ok:
        {}
    }
    if method == "HEAD" || response.status == 204 || response.status == 205 || response.status == 304 {
        response.body = ""
    }
    return response
}

// Run only the requests already available. Never wait for the next client.
pub fun serve_pending(server: *Server, router: &Router) -> int {
    incoming := poll(*server)
    for q in *incoming {
        response := route_request(router, *q)
        send_response(q, &response)
    }
    return incoming.len
}

when build.os != "web" && build.os != "windows" {
    // A worker owns one connection at a time. It never blocks the accept loop
    // reading a slow client's request, nor can two responses cross on a socket.
    fun serve_connection(conn: &net.Conn, router: &Router, timeout: f64, max_body: int, keep_alive: bool) {
        defer net.close(conn)
        peer := Peer{conn: conn, since: time.now()}
        for !task.stopping() {
            if time.since(peer.since) >= timeout {
                if peer.raw.len > peer.at {
                    reject(conn, 408)
                }
                return
            }
            if peer.raw.len == peer.at {
                _ = recv_peer(*peer)
            }
            incoming, status := parse_request(*peer, max_body)
            if status != 0 {
                reject(conn, status)
                return
            }
            if q := incoming.take() {
                reply := route_request(router, *q)
                again := keep_alive && peer.reuse
                if !send_reply(&q, reply.status, reply.body, "", reply.headers, again) || !again {
                    return
                }
                temp.reset()
                peer.since = time.now()
                continue
            }
            remaining := timeout - time.since(peer.since)
            if remaining <= 0 {
                if peer.raw.len > peer.at {
                    reject(conn, 408)
                }
                return
            }
            if peer.raw.len != peer.at && recv_peer(*peer) > 0 {
                continue
            }
            if net.state(conn) != net.State.Open {
                return
            }
            net.wait_for(conn, remaining)
        }
    }

    fun worker(first: net.Conn, inbox: &chan[net.Conn], routes: &shared[Router], timeout: f64, max_body: int, keep_alive: bool) {
        serve_connection(first, routes, timeout, max_body, keep_alive)
        temp.reset()
        for conn in &inbox {
            serve_connection(conn, routes, timeout, max_body, keep_alive)
            temp.reset()
        }
    }

    // Prefer an idle worker. Grow on demand up to the connection limit,
    // then leave the rest in the OS accept queue. A cancelled handoff still
    // owns its connection and must close it.
    fun dispatch_connection(inbox: &chan[net.Conn], conn: &net.Conn, wait_for_worker: bool) -> bool {
        if wait_for_worker {
            select {
            case inbox.send(conn):
                return true
            }
        } else {
            select {
            case inbox.send(conn):
                return true
            default:
                {}
            }
        }
        return false
    }
}

// Own both values so task http.serve(...) needs no wrapper. A caller that
// wants to stop a serving task can keep a server clone and call close on it.
pub fun serve(server: Server, router: Router, max_connections: int = 1024, timeout: f64 = IDLE, max_body: int = BODY_MAX, keep_alive: bool = true) -> void or string {
    when build.os != "web" && build.os != "windows" {
        defer close(*server)
        if server.peers.len != 0 || net.state(server.lis) != net.State.Open {
            return fail "HTTP: expected a listening server without pending polls"
        }
        if !(timeout > 0 && timeout <= 600) || max_body < 0 || max_body > BODY_MAX || max_connections < 1 || max_connections > 65536 {
            return fail "HTTP: invalid server limits"
        }
        routes := shared[Router](router)
        inbox := chan[net.Conn](0)
        started := 0
        group {
            for !task.stopping() {
                if conn := net.accept(server.lis) {
                    full := started == max_connections
                    if !dispatch_connection(&inbox, conn, full) {
                        if full || task.stopping() {
                            net.close(conn)
                            break
                        }
                        task worker(conn, &inbox, &routes, timeout, max_body, keep_alive)
                        started += 1
                    }
                    continue
                }
                if net.state(server.lis) != net.State.Open {
                    break
                }
                net.wait(server.lis)
            }
            inbox.close()
        }
        if net.state(server.lis) == net.State.Failed {
            return fail "HTTP: listener failed"
        }
        return ok
    } else {
        return fail "HTTP server is unavailable on this platform"
    }
}

pub fun listen_and_serve(address: string, router: Router, max_connections: int = 1024, timeout: f64 = IDLE, max_body: int = BODY_MAX, keep_alive: bool = true, defer_accept: bool = false) -> void or string {
    server := listen(&address, defer_accept)?
    return serve(server, router, max_connections, timeout, max_body, keep_alive)
}
