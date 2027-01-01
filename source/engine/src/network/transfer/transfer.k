// Native browser Fetch/Worker and Windows WinHTTP. Other native targets use std:http.
package transfer

import "std:temp"
import "std:build"
import native "./native.h"

pub enum State {
    Invalid
    Loading
    Ready
    Failed
    Canceled
}

pub struct Header {
    pub name, value: string
}

pub struct Request {
    id: u32
}

pub struct Info {
    pub state: State
    pub received, total, bytes, width, height: int
}

pub struct Buffer {
    pointer: ptr[u8]
    bytes: int
    pub width, height: int
}

file fun text_valid(text: &string) -> bool {
    for byte in &text {
        if byte == 0 || byte == 10 || byte == 13 {
            return false
        }
    }
    return true
}

file fun header_byte(byte: &rune) -> bool {
    if (byte >= 'a' && byte <= 'z') || (byte >= 'A' && byte <= 'Z') || (byte >= '0' && byte <= '9') {
        return true
    }
    for allowed in &"!#$%&'*+-.^_`|~" {
        if byte == allowed {
            return true
        }
    }
    return false
}

pub fun start(path: &string, image: bool = false, encoded_limit: int = 8388608,
    decoded_limit: int = 4194304, timeout_ms: int = 20000, headers: &list[Header] = {}, mipmaps: bool = false) -> Request or string {
    if mipmaps && (!image || build.os != "web") {
        return fail "transfer.start: mipmaps require a browser image"
    }
    if path == "" || path.len > 8192 || !text_valid(path) || encoded_limit < 1 || encoded_limit > 268435456 ||
    decoded_limit < 4 || decoded_limit > 268435456 || timeout_ms < 1 || timeout_ms > 600000 || headers.len > 128 {
        return fail "transfer.start: invalid path, byte limit, timeout or headers"
    }
    raw: string
    for header in &headers {
        if header.name == "" || !text_valid(header.value) {
            return fail "transfer.start: invalid HTTP header"
        }
        for byte in &header.name {
            if !header_byte(byte) {
                return fail "transfer.start: invalid HTTP header name"
            }
        }
        raw.push(header.name)
        raw.push(": ")
        raw.push(header.value)
        raw.push("\r\n")
    }
    if raw.len > 32768 {
        return fail "transfer.start: HTTP headers exceed 32 KiB"
    }
    unsafe {
        id := u32(native.ktf_start(temp.cstr(path), temp.cstr(raw), mipmaps ? 2 : image ? 1 : 0, encoded_limit, decoded_limit, timeout_ms))
        if id == 0 {
            return fail "transfer.start: browser/Windows transport unavailable or 64 request limit"
        }
        return ok {id: id}
    }
}

@drop
file fun drop_request(request: *Request) {
    close(*request)
}

pub fun close(request: *Request) {
    if request.id != 0 {
        unsafe {
            native.ktf_close(request.id)
        }
        request.id = 0
    }
}

pub fun identifier(request: &Request) -> u32 {
    return request.id
}

pub fun cancel_id(id: u32) {
    unsafe {
        native.ktf_cancel(id)
    }
}

// Run from std:task on Windows. Browser work already runs in Fetch/Worker.
pub fun execute(request: &Request) {
    unsafe {
        native.ktf_execute(request.id)
    }
}

pub fun info(request: &Request) -> Info {
    return info_id(request.id)
}

// Observation by identifier never extends ownership; stale identifiers return Invalid.
pub fun info_id(id: u32) -> Info {
    unsafe {
        state := int(native.ktf_status(id))
        return {state: State(state), received: int(native.ktf_received(id)), total: int(native.ktf_total(id)),
            bytes: int(native.ktf_size(id)), width: int(native.ktf_width(id)), height: int(native.ktf_height(id))}
    }
}

pub fun error(request: &Request) -> string {
    buffer: u8[1025]
    unsafe {
        count := int(native.ktf_error(request.id, addr(buffer[0]), 1025))
        result: string
        result.reserve(count)
        for i in 0..count {
            result.push(buffer[i])
        }
        return result
    }
}

pub fun take(request: &Request) -> Buffer or string {
    status := info(request)
    if status.state != State.Ready {
        return fail "transfer.take: {error(request)}"
    }
    unsafe {
        pointer := native.ktf_take(request.id)
        if pointer == {} {
            return fail "transfer.take: payload already taken or no memory"
        }
        return ok {pointer: pointer, bytes: status.bytes, width: status.width, height: status.height}
    }
}

when build.os == "web" {
    // Keep the transferable buffers outside the Wasm heap. Read only the
    // range which will be submitted on this pump, possibly spanning levels.
    pub fun read_window(request: &Request, offset, count: int) -> Buffer or string {
        if offset < 0 || count < 1 || offset > 268435456 - count {
            return fail "transfer.read_window: invalid range"
        }
        unsafe {
            pointer := native.ktf_read_window(request.id, i32(offset), i32(count))
            if pointer == {} {
                return fail "transfer.read_window: data unavailable"
            }
            return ok {pointer: pointer, bytes: count}
        }
    }
}

@drop
file fun drop_buffer(buffer: *Buffer) {
    release(*buffer)
}

pub fun release(buffer: *Buffer) {
    if buffer.pointer != {} {
        unsafe {
            native.ktf_free(buffer.pointer)
        }
    }
    buffer.pointer = {}
    buffer.bytes = 0
    buffer.width = 0
    buffer.height = 0
}

pub fun data(buffer: &Buffer) -> ptr[u8] {
    return buffer.pointer
}

pub fun length(buffer: &Buffer) -> int {
    return buffer.bytes
}

// Transfers malloc ownership to the engine's image bridge. Caller must adopt
// successfully before detaching; dropping an undetached Buffer frees it once.
pub fun detach(buffer: *Buffer) -> ptr[u8] {
    result := buffer.pointer
    buffer.pointer = {}
    buffer.bytes = 0
    buffer.width = 0
    buffer.height = 0
    return result
}
