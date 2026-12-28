// Typed messages and request/reply. Operations belong to the application
// protocol. Zero is reserved for an error reply.
package rpc

import "std:binary"
import "std:build"

// Exercise the compact RPC codec and the server handler without TCP. The
// limits apply independently to each decoded value, including the tag in
// max_bytes. A failed reply can follow a successfully committed request.
pub fun local[Q: has rpc_code, R](query: &Q, handle: fun(&Q) -> R or string, max_bytes: int = 65536, max_alloc: int = 262144) -> R or string {
    code: u8 = rpc_code(query)
    input: Q
    if code == 0 || code != rpc_code(&input) || max_bytes < 1 || max_alloc < 0 {
        return fail "rpc.local: invalid operation or limits"
    }
    request_body := binary.encode_compact(query)
    if request_body.len >= max_bytes {
        return fail "rpc.local: request exceeds frame limit"
    }
    binary.decode_compact(request_body, *input, max_alloc)?
    switch response in handle(&input) {
    case fail:
        if response.len >= max_bytes || response.len > max_alloc {
            return fail "rpc.local: error reply exceeds limit"
        }
        return fail response
    case ok:
        reply_body := binary.encode_compact(response)
        if reply_body.len >= max_bytes {
            return fail "rpc.local: reply exceeds frame limit"
        }
        result: R
        binary.decode_compact(reply_body, *result, max_alloc)?
        return ok result
    }
}

when build.os != "web" && build.os != "windows" {
    import "std:net"

    const default_max_alloc = 512 * 1024 * 1024

    pub struct Call {
        pub operation: u8
        conn: net.Conn
        frame: string
    }

    // Wait cooperatively for establishment. A cancelled attempt owns no socket.
    pub fun dial(address: &string, tls: bool = false) -> net.Conn or string {
        conn := net.dial(address, tls)
        errdefer net.abort(conn)
        for net.state(conn) == net.State.Connecting {
            if task.stopping() {
                return fail "rpc.dial: cancelled"
            }
            net.wait(conn)
        }
        if net.state(conn) != net.State.Open {
            return fail (net.error(conn) or "rpc.dial: connection failed")
        }
        return ok conn
    }

    pub fun listen(address: &string) -> net.Listener or string {
        return net.listen(address)
    }

    pub fun port(listener: &net.Listener) -> int {
        return net.port(listener)
    }

    pub fun accept(listener: &net.Listener) -> net.Conn or string {
        for net.state(listener) == net.State.Open {
            if task.stopping() {
                return fail "rpc.accept: cancelled"
            }
            if conn := net.accept(listener) {
                return ok conn
            }
            net.wait(listener)
        }
        return fail "rpc.accept: listener closed"
    }

    pub fun is_open(conn: &net.Conn) -> bool {
        return net.state(conn) == net.State.Open
    }

    pub fun close(conn: &net.Conn) {
        net.close(conn)
    }

    pub fun close(listener: &net.Listener) {
        net.close(listener)
    }

    // One typed frame without an operation byte or a pending reply. Both ends
    // agree on the type. A string is a complete value even when it is empty.
    pub fun send[T](conn: &net.Conn, value: &T) -> void or string {
        if !net.send_value(conn, value) {
            return fail (net.error(conn) or "rpc.send: connection closed or send limit exceeded")
        }
        return ok
    }

    pub fun recv[T](conn: &net.Conn, max_bytes: int = net.default_max_message, max_alloc: int = default_max_alloc) -> T or string {
        value: T
        net.receive(conn, *value, max_bytes, max_alloc)?
        return ok value
    }

    // Q's package supplies rpc_code(view Q) -> u8. The assignment supplies R.
    pub fun request[Q: has rpc_code, R](conn: &net.Conn, query: &Q, max_bytes: int = net.default_max_message, max_alloc: int = default_max_alloc) -> R or string {
        code: u8 = rpc_code(query)
        if code == 0 || max_alloc < 0 {
            return fail "rpc.request: invalid operation or allocation limit"
        }
        tag := code
        result: R
        body := net.exchange_value(conn, query, *tag, *result, max_bytes, max_alloc)?
        check_reply(conn, code, tag, *body, max_alloc)?
        return ok result
    }

    // Pipeline independent calls of one operation. The server must reply in order.
    // There is no automatic retry. Some requests may have succeeded on failure.
    pub fun pipeline[Q: has rpc_code, R](conn: &net.Conn, queries: &list[Q], max_bytes: int = 65536, max_alloc: int = 262144) -> list[R] or string {
        replies: list[R]
        if queries.len == 0 {
            return ok replies
        }
        if queries.len > 256 {
            return fail "rpc.pipeline: at most 256 queries"
        }
        code: u8 = rpc_code(queries[0])
        if code == 0 {
            return fail "rpc.pipeline: operation zero is reserved"
        }
        for i in 1..queries.len {
            if rpc_code(queries[i]) != code {
                return fail "rpc.pipeline: expected a single operation"
            }
        }
        tag := code
        body := net.exchange_values(conn, queries, *tag, *replies, max_bytes, max_alloc)?
        check_reply(conn, code, tag, *body, max_alloc)?
        return ok replies
    }

    // A protocol may assign some operations opaque byte strings instead of a
    // typed schema. The transport length already delimits the entire payload.
    pub fun request_bytes(conn: &net.Conn, operation: u8, data: &string, max_bytes: int = net.default_max_message) -> string or string {
        if operation == 0 {
            return fail "rpc.request_bytes: invalid operation"
        }
        tag := operation
        body := net.exchange_tagged(conn, data, *tag, max_bytes)?
        check_reply(conn, operation, tag, *body, max_bytes)?
        return ok body
    }

    fun check_reply(conn: &net.Conn, operation, tag: u8, body: *string, max_alloc: int) -> void or string {
        if tag == 0 {
            if body.len > max_alloc {
                return fail "rpc.request: error message exceeds allocation limit"
            }
            return fail body.take()
        }
        if tag != operation {
            net.abort(conn)
            return fail "rpc.request: unexpected reply operation"
        }
        return ok
    }

    pub fun receive(conn: &net.Conn, max_bytes: int = net.default_max_message) -> Call or string {
        frame := net.receive_frame(conn, max_bytes)?
        code := frame[0]
        if code == 0 {
            net.abort(conn)
            return fail "rpc.receive: operation zero is reserved for error replies"
        }
        return ok Call{operation: code, conn: conn, frame: frame}
    }

    pub fun receive_ready(conn: &net.Conn, limit: int = 32, max_bytes: int = 65536) -> list[Call] or string {
        frames := net.receive_ready(conn, limit, max_bytes)?
        calls: list[Call]
        calls.reserve(frames.len)
        for frame in *frames {
            code := frame[0]
            if code == 0 {
                net.abort(conn)
                return fail "rpc.receive_ready: operation zero is reserved for error replies"
            }
            calls.push(Call{operation: code, conn: conn, frame: frame.take()})
        }
        return ok calls
    }

    // Emit one ordinary reply per call. No timer, no reordering across peers.
    pub fun reply_many[T](calls: list[Call], values: &list[T]) -> void or string {
        if calls.len != values.len || calls.len == 0 || calls.len > 256 {
            return fail "rpc.reply_many: expected 1 to 256 matching replies"
        }
        conn := calls[0].conn
        frames: string
        frames.reserve(calls.len * 32)
        for i, call in &calls {
            if call.frame.len == 0 || call.conn != conn {
                return fail "rpc.reply_many: expected calls from one connection"
            }
            net.append_tagged(*frames, call.frame[0], values[i])?
        }
        if !net.send(conn, &frames) {
            return fail (net.error(conn) or "rpc.reply_many: connection closed or send limit exceeded")
        }
        return ok
    }

    pub fun decode[T: has rpc_code](call: &Call, max_alloc: int = default_max_alloc) -> T or string {
        value: T
        if call.frame.len == 0 || call.frame[0] != rpc_code(&value) {
            return fail "rpc.decode: request type does not match the operation"
        }
        binary.decode_compact(call.frame[1..], *value, max_alloc)?
        return ok value
    }

    // The returned bytes borrow the incoming call. Keep a clone only if the
    // bytes need to outlive the call.
    pub fun payload(call: &Call) -> &string {
        if call.frame.len == 0 {
            return ""
        }
        return call.frame[1..]
    }

    pub fun reply[T](call: Call, value: &T) -> void or string {
        if call.frame.len == 0 || !net.send_value(call.conn, value, prefix: call.frame[0]) {
            return fail (net.error(call.conn) or "rpc.reply: connection closed or send limit exceeded")
        }
        return ok
    }

    pub fun reply_bytes(call: Call, data: &string) -> void or string {
        if call.frame.len == 0 || !net.send_frame(call.conn, data, prefix: call.frame[0]) {
            return fail (net.error(call.conn) or "rpc.reply: connection closed or send limit exceeded")
        }
        return ok
    }

    pub fun reject(call: Call, reason: &string) -> void or string {
        if call.frame.len == 0 || !net.send_frame(call.conn, reason, prefix: u8(0)) {
            return fail (net.error(call.conn) or "rpc.reject: connection closed or send limit exceeded")
        }
        return ok
    }
}
