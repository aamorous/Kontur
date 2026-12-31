// std:net supports TCP with optional TLS and UDP. Sockets run in the background.
// Poll without blocking each frame, or call wait to suspend the current task.
// Other tasks can use the worker thread while this one waits.
//   c := net.dial("example.com:443", tls: true)
//   sent := net.send(&c, "...")
//   data := net.recv(&c)  // Poll once per frame. An empty string means no new bytes.
//   srv := net.listen(":7000")?
//   conn := net.accept(&srv) or break  // Inside the server's polling loop.
package net

import "std:binary"

const message_version = u8(1)
const header_size = 5
pub const default_max_message = 64 * 1024 * 1024 - header_size
const max_message = 512 * 1024 * 1024 - header_size

pub enum State {
    Connecting
    Open
    Closed
    Failed
}

// Copies of a socket retain the same lease. A borrow needs no retain.
// Only the last owner closes the socket, even when it came from accept.
struct HandleLease {
    id: i64
}

@drop
file fun release_socket(lease: *HandleLease) {
    if lease.id != 0 {
        k_net_close(lease.id)
    }
}

file fun connection(id: i64) -> Conn {
    return Conn{id: id, owner: shared[HandleLease]({id: id})}
}

// TCP connection.
pub struct Conn {
    id: i64
    owner: shared[HandleLease]
}

// A blocking TCP stream owns the socket and closes it when dropped.
pub struct Stream {
    handle: i64
    pending: string
    pending_at: int
}

// Server socket for accepting connections.
pub struct Listener {
    id: i64
    owner: shared[HandleLease]
}

// Closed values let callers defer connecting or listening.
// The internal ID stays private. No OS resources are allocated.
pub fun empty_conn() -> Conn {
    return Conn{
        id: 0
    }
}

pub fun empty_listener() -> Listener {
    return Listener{
        id: 0
    }
}

// UDP socket for sending to and receiving from multiple peers.
pub struct Udp {
    id: i64
    owner: shared[HandleLease]
}

// UDP datagram with the sender's address and payload.
pub struct Packet {
    pub from: string
    pub data: string
}

// Connect to "host:port" in the background. Connecting transitions to Open or Failed.
// Set tls: true for encryption and server certificate verification, as in HTTPS and WSS.
pub fun dial(addr: &string, tls: bool = false) -> Conn {
    return connection(k_net_dial(addr, tls))
}

// Move an open TCP socket into a blocking stream and close the old Conn.
pub fun stream(c: *Conn) -> Stream or string {
    failure: string
    pending: string
    handle := k_net_stream_take(c.id, *pending, *failure)
    if handle == 0 {
        return fail failure
    }
    c.id = 0
    c.owner = {}
    return ok Stream{handle: handle, pending: pending}
}

@drop
file fun release_stream(s: *Stream) {
    close(*s)
}

pub fun close(s: *Stream) {
    if s.handle != 0 {
        k_net_stream_close(s.handle)
        s.handle = 0
    }
}

// Send all bytes. A full socket buffer blocks the current OS thread.
pub fun send(s: *Stream, data: &string) -> void or string {
    if s.handle == 0 {
        return fail "net.send: stream is closed"
    }
    failure: string
    if !k_net_stream_send(s.handle, data, *failure) {
        return fail failure
    }
    return ok
}

// Send a regular file from its beginning, preserving byte order on this stream.
pub fun send_file(s: *Stream, path: &string) -> void or string {
    if s.handle == 0 {
        return fail "net.send_file: stream is closed"
    }
    failure: string
    if !k_net_stream_send_file(s.handle, path, *failure) {
        return fail failure
    }
    return ok
}

// Append count bytes. Keep any bytes already read in out if an error occurs.
pub fun read_exact(s: *Stream, out: *string, count: int) -> void or string {
    if s.handle == 0 {
        return fail "net.read_exact: stream is closed"
    }
    failure: string
    if !k_net_stream_read(s.handle, count, *out, *s.pending, *s.pending_at, *failure) {
        return fail failure
    }
    return ok
}

// Listen on ":port" for all local interfaces or bind to "address:port".
// For protocols where the client writes first, defer_accept asks Linux
// to wake the server when data arrives. Other systems may ignore this hint.
pub fun listen(addr: &string, defer_accept: bool = false) -> Listener or string {
    l: Listener = {id: k_net_listen(addr, defer_accept)}
    if k_net_state(l.id) == 3 {
        failure: string
        no_error := k_net_error_result(l.id, *failure)
        k_net_close(l.id)
        if !no_error {
            return fail failure
        }
        return fail "net.listen: transport failed without a message"
    }
    l.owner = shared[HandleLease]({id: l.id})
    return ok l
}

// Bind a UDP socket to ":port". Use ":0" to let the OS select a free port.
pub fun udp(addr: &string) -> Udp or string {
    u: Udp = {id: k_net_udp(addr)}
    if k_net_state(u.id) == 3 {
        failure: string
        no_error := k_net_error_result(u.id, *failure)
        k_net_close(u.id)
        if !no_error {
            return fail failure
        }
        return fail "net.udp: transport failed without a message"
    }
    u.owner = shared[HandleLease]({id: u.id})
    return ok u
}

pub fun state(c: &Conn) -> State {
    return State(k_net_state(c.id))
}

pub fun state(l: &Listener) -> State {
    return State(k_net_state(l.id))
}

// Failure reason, or none if the connection has not failed.
pub fun error(c: &Conn) -> string? {
    failure: string
    if !k_net_error_result(c.id, *failure) {
        return failure
    }
    return none
}

// Send strings as raw bytes and other values as typed frames.
@discardable
pub fun send[T](c: &Conn, data: &T) -> bool {
    return send_data(data, c)
}

fun send_data(data: &string, c: &Conn) -> bool {
    return k_net_send(c.id, data)
}

fun send_data[T](data: &T, c: &Conn) -> bool {
    return send_value(c, data)
}

// Write raw bytes in order and wait for the transport to accept them.
pub fun write_all(c: &Conn, data: &string) -> void or string {
    failure: string
    if !k_net_write_all(c.id, data, *failure) {
        return fail failure
    }
    return ok
}

// Like send for structs. Strings also get a length prefix here.
@discardable
pub fun send_value[T](c: &Conn, data: &T, prefix: u8? = none) -> bool {
    tag := -1
    if code := prefix {
        tag = int(code)
    }
    return binary.send_compact(data, int(c.id), tag, int(message_version), max_message)
}

// The optional first byte is part of the body. Build the short prefix
// separately so a large payload can be sent directly from the caller.
pub fun send_frame(c: &Conn, body: &string, prefix: u8? = none) -> bool {
    extra := prefix != none ? 1 : 0
    if body.len > max_message - extra || (body.len == 0 && extra == 0) {
        return false
    }
    count := body.len + extra
    header := u64(message_version) | (u64(count) << 8)
    if tag := prefix {
        header |= u64(tag) << 40
    }
    return k_net_send_prefixed(c.id, header, header_size + extra, body)
}

// Poll for bytes received since the last call. An empty string means no new data.
pub fun recv(c: &Conn) -> string {
    s: string
    k_net_recv(c.id, *s)
    return s
}

// Append bytes directly into out and return the number appended. A positive
// max_bytes bounds the read. Zero uses the usual recv poll limit.
@discardable
pub fun recv_into(c: &Conn, out: *string, max_bytes: int = 0) -> int {
    return k_net_recv_into(c.id, max_bytes, *out)
}

// Append exactly count bytes. Waiting suspends only the current task.
// If a read fails, leave previously received bytes in out.
pub fun read_exact(c: &Conn, out: *string, count: int) -> void or string {
    failure: string
    if !k_net_read_exact(c.id, count, *out, *failure, false, false) {
        return fail failure
    }
    return ok
}

fun recv_frame_body(c: &Conn, count: int) -> string or string {
    bytes: string
    failure: string
    if !k_net_read_exact(c.id, count, *bytes, *failure, true, false) {
        abort(c)
        return fail failure
    }
    return ok bytes
}

fun begin_frame(c: &Conn, max_bytes: int, window: int = 1) -> void or string {
    if max_bytes < 1 || max_bytes > max_message {
        return fail "net.receive: invalid size or allocation limit"
    }
    if !k_net_begin_receive(c.id, window) {
        return fail (error(c) or "net.receive: connection closed or already being read")
    }
    return ok
}

fun read_frame_size(c: &Conn, max_bytes: int) -> int or string {
    failure: string
    header := k_net_read_prefix(c.id, header_size, *failure)
    if header < 0 {
        if header == -2 {
            abort(c)
        }
        return fail failure
    }
    if (header & 255) != int(message_version) {
        abort(c)
        return fail "net.receive: unknown message version"
    }
    count := header >> 8
    if count == 0 || count > max_bytes {
        abort(c)
        return fail "net.receive: message size outside configured limit"
    }
    return ok count
}

fun read_claimed_frame(c: &Conn, max_bytes: int) -> string or string {
    count := read_frame_size(c, max_bytes)?
    return recv_frame_body(c, count)
}

pub fun receive_frame(c: &Conn, max_bytes: int = default_max_message) -> string or string {
    begin_frame(c, max_bytes)?
    defer k_net_end_receive(c.id)
    return read_claimed_frame(c, max_bytes)
}

// Wait for one frame. Additional complete frames cost no system call. Leave
// partial or invalid frames for the next receive, preserving stream order.
pub fun receive_ready(c: &Conn, limit: int = 32, max_bytes: int = 65536) -> list[string] or string {
    if limit < 1 || limit > 256 || max_bytes > 64 * 1024 * 1024 / limit {
        return fail "net.receive_ready: invalid batch limits"
    }
    begin_frame(c, max_bytes, limit)?
    defer k_net_end_receive(c.id)
    frames: list[string]
    frames.push(read_claimed_frame(c, max_bytes)?)
    ready: string
    if limit > 1 && k_net_take_ready_frames(c.id, message_version, max_bytes, limit - 1, *ready) {
        at := 0
        for at < ready.len {
            count := int(binary.read_u32_le(&ready, at + 1)?)
            at += header_size
            frames.push(ready[at..at + count].clone())
            at += count
        }
    }
    return ok frames
}

// Assemble a bounded write containing ordinary tagged messages.
pub fun append_tagged[T](frames: *string, tag: u8, value: &T) -> void or string {
    if !binary.append_compact(value, *frames, int(tag), int(message_version), 1024 * 1024) {
        return fail "net.append_tagged: outgoing batch exceeds 1 MiB"
    }
    return ok
}

fun exchange_size(c: &Conn, body: &string, prefix: u8?, max_bytes: int) -> int or string {
    if !send_frame(c, body, prefix) {
        return fail (error(c) or "net: connection closed or send limit exceeded")
    }
    return reply_size(c, max_bytes)
}

fun reply_size(c: &Conn, max_bytes: int) -> int or string {
    // Once sent, even cancellation before the first response byte leaves an
    // outstanding reply. It must never be consumed by the next caller.
    errdefer abort(c)
    return read_frame_size(c, max_bytes)
}

// Reserve the next incoming frame before adding the outgoing one to the socket.
pub fun exchange_frame(c: &Conn, body: &string, prefix: u8? = none, max_bytes: int = default_max_message) -> string or string {
    begin_frame(c, max_bytes)?
    defer k_net_end_receive(c.id)
    count := exchange_size(c, body, prefix, max_bytes)?
    return recv_frame_body(c, count)
}

// Exchange tagged frames. Only replace the tag on success. Read the reply
// payload into its final owner without cloning it to remove the tag.
pub fun exchange_tagged(c: &Conn, body: &string, tag: *u8, max_bytes: int = default_max_message) -> string or string {
    begin_frame(c, max_bytes)?
    defer k_net_end_receive(c.id)
    count := exchange_size(c, body, tag, max_bytes)?
    return tagged_body(c, *tag, count)
}

// A matching tag delivers a typed value. A different tag delivers only
// its raw payload so the caller can interpret protocol-specific errors.
pub fun exchange_value[T, R](c: &Conn, value: &T, tag: *u8, reply: *R, max_bytes: int = default_max_message, max_alloc: int = 512 * 1024 * 1024) -> string or string {
    if max_alloc < 0 {
        return fail "net.receive: invalid size or allocation limit"
    }
    begin_frame(c, max_bytes)?
    defer k_net_end_receive(c.id)
    if !send_value(c, value, prefix: tag) {
        return fail (error(c) or "net: connection closed or send limit exceeded")
    }
    count := reply_size(c, max_bytes)?
    code := read_tag(c)?
    if code == tag {
        read_value_body(c, *reply, count - 1, max_alloc)?
        return ok ""
    }
    payload := recv_frame_body(c, count - 1)?
    tag = code
    return ok payload
}

// One reader owns all replies. The peer still sees ordinary tagged frames.
// Do not wait for the transport to drain before reading, the peer may already
// be blocked sending replies. An unfinished batch makes the stream unusable.
pub fun exchange_values[Q, R](c: &Conn, values: &list[Q], tag: *u8, replies: *list[R], max_bytes: int = 65536, max_alloc: int = 262144) -> string or string {
    if values.len < 1 || values.len > 256 {
        return fail "net.exchange_values: expected 1 to 256 messages"
    }
    budget := 64 * 1024 * 1024 / values.len
    if max_bytes < 1 || max_bytes > budget || max_alloc < 0 || max_alloc > budget {
        return fail "net.exchange_values: invalid batch limits"
    }
    frames: string
    frames.reserve(values.len * 16)
    for value in &values {
        append_tagged(*frames, tag, value)?
    }
    begin_frame(c, max_bytes, values.len)?
    defer k_net_end_receive(c.id)
    errdefer abort(c)
    if !k_net_send(c.id, &frames) {
        return fail (error(c) or "net: connection closed or send limit exceeded")
    }
    rows: list[R]
    rows.reserve(values.len)
    // Reuse the sent buffer. A partial next frame stays on the socket.
    at := frames.len
    for i in 0..values.len {
        first := 0
        if at == frames.len {
            at = 0
            frames.clear()
            if i == 0 || !k_net_take_ready_frames(c.id, message_version, max_bytes, values.len - i, *frames) {
                count := read_frame_size(c, max_bytes)?
                failure: string
                if !k_net_read_exact(c.id, count, *frames, *failure, true, false) {
                    return fail failure
                }
                at = count
            }
        }
        if at < frames.len {
            count := int(binary.read_u32_le(&frames, at + 1)?)
            first = at + header_size
            at = first + count
        }
        code := frames[first]
        if code != tag {
            tag = code
            abort(c)
            return ok frames[first + 1..at].clone()
        }
        row: R
        binary.decode_compact(frames[first + 1..at], *row, max_alloc)?
        rows.push(row)
    }
    replies = rows
    return ok ""
}

fun read_tag(c: &Conn) -> u8 or string {
    failure: string
    prefix := k_net_read_prefix(c.id, 1, *failure)
    if prefix < 0 {
        abort(c)
        return fail failure
    }
    return ok u8(prefix)
}

fun tagged_body(c: &Conn, tag: *u8, count: int) -> string or string {
    prefix := read_tag(c)?
    payload := recv_frame_body(c, count - 1)?
    tag = prefix
    return ok payload
}

// The prefix is packed little-endian into a register. Reject redundant
// continuation groups and the gaps at each change of ULEB128 width.
fun matches_length(prefix, width, size: int) -> bool {
    left := size
    bits := prefix
    for _ in 1..width {
        if left < 128 || (bits & 255) != ((left & 127) | 128) {
            return false
        }
        left >>= 7
        bits >>= 8
    }
    return left < 128 && bits == left
}

// A large single string can go straight into its final allocation. The
// frame size determines the only possible minimal length prefix. Read no
// more than the frame, even for malformed lengths, and preserve the next
// frame on a codec or allocation error.
fun read_value_body[T](c: &Conn, value: *T, count, max_alloc: int) -> void or string {
    if binary.single_blob(*value) && count >= 4096 {
        width := 2
        boundary := 16384
        for count - width >= boundary {
            boundary *= 128
            width += 1
        }
        size := count - width
        failure: string
        prefix := k_net_read_prefix(c.id, width, *failure)
        if prefix < 0 {
            abort(c)
            return fail failure
        }
        if size > max_alloc || !matches_length(prefix, width, size) {
            // Keep the stream aligned without allocating the rejected size.
            remaining := size
            scratch: string
            for remaining > 0 {
                step := remaining < 16384 ? remaining : 16384
                scratch.clear()
                if !k_net_read_exact(c.id, step, *scratch, *failure, true, false) {
                    abort(c)
                    return fail failure
                }
                remaining -= step
            }
            return fail "binary: invalid message or limit exceeded"
        }
        payload := recv_frame_body(c, size)?
        binary.adopt_blob(*value, *payload)
        return ok
    }
    body := recv_frame_body(c, count)?
    return binary.decode_compact(body, *value, max_alloc)
}

// Wait for a complete message and decode it into the requested type.
pub fun receive[T](c: &Conn, value: *T, max_bytes: int = default_max_message, max_alloc: int = 512 * 1024 * 1024) -> void or string {
    if max_alloc < 0 {
        return fail "net.receive: invalid size or allocation limit"
    }
    begin_frame(c, max_bytes)?
    defer k_net_end_receive(c.id)
    count := read_frame_size(c, max_bytes)?
    return read_value_body(c, *value, count, max_alloc)
}

// Wait for data, connection or closure. Only the calling task waits.
pub fun wait(c: &Conn) {
    k_net_wait(c.id)
}

// Like wait, with a timeout in seconds capped at one day.
// After waking, check the state and remaining time again.
pub fun wait_for(c: &Conn, seconds: f64) {
    k_net_wait_for(c.id, seconds)
}

pub fun wait(l: &Listener) {
    k_net_wait(l.id)
}

pub fun wait(u: &Udp) {
    k_net_wait(u.id)
}

// Accept a pending connection or return none immediately.
pub fun accept(l: &Listener) -> Conn? {
    id := k_net_accept(l.id)
    if id == 0 {
        return none
    }
    return connection(id)
}

// The listening port, including the port assigned by the OS for listen(":0").
pub fun port(l: &Listener) -> int {
    return k_net_port(l.id)
}

pub fun port(u: &Udp) -> int {
    return k_net_port(u.id)
}

@discardable
pub fun send_to(u: &Udp, addr: &string, data: &string) -> bool {
    return k_net_send_to(u.id, addr, data)
}

// Receive a pending datagram or return none immediately.
pub fun recv_from(u: &Udp) -> Packet? {
    from: string
    data: string
    if k_net_recv_from(u.id, *from, *data) {
        return Packet{from: from, data: data}
    }
    return none
}

// Bound transport buffers; send returns false under backpressure.
pub fun set_limits(c: &Conn, incoming, outgoing: int) -> bool {
    return k_net_set_limits(c.id, incoming, outgoing)
}

pub fun buffered(c: &Conn) -> int {
    return k_net_buffered(c.id)
}

// Abort drops queued output and immediately releases the handle.
pub fun abort(c: &Conn) {
    k_net_abort(c.id)
}

// Close after sending the queued data.
pub fun close(c: &Conn) {
    k_net_close(c.id)
}

pub fun close(l: &Listener) {
    k_net_close(l.id)
}

pub fun close(u: &Udp) {
    k_net_close(u.id)
}

@safe extern fun k_net_dial(addr: &string, tls: bool) -> i64

@safe extern fun k_net_listen(addr: &string, defer_accept: bool) -> i64

@safe extern fun k_net_udp(addr: &string) -> i64

@safe extern fun k_net_state(id: i64) -> int

@safe extern fun k_net_error_result(id: i64, failure: *string) -> bool

@safe extern fun k_net_send(id: i64, data: &string) -> bool

@safe extern fun k_net_send_prefixed(id: i64, prefix: u64, size: int, data: &string) -> bool

@safe extern fun k_net_write_all(id: i64, data: &string, failure: *string) -> bool

@safe extern fun k_net_stream_take(id: i64, pending: *string, failure: *string) -> i64

@safe extern fun k_net_stream_close(handle: i64)

@safe extern fun k_net_stream_send_file(handle: i64, path: &string, failure: *string) -> bool

@safe extern fun k_net_stream_send(handle: i64, data: &string, failure: *string) -> bool

@safe extern fun k_net_stream_read(handle: i64, count: int, out: *string, pending: *string, at: *int, failure: *string) -> bool

@safe extern fun k_net_read_prefix(id: i64, count: int, failure: *string) -> int

@safe extern fun k_net_read_exact(id: i64, count: int, out: *string, failure: *string, frame: bool, header: bool) -> bool

@safe extern fun k_net_recv(id: i64, out: *string)

@safe extern fun k_net_recv_into(id: i64, max_bytes: int, out: *string) -> int

@safe extern fun k_net_begin_receive(id: i64, window: int) -> bool

@safe extern fun k_net_take_ready_frames(id: i64, version: u8, limit, count: int, out: *string) -> bool

@safe extern fun k_net_end_receive(id: i64)

@safe extern fun k_net_wait(id: i64)

@safe extern fun k_net_wait_for(id: i64, seconds: f64)

@safe extern fun k_net_accept(id: i64) -> i64

@safe extern fun k_net_port(id: i64) -> int

@safe extern fun k_net_send_to(id: i64, addr: &string, data: &string) -> bool

@safe extern fun k_net_recv_from(id: i64, from: *string, data: *string) -> bool

@safe extern fun k_net_close(id: i64)

@safe extern fun k_net_set_limits(id: i64, incoming: int, outgoing: int) -> bool

@safe extern fun k_net_buffered(id: i64) -> int

@safe extern fun k_net_abort(id: i64)
