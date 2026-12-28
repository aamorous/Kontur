#ifndef KONTUR_CLIENT_WEB_H
#define KONTUR_CLIENT_WEB_H
#ifndef KONTUR_CLIENT_API_H
#include "client_api.h"
#endif
#include <emscripten.h>
#include <limits.h>
#include <string.h>

#if defined(__GNUC__) || defined(__clang__)
#define KNC_WEB_UNUSED __attribute__((unused))
#else
#define KNC_WEB_UNUSED
#endif

/* Native browser I/O never waits or re-enters WASM from an async callback.
 * Each slot has a generation; callbacks also check their exact owner object.
 * Browser-managed buffers before Fetch/WS delivery cannot be bounded here;
 * retained response/message buffers and our send admission are bounded. */
// JavaScript operators inside EM_JS are not C tokens (notably ?? and ?.).
// clang-format off
EM_JS(void, knc_web_init, (void), {
    if (Module.__konturNetworkV1) return;
    const state = {http: new Array(64), ws: new Array(32), hg: new Uint32Array(64), wg: new Uint32Array(32), httpRetired: 0, wsRetired: 0};
    const encoder = new TextEncoder(), decoder = new TextDecoder('utf-8', {fatal: true});
    const maxBytes = 268435456, maxHeaders = 65536, maxMessages = 256;
    const crlf = String.fromCharCode(13, 10);
    const token = text => text.length > 0 && Array.from(text).every(c => {
        const n = c.charCodeAt(0);
        return (n >= 48 && n <= 57) || (n >= 65 && n <= 90) || (n >= 97 && n <= 122) || "!#$%&'*+-.^_`|~".includes(c);
    });
    const errorText = value => {
        let text = String(value && value.message || value || 'network operation failed').slice(0, 1024);
        const last = text.charCodeAt(text.length - 1);
        if (last >= 55296 && last <= 56319) text = text.slice(0, -1);
        return text;
    };
    const allocate = (ws, object) => {
        const pool = ws ? state.ws : state.http, generations = ws ? state.wg : state.hg;
        let occupied = ws ? state.wsRetired : state.httpRetired;
        for (let i = 0; i < pool.length; i++) if (pool[i]) occupied++;
        if (occupied >= pool.length) return null;
        for (let slot = 0; slot < pool.length; slot++) {
            if (pool[slot] || generations[slot] >= 33554431) continue;
            const generation = ++generations[slot];
            object.id = generation * 128 + slot + (ws ? 65 : 1);
            object.slot = slot; pool[slot] = object;
            return object;
        }
        return null;
    };
    const get = (ws, id) => {
        id >>>= 0;
        const slot = (id & 127) - (ws ? 65 : 1), pool = ws ? state.ws : state.http;
        const object = slot >= 0 && slot < pool.length ? pool[slot] : null;
        return object && object.id === id ? object : null;
    };
    const stringCopy = (text, destination, capacity) => {
        const length = lengthBytesUTF8(text);
        if (destination && capacity > 0 && destination < HEAPU8.length)
            stringToUTF8(text, destination, Math.min(capacity, HEAPU8.length - destination));
        return length;
    };
    const stopHTTP = job => {
        if (job.timer) { clearTimeout(job.timer); job.timer = 0; }
        if (job.controller) { job.controller.abort(); job.controller = null; }
        if (job.reader) { try { job.reader.cancel().catch(() => {}); } catch (_) {} job.reader = null; }
    };
    const failHTTP = (job, error) => {
        if (get(false, job.id) !== job || (job.state !== 1 && job.state !== 2)) return;
        job.state = 3; job.error = errorText(error); job.buffer = null; job.data = null; job.headers = null;
        stopHTTP(job);
    };
    const timeoutHTTP = (job, milliseconds) => {
        if (job.timer) clearTimeout(job.timer);
        job.timer = job.state === 1 ? setTimeout(() => failHTTP(job, 'HTTP request timed out'), milliseconds) : 0;
    };
    const forbiddenHeader = name => name.startsWith('proxy-') || name.startsWith('sec-') || name.startsWith('access-control-request-') ||
        ['accept-charset','accept-encoding','access-control-request-headers','access-control-request-method',
         'connection','content-length','cookie','cookie2','date','dnt','expect','host','keep-alive','origin',
         'referer','permissions-policy','te','trailer','transfer-encoding','upgrade','via','user-agent'].includes(name);
    state.httpStart = (method, name, raw, bodyPointer, bodyBytes, limit, timeout, credentials, invalid) => {
        const job = allocate(false, {state: 1, status: 0, received: 0, total: 0, limit, error: "", buffer: null, data: null, headers: null, timer: 0});
        if (!job) return 0;
        const alive = () => get(false, job.id) === job && job.state === 1;
        try {
            if (invalid) throw Error(invalid);
            const base = typeof document !== 'undefined' ? document.baseURI : globalThis.location.href;
            const url = new URL(name, base);
            if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password)
                throw Error('HTTP requires an http(s) URL without embedded credentials');
            if (!token(method) || ['CONNECT','TRACE','TRACK'].includes(method.toUpperCase())) throw Error('HTTP method is not allowed by Fetch');
            if ((method.toUpperCase() === 'GET' || method.toUpperCase() === 'HEAD') && bodyBytes) throw Error('Fetch does not allow a GET/HEAD request body');
            const headers = new Headers();
            for (const line of raw.split(crlf)) {
                if (!line) continue;
                const colon = line.indexOf(':');
                if (colon < 1 || !token(line.slice(0, colon)) || line.includes(String.fromCharCode(10)) || line.includes(String.fromCharCode(13))) throw Error('invalid HTTP header');
                const key = line.slice(0, colon), value = line.slice(colon + 1).trim();
                if (forbiddenHeader(key.toLowerCase())) throw Error('HTTP header is controlled by the browser: ' + key);
                if ((key.toLowerCase() === 'x-http-method' || key.toLowerCase() === 'x-http-method-override' || key.toLowerCase() === 'x-method-override') &&
                    value.split(',').some(v => ['CONNECT','TRACE','TRACK'].includes(v.trim().toUpperCase()))) throw Error('HTTP method override is forbidden by the browser');
                headers.append(key, value);
            }
            let body = bodyBytes ? HEAPU8.slice(bodyPointer, bodyPointer + bodyBytes) : undefined;
            job.controller = new AbortController(); timeoutHTTP(job, timeout);
            job.inflight = true;
            (async () => {
                try {
                    const pending = fetch(url.href, {method, headers, body, redirect: 'error', mode: 'cors', cache: 'no-store',
                        credentials: credentials ? 'include' : 'same-origin', signal: job.controller.signal});
                    body = undefined; // Fetch copied the upload; do not retain another JS body.
                    const response = await pending;
                    if (!alive()) return;
                    if (response.type === 'opaque' || response.type === 'opaqueredirect') throw Error('HTTP response is not readable under browser CORS policy');
                    job.status = response.status;
                    let records = "";
                    response.headers.forEach((value, key) => { records += key + ': ' + value + crlf; if (records.length > maxHeaders) throw Error('HTTP response headers exceed byte limit'); });
                    job.headers = encoder.encode(records);
                    if (job.headers.byteLength > maxHeaders) throw Error('HTTP response headers exceed byte limit');
                    const content = response.headers.get('content-length');
                    if (content && Array.from(content).every(c => c >= '0' && c <= '9')) {
                        const size = Number(content);
                        if (!Number.isSafeInteger(size)) throw Error('HTTP Content-Length is too large');
                        const encoding = response.headers.get('content-encoding');
                        job.total = encoding && encoding.trim().toLowerCase() !== 'identity' ? 0 : size;
                        /* Fetch decodes content; CORS may hide Content-Encoding.
                           Content-Length alone is not a decoded-body bound. */
                    }
                    job.buffer = new Uint8Array(Math.min(job.limit, 65536));
                    if (response.body) {
                        job.reader = response.body.getReader();
                        for (;;) {
                            const part = await job.reader.read();
                            if (!alive()) return;
                            if (part.done) break;
                            const needed = job.received + part.value.byteLength;
                            if (!Number.isSafeInteger(needed) || needed > job.limit) throw Error('HTTP response exceeds byte limit');
                            if (needed > job.buffer.byteLength) {
                                const capacity = Math.min(job.limit, Math.max(needed, job.buffer.byteLength * 2));
                                const buffer = new Uint8Array(capacity); buffer.set(job.buffer.subarray(0, job.received)); job.buffer = buffer;
                            }
                            job.buffer.set(part.value, job.received); job.received = needed;
                        }
                    }
                    if (!alive()) return;
                    job.data = job.buffer.subarray(0, job.received); job.state = 2;
                    if (job.timer) { clearTimeout(job.timer); job.timer = 0; }
                    job.reader = null; job.controller = null;
                } catch (error) { if (alive()) failHTTP(job, error); }
                finally {
                    body = undefined; job.inflight = false;
                    if (job.retired) { job.retired = false; state.httpRetired--; }
                }
            })();
        } catch (error) { failHTTP(job, error); }
        return job.id;
    };
    state.httpLimit = (id, limit) => {
        const job = get(false, id); if (!job || limit < 0 || limit > maxBytes) return 0;
        job.limit = limit;
        if (job.received > limit) { failHTTP(job, 'HTTP response exceeds byte limit'); return 1; }
        if (job.buffer && job.buffer.byteLength > limit) {
            try { const next = new Uint8Array(job.received); next.set(job.buffer.subarray(0, job.received)); job.buffer = next; if (job.state === 2) job.data = next; }
            catch (error) { failHTTP(job, error); }
        }
        return 1;
    };
    const stopWSTimers = job => {
        if (job.timer) { clearTimeout(job.timer); job.timer = 0; }
        if (job.burstTimer) { clearTimeout(job.burstTimer); job.burstTimer = 0; }
    };
    const failWS = (job, error) => {
        if (get(true, job.id) !== job || job.state === 3) return;
        job.state = 3; job.error = errorText(error); job.queue = []; job.queued = 0;
        stopWSTimers(job);
        if (job.socket) { try { job.socket.close(1000); } catch (_) {} }
    };
    state.wsStart = (name, headers, protocols, messageLimit, queuedLimit, timeout, invalid) => {
        const job = allocate(true, {state: 0, error: "", protocol: "", queue: [], queued: 0, messageLimit, queuedLimit, timer: 0, burstTimer: 0, burst: 0, closing: false, socket: null});
        if (!job) return 0;
        const alive = () => get(true, job.id) === job;
        try {
            if (invalid) throw Error(invalid);
            if (headers.trim()) throw Error('WebSocket custom headers are not supported in browsers; use cookies or subprotocols');
            const base = typeof document !== 'undefined' ? document.baseURI : globalThis.location.href;
            const url = new URL(name, base);
            if (!['ws:', 'wss:'].includes(url.protocol) || url.username || url.password || url.hash) throw Error('WebSocket requires a ws(s) URL without credentials or fragment');
            const names = protocols ? protocols.split(',') : [];
            if (names.some(p => !token(p)) || new Set(names).size !== names.length) throw Error('invalid or duplicate WebSocket subprotocol');
            const socket = job.socket = new WebSocket(url.href, names); socket.binaryType = 'arraybuffer';
            job.timer = setTimeout(() => { if (alive() && job.state === 0) failWS(job, 'WebSocket connection timed out'); }, timeout);
            socket.onopen = () => {
                if (!alive() || job.closing || job.state !== 0) return;
                clearTimeout(job.timer); job.timer = 0; job.state = 1; job.protocol = socket.protocol;
            };
            socket.onmessage = event => {
                if (!alive() || job.state !== 1 || job.closing) return;
                try {
                    const binary = typeof event.data !== 'string';
                    if (binary && !(event.data instanceof ArrayBuffer)) throw Error('unsupported browser WebSocket message type');
                    const length = binary ? event.data.byteLength : lengthBytesUTF8(event.data);
                    if (length > job.messageLimit || length > job.queuedLimit - job.queued || job.queue.length >= maxMessages) throw Error('WebSocket receive queue or message exceeds limit');
                    const bytes = binary ? new Uint8Array(event.data) : encoder.encode(event.data);
                    job.queue.push({bytes, binary}); job.queued += bytes.byteLength;
                } catch (error) { failWS(job, error); }
            };
            socket.onerror = () => { if (alive() && !job.closing && job.state !== 3) failWS(job, 'WebSocket network error (browser hides handshake details)'); };
            socket.onclose = event => {
                if (!alive()) return;
                stopWSTimers(job);
                if (job.state === 3) return;
                if (!job.closing && !event.wasClean) { failWS(job, 'WebSocket closed abnormally (' + event.code + ')'); return; }
                job.state = 2;
            };
        } catch (error) { failWS(job, error); }
        return job.id;
    };
    state.wsSend = (id, pointer, length, binary) => {
        const job = get(true, id);
        if (!job || job.state !== 1 || !job.socket || job.socket.readyState !== WebSocket.OPEN) return 0;
        if (length > job.messageLimit || length > job.queuedLimit || job.socket.bufferedAmount > job.queuedLimit - length || job.burst >= maxMessages) {
            job.error = 'WebSocket send queue is full or message exceeds limit'; return 0;
        }
        try {
            const bytes = HEAPU8.subarray(pointer, pointer + length);
            const value = binary ? bytes : decoder.decode(bytes);
            job.socket.send(value); job.error = ""; job.burst++;
            if (!job.burstTimer) job.burstTimer = setTimeout(() => { if (get(true, id) === job) { job.burst = 0; job.burstTimer = 0; } }, 0);
            return 1;
        } catch (error) { job.error = errorText(error); return 0; }
    };
    state.wsClose = (id, code, reason) => {
        const job = get(true, id); if (!job || job.state === 2 || job.state === 3) return;
        if ((code !== 1000 && (code < 3000 || code > 4999)) || encoder.encode(reason).length > 123) { job.error = 'invalid browser WebSocket close code or reason'; job.state = 3; return; }
        try { if (job.socket) job.socket.close(code, reason); job.closing = true; job.state = 2; stopWSTimers(job); }
        catch (error) { failWS(job, error); }
    };
    state.release = (ws, id) => {
        const job = get(ws, id); if (!job) return;
        if (ws) {
            job.closing = true; stopWSTimers(job);
            if (job.socket) {
                job.socket.onopen = job.socket.onmessage = job.socket.onerror = job.socket.onclose = null;
                if (job.socket.readyState !== 3) {
                    job.retired = true; state.wsRetired++;
                    job.socket.onclose = () => { if (job.retired) { job.retired = false; state.wsRetired--; } };
                }
                try { job.socket.close(1000); } catch (_) {}
            }
            job.queue = []; job.queued = 0; job.socket = null; state.ws[job.slot] = null;
        } else {
            if (job.inflight) { job.retired = true; state.httpRetired++; }
            job.state = 4; stopHTTP(job); job.buffer = job.data = job.headers = null; state.http[job.slot] = null;
        }
    };
    state.get = get; state.stringCopy = stringCopy; state.stopHTTP = stopHTTP; state.timeoutHTTP = timeoutHTTP;
    Module.__konturNetworkV1 = state;
});

EM_JS(uint32_t, knc_web_http_start_js, (const char *method, const char *url, const char *headers, const void *body,
    uint32_t bytes, int limit, int timeout, int credentials, const char *invalid), { return Module.__konturNetworkV1.httpStart(UTF8ToString(method), UTF8ToString(url), UTF8ToString(headers), body, bytes, limit, timeout, credentials, invalid ? UTF8ToString(invalid) : "");
});
EM_JS(int, knc_web_http_poll_js, (uint32_t id, knc_http_info *info), {
    const job = Module.__konturNetworkV1?.get(false, id); if (!job) return 0;
    HEAP32[info >> 2] = job.state; HEAP32[(info + 4) >> 2] = job.status;
    HEAPU32[(info + 8) >> 2] = job.received >>> 0; HEAPU32[(info + 12) >> 2] = Math.floor(job.received / 4294967296) >>> 0;
    HEAPU32[(info + 16) >> 2] = job.total >>> 0; HEAPU32[(info + 20) >> 2] = Math.floor(job.total / 4294967296) >>> 0;
    return 1;
});
EM_JS(int, knc_web_http_copy_js, (uint32_t id, void *destination, uint32_t capacity, int headers), {
    const job = Module.__konturNetworkV1?.get(false, id); if (!job || job.state !== 2) return -1;
    const bytes = headers ? job.headers : job.data, size = bytes.byteLength;
    if (destination && capacity >= size) { if (destination + size > HEAPU8.length) return -1; HEAPU8.set(bytes, destination); }
    return size;
});
EM_JS(int, knc_web_error_js, (uint32_t id, char *destination, int capacity, int ws), {
    const state = Module.__konturNetworkV1, job = state?.get(!!ws, id);
    const error = job ? job.error : 'stale or invalid network handle';
    if (state) return state.stringCopy(error, destination, capacity);
    const length = lengthBytesUTF8(error); if (destination && capacity > 0) stringToUTF8(error, destination, capacity); return length;
});
EM_JS(int, knc_web_http_limit_js, (uint32_t id, int limit), { return Module.__konturNetworkV1 ?.httpLimit(id, limit) || 0; });
EM_JS(int, knc_web_http_timeout_js, (uint32_t id, int timeout), {
    const state = Module.__konturNetworkV1, job = state?.get(false, id); if (!job) return 0; state.timeoutHTTP(job, timeout); return 1;
});
EM_JS(void, knc_web_http_cancel_js, (uint32_t id), {
    const state = Module.__konturNetworkV1, job = state?.get(false, id);
    if (job && job.state === 1) { job.state = 4; job.error = 'HTTP request canceled'; job.buffer = job.data = job.headers = null; state.stopHTTP(job); }
});
EM_JS(uint32_t, knc_web_ws_start_js, (const char *url, const char *headers, const char *protocols, int message, int queued, int timeout, const char *invalid), { return Module.__konturNetworkV1.wsStart(UTF8ToString(url), UTF8ToString(headers), UTF8ToString(protocols), message, queued, timeout, invalid ? UTF8ToString(invalid) : "");
});
EM_JS(int, knc_web_ws_state_js, (uint32_t id), { return Module.__konturNetworkV1 ?.get(true, id) ?.state ?? 3; });
EM_JS(int, knc_web_ws_send_js, (uint32_t id, const void *bytes, uint32_t length, int binary), { return Module.__konturNetworkV1 ?.wsSend(id, bytes, length, !!binary) || 0; });
EM_JS(int, knc_web_ws_receive_js, (uint32_t id, void *destination, uint32_t capacity, int consume, int *binary), {
    const job = Module.__konturNetworkV1?.get(true, id), message = job?.queue[0]; if (!message) return -1;
    if (binary) HEAP32[binary >> 2] = message.binary ? 1 : 0;
    const length = message.bytes.byteLength;
    if (consume && capacity >= length && (destination || length === 0)) {
        if (destination + length > HEAPU8.length) return -1;
        if (length) HEAPU8.set(message.bytes, destination); job.queue.shift(); job.queued -= length;
    }
    return length;
});
EM_JS(double, knc_web_ws_buffered_js, (uint32_t id), { return Module.__konturNetworkV1 ?.get(true, id) ?.socket ?.bufferedAmount || 0; });
EM_JS(int, knc_web_ws_protocol_js, (uint32_t id, char *destination, int capacity), {
    const state = Module.__konturNetworkV1, job = state?.get(true, id);
    return state ? state.stringCopy(job ? job.protocol : "", destination, capacity) : 0;
});
EM_JS(void, knc_web_ws_close_js, (uint32_t id, int code, const char *reason), { Module.__konturNetworkV1 ?.wsClose(id, code, UTF8ToString(reason)); });
EM_JS(void, knc_web_release_js, (uint32_t id, int ws), { Module.__konturNetworkV1 ?.release(!!ws, id); });
// clang-format on

static KNC_WEB_UNUSED uint32_t knc_web_id(uint64_t id) {
    return id > 0 && id <= UINT32_MAX ? (uint32_t)id : 0;
}

static KNC_WEB_UNUSED int knc_web_string(const char *text, size_t limit) {
    if (!text)
        return 0;
    for (size_t i = 0; i <= limit; i++)
        if (!text[i])
            return 1;
    return 0;
}

static KNC_WEB_UNUSED uint32_t knc_web_capacity(uint64_t capacity) {
    return capacity > UINT32_MAX ? UINT32_MAX : (uint32_t)capacity;
}

static KNC_WEB_UNUSED uint64_t knc_http_start(const char *method, const char *url, const char *headers, const void *body, uint64_t bytes, int64_t limit, int timeout, int credentials) {
    const char *invalid = NULL;
    if (!knc_web_string(method, 32) || !knc_web_string(url, 16384) || !knc_web_string(headers ? headers : "", 65536))
        invalid = "HTTP method, URL or headers are missing or too long";
    else if (limit < 0 || limit > 268435456)
        invalid = "HTTP byte limit must be 0..268435456";
    else if (timeout < 1 || timeout > 600000)
        invalid = "HTTP timeout must be 1..600000 ms";
    else if (credentials < 0 || credentials > 1)
        invalid = "HTTP credentials must be same-origin or include";
    else if (bytes > 268435456 || (bytes && !body))
        invalid = "HTTP request body exceeds 256 MiB or is missing";
    knc_web_init();
    return knc_web_http_start_js(invalid ? "" : method, invalid ? "" : url, invalid ? "" : headers ? headers
                                                                                                   : "",
                                 invalid ? NULL : body,
                                 invalid ? 0 : (uint32_t)bytes, invalid ? 0 : (int)limit, timeout, credentials, invalid);
}

static KNC_WEB_UNUSED int knc_http_poll(uint64_t id, knc_http_info *info) {
    if (!info)
        return 0;
    memset(info, 0, sizeof *info);
    return knc_web_http_poll_js(knc_web_id(id), info);
}

static KNC_WEB_UNUSED int64_t knc_http_body(uint64_t id, void *destination, uint64_t capacity) {
    return knc_web_http_copy_js(knc_web_id(id), destination, knc_web_capacity(capacity), 0);
}

static KNC_WEB_UNUSED int64_t knc_http_headers(uint64_t id, void *destination, uint64_t capacity) {
    return knc_web_http_copy_js(knc_web_id(id), destination, knc_web_capacity(capacity), 1);
}

static KNC_WEB_UNUSED int knc_http_error(uint64_t id, char *destination, int capacity) {
    return knc_web_error_js(knc_web_id(id), destination, capacity, 0);
}

static KNC_WEB_UNUSED int knc_http_set_limit(uint64_t id, int64_t limit) {
    return limit < 0 || limit > 268435456 ? 0 : knc_web_http_limit_js(knc_web_id(id), (int)limit);
}

static KNC_WEB_UNUSED int knc_http_set_timeout(uint64_t id, int timeout) {
    return timeout < 1 || timeout > 600000 ? 0 : knc_web_http_timeout_js(knc_web_id(id), timeout);
}

static KNC_WEB_UNUSED void knc_http_cancel(uint64_t id) {
    knc_web_http_cancel_js(knc_web_id(id));
}

static KNC_WEB_UNUSED void knc_http_release(uint64_t id) {
    knc_web_release_js(knc_web_id(id), 0);
}

static KNC_WEB_UNUSED uint64_t knc_ws_connect(const char *url, const char *headers, const char *protocols, int64_t message, int64_t queued, int timeout) {
    const char *invalid = NULL;
    if (!knc_web_string(url, 16384) || !knc_web_string(headers ? headers : "", 65536) || !knc_web_string(protocols ? protocols : "", 8192))
        invalid = "WebSocket URL, headers or protocols are missing or too long";
    else if (message < 0 || message > 268435456 || queued < 0 || queued > 268435456)
        invalid = "WebSocket byte limits must be 0..268435456";
    else if (timeout < 1 || timeout > 600000)
        invalid = "WebSocket timeout must be 1..600000 ms";
    knc_web_init();
    return knc_web_ws_start_js(invalid ? "" : url, invalid ? "" : headers ? headers
                                                                          : "",
                               invalid ? "" : protocols ? protocols
                                                        : "",
                               invalid ? 0 : (int)message, invalid ? 0 : (int)queued, timeout, invalid);
}

static KNC_WEB_UNUSED int knc_ws_state(uint64_t id) {
    return knc_web_ws_state_js(knc_web_id(id));
}

static KNC_WEB_UNUSED int knc_ws_error(uint64_t id, char *destination, int capacity) {
    return knc_web_error_js(knc_web_id(id), destination, capacity, 1);
}

static KNC_WEB_UNUSED int knc_ws_send(uint64_t id, const void *bytes, uint64_t length, int binary) {
    if (length > 268435456 || (length && !bytes))
        return 0;
    return knc_web_ws_send_js(knc_web_id(id), bytes, (uint32_t)length, binary);
}

static KNC_WEB_UNUSED int64_t knc_ws_receive(uint64_t id, void *destination, uint64_t capacity, int consume, int *binary) {
    if (binary)
        *binary = 0;
    return knc_web_ws_receive_js(knc_web_id(id), destination, knc_web_capacity(capacity), consume, binary);
}

static KNC_WEB_UNUSED int64_t knc_ws_buffered(uint64_t id) {
    return (int64_t)knc_web_ws_buffered_js(knc_web_id(id));
}

static KNC_WEB_UNUSED int knc_ws_protocol(uint64_t id, char *destination, int capacity) {
    return knc_web_ws_protocol_js(knc_web_id(id), destination, capacity);
}

static KNC_WEB_UNUSED void knc_ws_close(uint64_t id, int code, const char *reason) {
    if (!knc_web_string(reason ? reason : "", 512))
        return;
    knc_web_ws_close_js(knc_web_id(id), code, reason ? reason : "");
}

static KNC_WEB_UNUSED void knc_ws_release(uint64_t id) {
    knc_web_release_js(knc_web_id(id), 1);
}
#endif
