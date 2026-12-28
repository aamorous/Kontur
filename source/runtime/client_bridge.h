#ifndef KONTUR_CLIENT_BRIDGE_H
#define KONTUR_CLIENT_BRIDGE_H

/* Included after k.h and the transport. Returned bytes have a Kontur owner. */
static char *k_client_cstr(k_str text) {
    if (text.len < 0 || (uint64_t)text.len >= (uint64_t)SIZE_MAX)
        return NULL;
    char *out = (char *)k_alloc((size_t)text.len + 1);
    if (text.len)
        memcpy(out, text.ptr, (size_t)text.len);
    out[text.len] = 0;
    return out;
}

static k_String k_client_owned(k_int bytes) {
    k_String result = {0};
    if (bytes <= 0)
        return result;
    size_t room = k_small_room((size_t)bytes);
    result.ptr = (u8 *)k_small_get(room);
    result.len = bytes;
    result.cap = (k_int)room;
    return result;
}

static K_UNUSED uint64_t k_client_http_start(k_str method, k_str url, k_str headers,
                                             k_str body, k_int byte_limit, k_int timeout_ms, bool credentials) {
    char *m = k_client_cstr(method), *u = k_client_cstr(url), *h = k_client_cstr(headers);
    uint64_t id = 0;
    if (m && u && h && body.len >= 0 && timeout_ms > 0 && timeout_ms <= 600000)
        id = knc_http_start(m, u, h, body.ptr, (uint64_t)body.len, byte_limit,
                            (int)timeout_ms, credentials ? 1 : 0);
    free(m);
    free(u);
    free(h);
    return id;
}

static K_UNUSED k_int k_client_http_state(uint64_t id) {
    knc_http_info info = {0};
    knc_http_poll(id, &info);
    return info.state;
}

static K_UNUSED k_int k_client_http_status(uint64_t id) {
    knc_http_info info = {0};
    knc_http_poll(id, &info);
    return info.status;
}

static K_UNUSED k_int k_client_http_received(uint64_t id) {
    knc_http_info info = {0};
    knc_http_poll(id, &info);
    return info.received;
}

static K_UNUSED k_int k_client_http_total(uint64_t id) {
    knc_http_info info = {0};
    knc_http_poll(id, &info);
    return info.total;
}

static k_String k_client_http_copy(uint64_t id, bool headers) {
    int64_t count = headers ? knc_http_headers(id, NULL, 0) : knc_http_body(id, NULL, 0);
    if (count <= 0 || count > (headers ? 65536 : 268435456) || (uint64_t)count > SIZE_MAX)
        return (k_String){0};
    k_String result = k_client_owned((k_int)count);
    int64_t copied = headers ? knc_http_headers(id, result.ptr, (uint64_t)count)
                             : knc_http_body(id, result.ptr, (uint64_t)count);
    if (copied != count)
        k_String_drop(&result);
    return result;
}

static K_UNUSED k_String k_client_http_body(uint64_t id) {
    return k_client_http_copy(id, false);
}

static K_UNUSED k_String k_client_http_headers(uint64_t id) {
    return k_client_http_copy(id, true);
}

static K_UNUSED k_String k_client_http_error(uint64_t id) {
    char text[2048] = {0};
    knc_http_error(id, text, sizeof text);
    return k_String_from(k_str_from_c((const u8 *)text));
}

static K_UNUSED bool k_client_http_set_limit(uint64_t id, k_int bytes) {
    return knc_http_set_limit(id, bytes) != 0;
}

static K_UNUSED bool k_client_http_set_timeout(uint64_t id, k_int milliseconds) {
    return milliseconds > 0 && milliseconds <= 600000 && knc_http_set_timeout(id, (int)milliseconds) != 0;
}

static K_UNUSED void k_client_http_cancel(uint64_t id) {
    knc_http_cancel(id);
}

static K_UNUSED void k_client_http_release(uint64_t id) {
    knc_http_release(id);
}

static K_UNUSED uint64_t k_client_ws_connect(k_str url, k_str headers, k_str protocols,
                                             k_int message_limit, k_int queued_limit, k_int timeout_ms) {
    char *u = k_client_cstr(url), *h = k_client_cstr(headers), *p = k_client_cstr(protocols);
    uint64_t id = 0;
    if (u && h && p && timeout_ms > 0 && timeout_ms <= 600000)
        id = knc_ws_connect(u, h, p, message_limit, queued_limit, (int)timeout_ms);
    free(u);
    free(h);
    free(p);
    return id;
}

static K_UNUSED k_int k_client_ws_state(uint64_t id) {
    return knc_ws_state(id);
}

static K_UNUSED k_String k_client_ws_error(uint64_t id) {
    char text[2048] = {0};
    knc_ws_error(id, text, sizeof text);
    return k_String_from(k_str_from_c((const u8 *)text));
}

static K_UNUSED bool k_client_ws_send(uint64_t id, k_str data, bool binary) {
    return data.len >= 0 && knc_ws_send(id, data.ptr, (uint64_t)data.len, binary ? 1 : 0) != 0;
}

static K_UNUSED bool k_client_ws_receive(uint64_t id, k_String *out, bool *binary) {
    int kind = 0;
    int64_t count = knc_ws_receive(id, NULL, 0, 0, &kind);
    if (count < 0 || count > 268435456 || (uint64_t)count > SIZE_MAX)
        return false;
    k_String value = k_client_owned((k_int)count);
    int64_t copied = knc_ws_receive(id, value.ptr, (uint64_t)count, 1, &kind);
    if (copied != count) {
        k_String_drop(&value);
        return false;
    }
    k_String_drop(out);
    *out = value;
    *binary = kind != 0;
    return true;
}

static K_UNUSED k_int k_client_ws_buffered(uint64_t id) {
    return knc_ws_buffered(id);
}

static K_UNUSED k_String k_client_ws_protocol(uint64_t id) {
    int count = knc_ws_protocol(id, NULL, 0);
    if (count <= 0 || count > 32768)
        return (k_String){0};
    k_String value = k_client_owned((k_int)count + 1);
    int copied = knc_ws_protocol(id, (char *)value.ptr, count + 1);
    if (copied != count) {
        k_String_drop(&value);
        return value;
    }
    value.len = count;
    return value;
}

static K_UNUSED void k_client_ws_close(uint64_t id, k_int code, k_str reason) {
    char *r = k_client_cstr(reason);
    if (r && code >= 0 && code <= 65535)
        knc_ws_close(id, (int)code, r);
    free(r);
}

static K_UNUSED void k_client_ws_release(uint64_t id) {
    knc_ws_release(id);
}

static K_UNUSED void k_client_wait(void) {
    if (k_task_sleep(10000000))
        return;
#ifdef __EMSCRIPTEN__
    emscripten_sleep(10);
#else
    Sleep(10);
#endif
}
#endif
