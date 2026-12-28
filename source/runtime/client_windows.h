#ifndef KONTUR_CLIENT_WINDOWS_H
#define KONTUR_CLIENT_WINDOWS_H
/* WinHTTP asynchronous clients. A handle owns one reference until its final
 * HANDLE_CLOSING callback; public release never frees an in-flight buffer.
 * No request or WebSocket creates an application-owned thread. */
#ifndef KONTUR_CLIENT_API_H
#include "client_api.h"
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <winhttp.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <wchar.h>
#include <limits.h>
#if defined(__GNUC__)
#define KNW_UNUSED __attribute__((unused))
#else
#define KNW_UNUSED
#endif
#define KNW_HTTP 64
#define KNW_WS 32
#define KNW_SCRATCH 32768
#define KNW_DEFAULT (16 * 1024 * 1024)

typedef struct knw_packet {
    struct knw_packet *next;
    unsigned char *data;
    size_t length;
    int binary;
} knw_packet;

typedef struct knw_job {
    LONG refs;
    uint64_t id;
    int websocket, state, status, started, active, closing, receive_pending;
    int send_pending, shutdown_pending, close_pending, assembling_binary;
    int in_count, out_count, retired;
    ULONGLONG deadline;
    int64_t limit, queue_limit, received, total;
    HINTERNET session, connection, request, socket, socket_identity;
    wchar_t *url, *method, *headers;
    char *protocols, *selected, *response_headers;
    size_t response_headers_bytes;
    unsigned char *body, *request_body, *assembly;
    size_t body_length, body_capacity, request_bytes, assembly_length, assembly_capacity;
    size_t in_bytes, out_bytes;
    knw_packet *in_head, *in_tail, *out_head, *out_tail;
    unsigned char scratch[KNW_SCRATCH];
    USHORT close_code;
    char close_reason[124], error[768];
} knw_job;

typedef struct knw_api {
    BOOL(WINAPI *crack)
    (LPCWSTR, DWORD, DWORD, LPURL_COMPONENTS);
    HINTERNET(WINAPI *open)
    (LPCWSTR, DWORD, LPCWSTR, LPCWSTR, DWORD);
    BOOL(WINAPI *set)
    (HINTERNET, DWORD, LPVOID, DWORD);
    BOOL(WINAPI *timeouts)
    (HINTERNET, int, int, int, int);
    HINTERNET(WINAPI *connect)
    (HINTERNET, LPCWSTR, INTERNET_PORT, DWORD);
    HINTERNET(WINAPI *request)
    (HINTERNET, LPCWSTR, LPCWSTR, LPCWSTR, LPCWSTR, LPCWSTR *, DWORD);
    BOOL(WINAPI *send)
    (HINTERNET, LPCWSTR, DWORD, LPVOID, DWORD, DWORD, DWORD_PTR);
    BOOL(WINAPI *receive)
    (HINTERNET, LPVOID);
    BOOL(WINAPI *headers)
    (HINTERNET, DWORD, LPCWSTR, LPVOID, LPDWORD, LPDWORD);
    BOOL(WINAPI *read)
    (HINTERNET, LPVOID, DWORD, LPDWORD);
    BOOL(WINAPI *close)
    (HINTERNET);
    WINHTTP_STATUS_CALLBACK(WINAPI *callback)
    (HINTERNET, WINHTTP_STATUS_CALLBACK, DWORD, DWORD_PTR);
    HINTERNET(WINAPI *upgrade)
    (HINTERNET, DWORD_PTR);
    DWORD(WINAPI *ws_send)
    (HINTERNET, WINHTTP_WEB_SOCKET_BUFFER_TYPE, void *, DWORD);
    DWORD(WINAPI *ws_receive)
    (HINTERNET, void *, DWORD, DWORD *, WINHTTP_WEB_SOCKET_BUFFER_TYPE *);
    DWORD(WINAPI *ws_shutdown)
    (HINTERNET, USHORT, void *, DWORD);
    DWORD(WINAPI *ws_close)
    (HINTERNET, USHORT, void *, DWORD);
    DWORD(WINAPI *ws_status)
    (HINTERNET, USHORT *, void *, DWORD, DWORD *);
    HMODULE module;
    int ready, websocket;
} knw_api;

static knw_api knw_win;
static INIT_ONCE knw_once = INIT_ONCE_STATIC_INIT;
static CRITICAL_SECTION knw_lock;
static knw_job *knw_http[KNW_HTTP], *knw_sockets[KNW_WS], *knw_closing[KNW_WS];
static uint64_t knw_sequence;
static int knw_active_http, knw_pumping;
static LONG knw_live_jobs, knw_live_ws, knw_live_http;
static PTP_TIMER knw_timer;
static void knw_http_pump(void);
static void knw_stop(knw_job *j);
static void knw_fail(knw_job *j, const char *message, DWORD code);
static void knw_ws_read(knw_job *j);
static void knw_ws_write(knw_job *j);
static void knw_ws_shutdown(knw_job *j);
static void CALLBACK knw_status(HINTERNET handle, DWORD_PTR context, DWORD status, void *information, DWORD bytes);
static void CALLBACK knw_expire(PTP_CALLBACK_INSTANCE instance, void *context, PTP_TIMER timer);

static BOOL CALLBACK knw_init(PINIT_ONCE once, void *parameter, void **context) {
    (void)once;
    (void)parameter;
    (void)context;
    InitializeCriticalSection(&knw_lock);
    HMODULE module = LoadLibraryExW(L"winhttp.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module) {
        wchar_t path[32768];
        UINT n = GetSystemDirectoryW(path, 32755);
        if (n && n < 32755) {
            wcscat(path, L"\\winhttp.dll");
            module = LoadLibraryW(path);
        }
    }
    if (!module)
        return TRUE;
    knw_win.module = module;
#define KNW_LOAD(field, name)                             \
    do {                                                  \
        FARPROC p = GetProcAddress(module, name);         \
        if (!p)                                           \
            return TRUE;                                  \
        memcpy(&knw_win.field, &p, sizeof knw_win.field); \
    } while (0)
    KNW_LOAD(crack, "WinHttpCrackUrl");
    KNW_LOAD(open, "WinHttpOpen");
    KNW_LOAD(set, "WinHttpSetOption");
    KNW_LOAD(timeouts, "WinHttpSetTimeouts");
    KNW_LOAD(connect, "WinHttpConnect");
    KNW_LOAD(request, "WinHttpOpenRequest");
    KNW_LOAD(send, "WinHttpSendRequest");
    KNW_LOAD(receive, "WinHttpReceiveResponse");
    KNW_LOAD(headers, "WinHttpQueryHeaders");
    KNW_LOAD(read, "WinHttpReadData");
    KNW_LOAD(close, "WinHttpCloseHandle");
    KNW_LOAD(callback, "WinHttpSetStatusCallback");
    knw_win.ready = 1;
    KNW_LOAD(upgrade, "WinHttpWebSocketCompleteUpgrade");
    KNW_LOAD(ws_send, "WinHttpWebSocketSend");
    KNW_LOAD(ws_receive, "WinHttpWebSocketReceive");
    KNW_LOAD(ws_shutdown, "WinHttpWebSocketShutdown");
    KNW_LOAD(ws_close, "WinHttpWebSocketClose");
    KNW_LOAD(ws_status, "WinHttpWebSocketQueryCloseStatus");
    knw_win.websocket = 1;
#undef KNW_LOAD
    return TRUE;
}

static void knw_enter(void) {
    InitOnceExecuteOnce(&knw_once, knw_init, NULL, NULL);
    EnterCriticalSection(&knw_lock);
}

static void knw_leave(void) {
    LeaveCriticalSection(&knw_lock);
}

static void knw_ref(knw_job *j) {
    InterlockedIncrement(&j->refs);
}

static void knw_packet_free(knw_packet *p) {
    if (p) {
        free(p->data);
        free(p);
    }
}

static void knw_unref(knw_job *j) {
    if (!j || InterlockedDecrement(&j->refs))
        return;
    free(j->url);
    free(j->method);
    free(j->headers);
    free(j->protocols);
    free(j->selected);
    free(j->response_headers);
    free(j->body);
    free(j->request_body);
    free(j->assembly);
    while (j->in_head) {
        knw_packet *p = j->in_head;
        j->in_head = p->next;
        knw_packet_free(p);
    }
    while (j->out_head) {
        knw_packet *p = j->out_head;
        j->out_head = p->next;
        knw_packet_free(p);
    }
    if (j->websocket)
        InterlockedDecrement(&knw_live_ws);
    else
        InterlockedDecrement(&knw_live_http);
    InterlockedDecrement(&knw_live_jobs);
    free(j);
}

static knw_job *knw_find(uint64_t id, int websocket) {
    int count = websocket ? KNW_WS : KNW_HTTP;
    knw_job **slots = websocket ? knw_sockets : knw_http;
    for (int i = 0; i < count; i++)
        if (slots[i] && slots[i]->id == id)
            return slots[i];
    return NULL;
}

static knw_job *knw_acquire(uint64_t id, int websocket) {
    knw_enter();
    knw_job *j = knw_find(id, websocket);
    if (j)
        knw_ref(j);
    knw_leave();
    return j;
}

static int knw_copy(const char *text, char *destination, int capacity) {
    int length = (int)strlen(text);
    if (destination && capacity > 0) {
        int n = length < capacity - 1 ? length : capacity - 1;
        while (n > 0 && ((unsigned char)text[n] & 192) == 128)
            --n;
        memcpy(destination, text, (size_t)n);
        destination[n] = 0;
    }
    return length;
}

static char *knw_strdup(const char *s) {
    size_t n = strlen(s) + 1;
    char *p = malloc(n);
    if (p)
        memcpy(p, s, n);
    return p;
}

static wchar_t *knw_wide(const char *s) {
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    if (n < 1)
        return NULL;
    wchar_t *p = malloc((size_t)n * sizeof *p);
    if (p && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, p, n)) {
        free(p);
        return NULL;
    }
    return p;
}

static char *knw_utf8(const wchar_t *s, size_t *length) {
    int n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, s, -1, NULL, 0, NULL, NULL);
    if (n < 1)
        return NULL;
    char *p = malloc((size_t)n);
    if (p && !WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, s, -1, p, n, NULL, NULL)) {
        free(p);
        return NULL;
    }
    if (p && length)
        *length = (size_t)n - 1;
    return p;
}

static int knw_token(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || strchr("!#$%&'*+-.^_`|~", c) != NULL;
}

static int knw_tokens(const char *text, int list) {
    const unsigned char *p = (const unsigned char *)text;
    if (!*p)
        return list;
    for (;;) {
        while (list && (*p == ' ' || *p == '\t'))
            ++p;
        const unsigned char *begin = p;
        while (*p && knw_token(*p))
            ++p;
        if (p == begin)
            return 0;
        while (list && (*p == ' ' || *p == '\t'))
            ++p;
        if (!*p)
            return 1;
        if (!list || *p++ != ',')
            return 0;
    }
}

static int knw_header_valid(const char *headers, int websocket) {
    if (strlen(headers) > 65536)
        return 0;
    const char *p = headers;
    while (*p) {
        const char *begin = p;
        while (*p && knw_token((unsigned char)*p))
            ++p;
        if (p == begin || *p++ != ':')
            return 0;
        if (websocket) {
            size_t n = (size_t)(p - begin - 1);
            if ((n == 7 && !_strnicmp(begin, "Upgrade", n)) || (n == 10 && !_strnicmp(begin, "Connection", n)) || (n >= 14 && !_strnicmp(begin, "Sec-WebSocket-", 14)))
                return 0;
        }
        while (*p && *p != '\r' && *p != '\n') {
            if ((unsigned char)*p < 32 && *p != '\t')
                return 0;
            ++p;
        }
        if (p[0] != '\r' || p[1] != '\n')
            return 0;
        p += 2;
    }
    return 1;
}

static int knw_valid_utf8(const unsigned char *p, size_t n) {
    for (size_t i = 0; i < n;) {
        unsigned c = p[i++];
        if (c < 128)
            continue;
        unsigned v, min;
        int rest;
        if (c >= 194 && c <= 223) {
            v = c & 31;
            rest = 1;
            min = 128;
        } else if (c >= 224 && c <= 239) {
            v = c & 15;
            rest = 2;
            min = 2048;
        } else if (c >= 240 && c <= 244) {
            v = c & 7;
            rest = 3;
            min = 65536;
        } else
            return 0;
        if ((size_t)rest > n - i)
            return 0;
        while (rest--) {
            c = p[i++];
            if ((c & 192) != 128)
                return 0;
            v = (v << 6) | (c & 63);
        }
        if (v < min || v > 1114111 || (v >= 55296 && v <= 57343))
            return 0;
    }
    return 1;
}

static int knw_grow(unsigned char **data, size_t *capacity, size_t needed, size_t maximum) {
    if (needed <= *capacity)
        return 1;
    size_t n = *capacity ? *capacity : 8192;
    while (n < needed) {
        if (n > maximum / 2) {
            n = maximum;
            break;
        }
        n *= 2;
    }
    if (n > maximum)
        n = maximum;
    unsigned char *p = realloc(*data, n ? n : 1);
    if (!p)
        return 0;
    *data = p;
    *capacity = n;
    return 1;
}

static void knw_start_timer(void) {
    knw_enter();
    if (!knw_timer) {
        knw_timer = CreateThreadpoolTimer(knw_expire, NULL, NULL);
        if (knw_timer) {
            ULARGE_INTEGER due;
            due.QuadPart = (ULONGLONG) - (LONGLONG)100000;
            FILETIME at = {due.LowPart, due.HighPart};
            SetThreadpoolTimer(knw_timer, &at, 10, 0);
        }
    }
    knw_leave();
}

static void knw_stop(knw_job *j) {
    HINTERNET socket, request, connection, session;
    int freed_active = 0, drop_retired = 0;
    knw_enter();
    socket = j->socket;
    request = j->request;
    connection = j->connection;
    session = j->session;
    j->socket = j->request = j->connection = j->session = NULL;
    j->closing = 0;
    j->deadline = 0;
    if (j->retired) {
        for (int i = 0; i < KNW_WS; i++)
            if (knw_closing[i] == j) {
                knw_closing[i] = NULL;
                break;
            }
        j->retired = 0;
        drop_retired = 1;
    }
    if (j->active && !request) {
        j->active = 0;
        --knw_active_http;
        freed_active = 1;
    }
    knw_leave();
    if (socket)
        knw_win.close(socket);
    if (request)
        knw_win.close(request);
    if (connection)
        knw_win.close(connection);
    if (session)
        knw_win.close(session);
    if (freed_active)
        knw_http_pump();
    if (drop_retired)
        knw_unref(j);
}

static void knw_fail(knw_job *j, const char *message, DWORD code) {
    knw_enter();
    int change = j->websocket ? (j->state == 0 || j->state == 1) : j->state == 1;
    if (change) {
        j->state = 3;
        if (code)
            snprintf(j->error, sizeof j->error, "%s (WinHTTP %lu)", message, (unsigned long)code);
        else
            snprintf(j->error, sizeof j->error, "%s", message);
    }
    knw_leave();
    if (change)
        knw_stop(j);
}

static void CALLBACK knw_expire(PTP_CALLBACK_INSTANCE instance, void *context, PTP_TIMER timer) {
    (void)instance;
    (void)context;
    (void)timer;
    knw_job *expired[KNW_HTTP + KNW_WS * 2];
    int count = 0;
    ULONGLONG now = GetTickCount64();
    knw_enter();
    for (int i = 0; i < KNW_HTTP + KNW_WS * 2; i++) {
        knw_job *j = i < KNW_HTTP ? knw_http[i] : i < KNW_HTTP + KNW_WS ? knw_sockets[i - KNW_HTTP]
                                                                        : knw_closing[i - KNW_HTTP - KNW_WS];
        if (j && j->deadline && now >= j->deadline && ((!j->websocket && j->state == 1) || (j->websocket && (j->state == 0 || j->closing)))) {
            knw_ref(j);
            expired[count++] = j;
        }
    }
    knw_leave();
    for (int i = 0; i < count; i++) {
        knw_job *j = expired[i];
        knw_enter();
        int due = j->deadline && GetTickCount64() >= j->deadline && ((!j->websocket && j->state == 1) || (j->websocket && (j->state == 0 || j->closing)));
        int closing = j->websocket && j->state == 2;
        knw_leave();
        if (due) {
            if (closing)
                knw_stop(j);
            else
                knw_fail(j, "request timed out", 0);
        }
        knw_unref(j);
    }
}

static int knw_async(BOOL result) {
    return result || GetLastError() == ERROR_IO_PENDING;
}

static void knw_http_read(knw_job *j) {
    knw_enter();
    HINTERNET request = j->state == 1 ? j->request : NULL;
    knw_leave();
    if (request && !knw_async(knw_win.read(request, j->scratch, KNW_SCRATCH, NULL)))
        knw_fail(j, "response read failed", GetLastError());
}

static int knw_protocol_offered(const char *list, const char *value) {
    if (!*value)
        return 1;
    size_t n = strlen(value);
    const char *p = list;
    while (*p) {
        while (*p == ' ' || *p == '\t')
            ++p;
        const char *begin = p;
        while (*p && *p != ',')
            ++p;
        const char *end = p;
        while (end > begin && (end[-1] == ' ' || end[-1] == '\t'))
            --end;
        if ((size_t)(end - begin) == n && !memcmp(begin, value, n))
            return 1;
        if (*p)
            ++p;
    }
    return 0;
}

/* RFC 6455's fixed 60-byte SHA-1 input (public nonce, not a secret). Checking
 * this ourselves also covers WinHTTP implementations that only validate 101. */
static uint32_t knw_rotate(uint32_t n, unsigned bits) {
    return (n << bits) | (n >> (32 - bits));
}

static void knw_accept(const char *key, char result[29]) {
    unsigned char input[128] = {0}, digest[20];
    uint32_t h[5] = {0x67452301u, 0xefcdab89u, 0x98badcfeu, 0x10325476u, 0xc3d2e1f0u};
    memcpy(input, key, 24);
    memcpy(input + 24, "258EAFA5-E914-47DA-95CA-C5AB0DC85B11", 36);
    input[60] = 128;
    input[126] = 1;
    input[127] = 224;
    for (int block = 0; block < 2; block++) {
        uint32_t w[80];
        for (int i = 0; i < 16; i++) {
            const unsigned char *p = input + block * 64 + i * 4;
            w[i] = ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
        }
        for (int i = 16; i < 80; i++)
            w[i] = knw_rotate(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];
        for (int i = 0; i < 80; i++) {
            uint32_t f, k;
            if (i < 20) {
                f = (b & c) | (~b & d);
                k = 0x5a827999u;
            } else if (i < 40) {
                f = b ^ c ^ d;
                k = 0x6ed9eba1u;
            } else if (i < 60) {
                f = (b & c) | (b & d) | (c & d);
                k = 0x8f1bbcdcu;
            } else {
                f = b ^ c ^ d;
                k = 0xca62c1d6u;
            }
            uint32_t n = knw_rotate(a, 5) + f + e + k + w[i];
            e = d;
            d = c;
            c = knw_rotate(b, 30);
            b = a;
            a = n;
        }
        h[0] += a;
        h[1] += b;
        h[2] += c;
        h[3] += d;
        h[4] += e;
    }
    for (int i = 0; i < 20; i++)
        digest[i] = (unsigned char)(h[i / 4] >> (24 - (i % 4) * 8));
    const char *alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    int at = 0;
    for (int i = 0; i < 20; i += 3) {
        uint32_t n = (uint32_t)digest[i] << 16;
        if (i + 1 < 20)
            n |= (uint32_t)digest[i + 1] << 8;
        if (i + 2 < 20)
            n |= digest[i + 2];
        result[at++] = alphabet[(n >> 18) & 63];
        result[at++] = alphabet[(n >> 12) & 63];
        result[at++] = i + 1 < 20 ? alphabet[(n >> 6) & 63] : '=';
        result[at++] = i + 2 < 20 ? alphabet[n & 63] : '=';
    }
    result[at] = 0;
}

static int knw_one_header(HINTERNET request, const wchar_t *name, DWORD flags, wchar_t *value, DWORD capacity) {
    DWORD index = 0, size = capacity * sizeof *value;
    if (!knw_win.headers(request, WINHTTP_QUERY_CUSTOM | flags, name, value, &size, &index))
        return 0;
    wchar_t extra[4];
    size = sizeof extra;
    if (knw_win.headers(request, WINHTTP_QUERY_CUSTOM | flags, name, extra, &size, &index) || GetLastError() != ERROR_WINHTTP_HEADER_NOT_FOUND) {
        SetLastError(ERROR_WINHTTP_INVALID_SERVER_RESPONSE);
        return 0;
    }
    return 1;
}

static int knw_header_token(const wchar_t *list, const wchar_t *token) {
    size_t n = wcslen(token);
    const wchar_t *p = list;
    while (*p) {
        while (*p == L' ' || *p == L'\t')
            ++p;
        const wchar_t *begin = p;
        while (*p && *p != L',')
            ++p;
        const wchar_t *end = p;
        while (end > begin && (end[-1] == L' ' || end[-1] == L'\t'))
            --end;
        if ((size_t)(end - begin) == n && !_wcsnicmp(begin, token, n))
            return 1;
        if (*p)
            ++p;
    }
    return 0;
}

static int knw_handshake_valid(HINTERNET request) {
    wchar_t key[128], accept[128], upgrade[128], connection[256];
    if (!knw_one_header(request, L"Sec-WebSocket-Key", WINHTTP_QUERY_FLAG_REQUEST_HEADERS, key, 128) || wcslen(key) != 24 ||
        !knw_one_header(request, L"Sec-WebSocket-Accept", 0, accept, 128) ||
        !knw_one_header(request, L"Upgrade", 0, upgrade, 128) || !knw_header_token(upgrade, L"websocket") ||
        !knw_one_header(request, L"Connection", 0, connection, 256) || !knw_header_token(connection, L"upgrade"))
        return 0;
    char ascii[25], expected[29];
    for (int i = 0; i < 24; i++) {
        if (key[i] > 127)
            return 0;
        ascii[i] = (char)key[i];
    }
    ascii[24] = 0;
    knw_accept(ascii, expected);
    if (wcslen(accept) != 28)
        return 0;
    for (int i = 0; i < 28; i++)
        if (accept[i] != (wchar_t)(unsigned char)expected[i])
            return 0;
    return 1;
}

static void knw_headers_available(knw_job *j, HINTERNET request) {
    DWORD status = 0, size = sizeof status;
    if (!knw_win.headers(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &status, &size, NULL)) {
        knw_fail(j, "response has no status", GetLastError());
        return;
    }
    knw_enter();
    j->status = (int)status;
    knw_leave();
    if (j->websocket) {
        if (status != 101) {
            knw_fail(j, "server did not upgrade to WebSocket", status);
            return;
        }
        if (!knw_handshake_valid(request)) {
            knw_fail(j, "invalid WebSocket upgrade/key headers", 0);
            return;
        }
        wchar_t selected[4096];
        size = sizeof selected;
        selected[0] = 0;
        if (!knw_one_header(request, L"Sec-WebSocket-Protocol", 0, selected, 4096) && GetLastError() != ERROR_WINHTTP_HEADER_NOT_FOUND) {
            knw_fail(j, "WebSocket protocol header failed", GetLastError());
            return;
        }
        char *protocol = knw_utf8(selected, NULL);
        if (!protocol) {
            knw_fail(j, "invalid WebSocket protocol", 0);
            return;
        }
        if ((*protocol && !knw_tokens(protocol, 0)) || !knw_protocol_offered(j->protocols, protocol)) {
            free(protocol);
            knw_fail(j, "server selected an unoffered WebSocket protocol", 0);
            return;
        }
        knw_ref(j);
        HINTERNET socket = knw_win.upgrade(request, (DWORD_PTR)j);
        if (!socket) {
            knw_unref(j);
            free(protocol);
            knw_fail(j, "WebSocket upgrade failed", GetLastError());
            return;
        }
        knw_enter();
        int live = j->state == 0;
        if (live) {
            j->socket = socket;
            j->socket_identity = socket;
            j->selected = protocol;
            j->state = 1;
            j->deadline = 0;
        }
        knw_leave();
        if (!live) {
            free(protocol);
            knw_win.close(socket);
            return;
        }
        knw_enter();
        HINTERNET old = j->request;
        j->request = NULL;
        knw_leave();
        if (old)
            knw_win.close(old);
        knw_ws_read(j);
        return;
    }
    size = 0;
    knw_win.headers(request, WINHTTP_QUERY_RAW_HEADERS_CRLF, NULL, NULL, &size, NULL);
    if (!size || size > 131074) {
        knw_fail(j, "response headers exceed 64 KiB", 0);
        return;
    }
    wchar_t *wide = calloc((size_t)size + 2, 1);
    if (!wide) {
        knw_fail(j, "out of memory reading headers", 0);
        return;
    }
    if (!knw_win.headers(request, WINHTTP_QUERY_RAW_HEADERS_CRLF, NULL, wide, &size, NULL)) {
        DWORD code = GetLastError();
        free(wide);
        knw_fail(j, "response headers failed", code);
        return;
    }
    size_t length = 0;
    char *headers = knw_utf8(wide, &length);
    free(wide);
    if (!headers || length > 65536) {
        free(headers);
        knw_fail(j, "response headers exceed 64 KiB", 0);
        return;
    }
    char *fields = strstr(headers, "\r\n");
    if (!fields) {
        free(headers);
        knw_fail(j, "invalid response header block", 0);
        return;
    }
    size_t skip = (size_t)(fields + 2 - headers);
    length -= skip;
    memmove(headers, headers + skip, length + 1);
    while (length >= 4 && !memcmp(headers + length - 4, "\r\n\r\n", 4))
        length -= 2;
    if (length == 2 && !memcmp(headers, "\r\n", 2))
        length = 0;
    headers[length] = 0;
    wchar_t content[64];
    size = sizeof content;
    uint64_t total = 0;
    if (knw_win.headers(request, WINHTTP_QUERY_CONTENT_LENGTH, NULL, content, &size, NULL)) {
        wchar_t *end;
        total = wcstoull(content, &end, 10);
        if (end == content || *end || content[0] == L'-' || total > INT64_MAX) {
            free(headers);
            knw_fail(j, "invalid Content-Length", 0);
            return;
        }
    }
    if (!_wcsicmp(j->method, L"HEAD") || status == 204 || status == 205 || status == 304)
        total = 0;
    knw_enter();
    int live = j->state == 1;
    int over = total > (uint64_t)j->limit;
    if (live && !over) {
        j->response_headers = headers;
        j->response_headers_bytes = length;
        j->total = (int64_t)total;
        headers = NULL;
    }
    knw_leave();
    free(headers);
    if (over)
        knw_fail(j, "response exceeds byte limit", 0);
    else if (live)
        knw_http_read(j);
}

static void knw_begin(knw_job *j) {
    HINTERNET session = NULL, connection = NULL, request = NULL;
    wchar_t *host = NULL, *target = NULL;
    DWORD code = 0;
    const char *failure = "request initialization failed";
    URL_COMPONENTS url;
    memset(&url, 0, sizeof url);
    url.dwStructSize = sizeof url;
    url.dwHostNameLength = (DWORD)-1;
    url.dwUrlPathLength = (DWORD)-1;
    url.dwExtraInfoLength = (DWORD)-1;
    if (!knw_win.crack(j->url, 0, 0, &url) || (url.nScheme != INTERNET_SCHEME_HTTP && url.nScheme != INTERNET_SCHEME_HTTPS)) {
        failure = "only HTTP(S)/WS(S) URLs are supported";
        goto failed;
    }
    host = calloc((size_t)url.dwHostNameLength + 1, sizeof *host);
    target = calloc((size_t)url.dwUrlPathLength + url.dwExtraInfoLength + 2, sizeof *target);
    if (!host || !target) {
        failure = "out of memory";
        goto failed;
    }
    memcpy(host, url.lpszHostName, (size_t)url.dwHostNameLength * sizeof *host);
    if (url.dwUrlPathLength)
        memcpy(target, url.lpszUrlPath, (size_t)url.dwUrlPathLength * sizeof *target);
    else
        target[0] = L'/';
    if (url.dwExtraInfoLength)
        memcpy(target + wcslen(target), url.lpszExtraInfo, (size_t)url.dwExtraInfoLength * sizeof *target);
    int loopback = !_wcsicmp(host, L"localhost") || !wcscmp(host, L"127.0.0.1") || !wcscmp(host, L"::1") || !wcscmp(host, L"[::1]");
    session = knw_win.open(L"Kontur std clients/1", loopback ? WINHTTP_ACCESS_TYPE_NO_PROXY : WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, WINHTTP_FLAG_ASYNC);
    if (!session) {
        code = GetLastError();
        goto failed;
    }
    if (knw_win.callback(session, knw_status, WINHTTP_CALLBACK_FLAG_ALL_NOTIFICATIONS, 0) == WINHTTP_INVALID_STATUS_CALLBACK) {
        code = GetLastError();
        failure = "WinHTTP asynchronous callbacks unavailable";
        goto failed;
    }
    if (url.nScheme == INTERNET_SCHEME_HTTPS) {
        DWORD tls = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
#ifdef WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3
        tls |= WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3;
#endif
        if (!knw_win.set(session, WINHTTP_OPTION_SECURE_PROTOCOLS, &tls, sizeof tls)) {
            tls = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
            if (!knw_win.set(session, WINHTTP_OPTION_SECURE_PROTOCOLS, &tls, sizeof tls)) {
                code = GetLastError();
                failure = "TLS 1.2 unavailable";
                goto failed;
            }
        }
    }
    int window = 5000;
    if (!j->websocket) {
        /* WinHTTP must not end a slow response before the caller's own deadline;
           knw_expire enforces the request timeout across all phases. */
        knw_enter();
        ULONGLONG now = GetTickCount64(), deadline = j->deadline;
        knw_leave();
        if (deadline > now)
            window = deadline - now > (ULONGLONG)INT_MAX ? INT_MAX : (int)(deadline - now);
        if (window < 5000)
            window = 5000;
    }
    knw_win.timeouts(session, 5000, 5000, window, window);
    connection = knw_win.connect(session, host, url.nPort, 0);
    if (!connection) {
        code = GetLastError();
        goto failed;
    }
    request = knw_win.request(connection, j->method, target, NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, url.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    if (!request) {
        code = GetLastError();
        goto failed;
    }
    DWORD policy = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    if (!knw_win.set(request, WINHTTP_OPTION_REDIRECT_POLICY, &policy, sizeof policy)) {
        code = GetLastError();
        failure = "cannot disable implicit redirects";
        goto failed;
    }
    policy = WINHTTP_AUTOLOGON_SECURITY_LEVEL_HIGH;
    if (!knw_win.set(request, WINHTTP_OPTION_AUTOLOGON_POLICY, &policy, sizeof policy)) {
        code = GetLastError();
        failure = "cannot disable ambient authentication";
        goto failed;
    }
    if (j->websocket && !knw_win.set(request, WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET, NULL, 0)) {
        code = GetLastError();
        failure = "WebSocket unavailable";
        goto failed;
    }
    DWORD_PTR context = (DWORD_PTR)j;
    knw_ref(j);
    if (!knw_win.set(request, WINHTTP_OPTION_CONTEXT_VALUE, &context, sizeof context)) {
        knw_unref(j);
        code = GetLastError();
        goto failed;
    }
    knw_enter();
    int live = j->websocket ? j->state == 0 : j->state == 1;
    if (live) {
        j->session = session;
        j->connection = connection;
        j->request = request;
        session = connection = request = NULL;
    }
    knw_leave();
    free(host);
    free(target);
    if (!live) {
        if (request)
            knw_win.close(request);
        if (connection)
            knw_win.close(connection);
        if (session)
            knw_win.close(session);
        return;
    }
    knw_enter();
    HINTERNET active = j->request;
    knw_leave();
    if (!knw_async(knw_win.send(active, *j->headers ? j->headers : WINHTTP_NO_ADDITIONAL_HEADERS, *j->headers ? (DWORD)-1 : 0, j->request_body, (DWORD)j->request_bytes, (DWORD)j->request_bytes, (DWORD_PTR)j)))
        knw_fail(j, "request send failed", GetLastError());
    return;
failed:
    if (request)
        knw_win.close(request);
    if (connection)
        knw_win.close(connection);
    if (session)
        knw_win.close(session);
    free(host);
    free(target);
    knw_fail(j, failure, code);
}

static void knw_http_pump(void) {
    knw_enter();
    if (knw_pumping) {
        knw_leave();
        return;
    }
    knw_pumping = 1;
    knw_leave();
    for (;;) {
        knw_enter();
        knw_job *choice = NULL;
        if (knw_active_http < 4) {
            for (int i = 0; i < KNW_HTTP; i++) {
                knw_job *j = knw_http[i];
                if (j && j->state == 1 && !j->started && (!choice || j->id < choice->id))
                    choice = j;
            }
        }
        if (!choice) {
            knw_pumping = 0;
            knw_leave();
            break;
        }
        choice->started = choice->active = 1;
        ++knw_active_http;
        knw_ref(choice);
        knw_leave();
        knw_begin(choice);
        knw_unref(choice);
    }
}

static void knw_ws_read(knw_job *j) {
    knw_enter();
    HINTERNET socket = NULL;
    DWORD capacity = 0;
    if (j->socket && (j->state == 1 || (j->state == 2 && j->closing)) && !j->receive_pending && j->in_count < 128) {
        size_t available = (size_t)j->queue_limit - j->in_bytes - j->assembly_length;
        if (available) {
            capacity = (DWORD)(available < KNW_SCRATCH ? available : KNW_SCRATCH);
            socket = j->socket;
            j->receive_pending = 1;
        }
    }
    knw_leave();
    if (socket) {
        DWORD result = knw_win.ws_receive(socket, j->scratch, capacity, NULL, NULL);
        if (result && result != ERROR_IO_PENDING) {
            knw_enter();
            j->receive_pending = 0;
            int closed = j->state == 2;
            knw_leave();
            if (closed)
                knw_stop(j);
            else
                knw_fail(j, "WebSocket receive failed", result);
        }
    }
}

static void knw_ws_shutdown(knw_job *j) {
    knw_enter();
    HINTERNET socket = NULL;
    if (j->socket && j->closing && !j->shutdown_pending && !j->send_pending && !j->out_head) {
        j->shutdown_pending = 1;
        socket = j->socket;
    }
    knw_leave();
    if (socket) {
        DWORD result = knw_win.ws_shutdown(socket, j->close_code, j->close_reason, (DWORD)strlen(j->close_reason));
        if (result && result != ERROR_IO_PENDING)
            knw_stop(j);
    }
}

static void knw_ws_write(knw_job *j) {
    knw_enter();
    HINTERNET socket = NULL;
    knw_packet *packet = NULL;
    if (j->socket && !j->close_pending && (j->state == 1 || j->closing) && !j->send_pending && j->out_head) {
        socket = j->socket;
        packet = j->out_head;
        j->send_pending = 1;
    }
    knw_leave();
    if (packet) {
        DWORD result = knw_win.ws_send(socket, packet->binary ? WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE : WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE, packet->data, (DWORD)packet->length);
        if (result && result != ERROR_IO_PENDING)
            knw_fail(j, "WebSocket send failed", result);
    } else
        knw_ws_shutdown(j);
}

static void knw_ws_close_received(knw_job *j, HINTERNET socket) {
    USHORT code = 1000;
    char reason[124];
    DWORD count = 0;
    if (knw_win.ws_status(socket, &code, reason, 123, &count))
        code = 1000;
    if (code == 1005 || code == 1006 || code == 1015 || code < 1000 || code >= 5000)
        code = 1000;
    if (count > 123)
        count = 0;
    knw_enter();
    j->state = 2;
    j->closing = 1;
    j->deadline = GetTickCount64() + 5000;
    int send = !j->close_pending;
    j->close_pending = 1;
    j->close_code = code;
    memcpy(j->close_reason, reason, count);
    j->close_reason[count] = 0;
    knw_leave();
    if (send) {
        DWORD result = knw_win.ws_close(socket, code, j->close_reason, count);
        if (result && result != ERROR_IO_PENDING)
            knw_stop(j);
    }
}

static void knw_ws_read_complete(knw_job *j, HINTERNET socket, WINHTTP_WEB_SOCKET_STATUS *status) {
    knw_enter();
    j->receive_pending = 0;
    int live = j->socket == socket && (j->state == 1 || (j->state == 2 && j->closing));
    knw_leave();
    if (!live)
        return;
    if (status->eBufferType == WINHTTP_WEB_SOCKET_CLOSE_BUFFER_TYPE) {
        knw_ws_close_received(j, socket);
        return;
    }
    int binary = status->eBufferType == WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE || status->eBufferType == WINHTTP_WEB_SOCKET_BINARY_FRAGMENT_BUFFER_TYPE;
    int final = status->eBufferType == WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE || status->eBufferType == WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE;
    if (!binary && !final && status->eBufferType != WINHTTP_WEB_SOCKET_UTF8_FRAGMENT_BUFFER_TYPE) {
        knw_fail(j, "invalid WebSocket buffer type", 0);
        return;
    }
    size_t count = status->dwBytesTransferred;
    const char *failure = NULL;
    knw_enter();
    if (!j->assembly_length)
        j->assembling_binary = binary;
    if (j->assembling_binary != binary)
        failure = "WebSocket fragment type changed";
    else if (count > KNW_SCRATCH || count > (size_t)j->limit - j->assembly_length || count > (size_t)j->queue_limit - j->in_bytes - j->assembly_length)
        failure = "WebSocket message exceeds byte limit";
    else if (!knw_grow(&j->assembly, &j->assembly_capacity, j->assembly_length + count, (size_t)j->limit))
        failure = "out of memory receiving WebSocket";
    else {
        if (count)
            memcpy(j->assembly + j->assembly_length, j->scratch, count);
        j->assembly_length += count;
        if (final) {
            if (!binary && !knw_valid_utf8(j->assembly, j->assembly_length))
                failure = "WebSocket text is not UTF-8";
            else {
                knw_packet *packet = calloc(1, sizeof *packet);
                if (!packet)
                    failure = "out of memory queuing WebSocket";
                else {
                    packet->data = j->assembly;
                    packet->length = j->assembly_length;
                    packet->binary = binary;
                    j->assembly = NULL;
                    j->assembly_length = j->assembly_capacity = 0;
                    if (j->in_tail)
                        j->in_tail->next = packet;
                    else
                        j->in_head = packet;
                    j->in_tail = packet;
                    j->in_bytes += packet->length;
                    ++j->in_count;
                }
            }
        } else if (j->assembly_length >= (size_t)j->limit || (j->assembly_length >= (size_t)j->queue_limit && !j->in_bytes))
            failure = "WebSocket message exceeds byte limit";
    }
    knw_leave();
    if (failure)
        knw_fail(j, failure, 0);
    else
        knw_ws_read(j);
}

static void CALLBACK knw_status(HINTERNET handle, DWORD_PTR context, DWORD status, void *information, DWORD bytes) {
    knw_job *j = (knw_job *)context;
    if (!j)
        return;
    knw_ref(j);
#ifdef KNW_TRACE
    if (j->websocket)
        fprintf(stderr, "knw ws%llu event %08lx bytes%lu state%d handle%p\n", (unsigned long long)j->id, (unsigned long)status, (unsigned long)bytes, j->state, handle);
#endif
    if (status == WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING) {
        knw_enter();
        int active = j->active;
        if (active) {
            j->active = 0;
            --knw_active_http;
        }
        if (j->websocket && handle == j->socket_identity) {
            j->out_bytes = 0;
            j->out_count = 0;
            j->send_pending = 0;
        }
        knw_leave();
        knw_unref(j);
        if (active)
            knw_http_pump();
        knw_unref(j);
        return;
    }
    knw_enter();
    int live = j->websocket ? (j->state == 0 || j->state == 1 || (j->state == 2 && j->closing)) : j->state == 1;
    knw_leave();
    if (!live) {
        knw_unref(j);
        return;
    }
    switch (status) {
    case WINHTTP_CALLBACK_STATUS_SENDREQUEST_COMPLETE:
        if (!knw_async(knw_win.receive(handle, NULL)))
            knw_fail(j, "response receive failed", GetLastError());
        break;
    case WINHTTP_CALLBACK_STATUS_HEADERS_AVAILABLE:
        knw_headers_available(j, handle);
        break;
    case WINHTTP_CALLBACK_STATUS_REQUEST_ERROR: {
        DWORD code = 0;
        if (bytes >= sizeof(WINHTTP_ASYNC_RESULT))
            code = ((WINHTTP_ASYNC_RESULT *)information)->dwError;
        knw_enter();
        int closed = j->websocket && j->state == 2;
        knw_leave();
        if (closed)
            knw_stop(j);
        else
            knw_fail(j, "HTTP(S)/WebSocket request failed", code);
        break;
    }
    case WINHTTP_CALLBACK_STATUS_READ_COMPLETE:
        if (j->websocket) {
            if (bytes >= sizeof(WINHTTP_WEB_SOCKET_STATUS))
                knw_ws_read_complete(j, handle, information);
            else
                knw_fail(j, "invalid WebSocket receive status", 0);
        } else {
            int over = 0, memory = 0, done = 0;
            knw_enter();
            if (j->state == 1) {
                if (!bytes) {
                    j->state = 2;
                    if (!j->total)
                        j->total = j->received;
                    done = 1;
                } else if (bytes > (uint64_t)(j->limit - j->received))
                    over = 1;
                else if (!knw_grow(&j->body, &j->body_capacity, j->body_length + bytes, (size_t)j->limit))
                    memory = 1;
                else {
                    memcpy(j->body + j->body_length, information, bytes);
                    j->body_length += bytes;
                    j->received += (int64_t)bytes;
                }
            }
            knw_leave();
            if (over)
                knw_fail(j, "response exceeds byte limit", 0);
            else if (memory)
                knw_fail(j, "out of memory reading response", 0);
            else if (done)
                knw_stop(j);
            else
                knw_http_read(j);
        }
        break;
    case WINHTTP_CALLBACK_STATUS_WRITE_COMPLETE:
        if (j->websocket) {
            knw_enter();
            knw_packet *packet = j->out_head;
            if (packet && j->send_pending) {
                j->out_head = packet->next;
                if (!j->out_head)
                    j->out_tail = NULL;
                j->out_bytes -= packet->length;
                --j->out_count;
                j->send_pending = 0;
            } else
                packet = NULL;
            knw_leave();
            knw_packet_free(packet);
            knw_ws_write(j);
        }
        break;
    case WINHTTP_CALLBACK_STATUS_CLOSE_COMPLETE:
        if (j->websocket)
            knw_stop(j);
        break;
    default:
        break;
    }
    knw_unref(j);
}

static knw_job *knw_new(int websocket, const char *method, const char *url, const char *headers, int64_t limit, int timeout) {
    if (!url || !headers || !method || strlen(url) > 8192 || !knw_tokens(method, 0) || !knw_header_valid(headers, websocket) || limit < 0 || limit > INT_MAX || timeout < 1)
        return NULL;
    knw_enter();
    int available = knw_win.ready && (!websocket || knw_win.websocket);
    LONG *live = websocket ? &knw_live_ws : &knw_live_http;
    if (available && InterlockedCompareExchange(live, 0, 0) >= (websocket ? KNW_WS : KNW_HTTP))
        available = 0;
    if (available)
        InterlockedIncrement(live);
    knw_leave();
    if (!available)
        return NULL;
    knw_job *j = calloc(1, sizeof *j);
    if (!j) {
        InterlockedDecrement(live);
        return NULL;
    }
    j->refs = 1;
    InterlockedIncrement(&knw_live_jobs);
    j->websocket = websocket;
    j->state = websocket ? 0 : 1;
    j->limit = limit;
    j->deadline = GetTickCount64() + (ULONGLONG)timeout;
    j->url = knw_wide(url);
    j->method = knw_wide(method);
    j->headers = knw_wide(headers);
    if (!j->url || !j->method || !j->headers) {
        knw_unref(j);
        return NULL;
    }
    return j;
}

static uint64_t knw_register(knw_job *j) {
    knw_enter();
    int count = j->websocket ? KNW_WS : KNW_HTTP;
    knw_job **slots = j->websocket ? knw_sockets : knw_http;
    int slot = 0;
    while (slot < count && slots[slot])
        ++slot;
    if (slot == count || (j->websocket && InterlockedCompareExchange(&knw_live_ws, 0, 0) > KNW_WS) || knw_sequence == UINT64_MAX) {
        knw_leave();
        return 0;
    }
    j->id = ++knw_sequence;
    slots[slot] = j;
    knw_leave();
    knw_start_timer();
    return j->id;
}

static KNW_UNUSED uint64_t knc_http_start(const char *method, const char *url, const char *headers, const void *body, uint64_t body_bytes, int64_t byte_limit, int timeout_ms, int credentials) {
    (void)credentials;
    if (body_bytes > INT_MAX || (!body && body_bytes))
        return 0;
    if (!timeout_ms)
        timeout_ms = 30000;
    knw_job *j = knw_new(0, method, url, headers, byte_limit, timeout_ms);
    if (!j)
        return 0;
    if (body_bytes) {
        j->request_body = malloc((size_t)body_bytes);
        if (!j->request_body) {
            knw_unref(j);
            return 0;
        }
        memcpy(j->request_body, body, (size_t)body_bytes);
        j->request_bytes = (size_t)body_bytes;
    }
    uint64_t id = knw_register(j);
    if (!id) {
        knw_unref(j);
        return 0;
    }
    knw_http_pump();
    return id;
}

static KNW_UNUSED int knc_http_poll(uint64_t id, knc_http_info *info) {
    if (info)
        memset(info, 0, sizeof *info);
    knw_enter();
    knw_job *j = knw_find(id, 0);
    if (j && info) {
        info->state = j->state;
        info->status = j->status;
        info->received = j->received;
        info->total = j->total;
    }
    knw_leave();
    return j != NULL;
}

static int64_t knw_http_copy(uint64_t id, void *destination, uint64_t capacity, int headers) {
    knw_enter();
    knw_job *j = knw_find(id, 0);
    int64_t result = -1;
    if (j && j->state == 2) {
        size_t n = headers ? j->response_headers_bytes : j->body_length;
        const void *data = headers ? (const void *)j->response_headers : (const void *)j->body;
        result = (int64_t)n;
        if (destination && capacity >= n && n)
            memcpy(destination, data, n);
    }
    knw_leave();
    return result;
}

static KNW_UNUSED int64_t knc_http_body(uint64_t id, void *destination, uint64_t capacity) {
    return knw_http_copy(id, destination, capacity, 0);
}

static KNW_UNUSED int64_t knc_http_headers(uint64_t id, void *destination, uint64_t capacity) {
    return knw_http_copy(id, destination, capacity, 1);
}

static int knw_error(uint64_t id, int websocket, char *destination, int capacity) {
    knw_enter();
    knw_job *j = knw_find(id, websocket);
    int n = knw_copy(j ? j->error : "stale or invalid client handle", destination, capacity);
    knw_leave();
    return n;
}

static KNW_UNUSED int knc_http_error(uint64_t id, char *destination, int capacity) {
    return knw_error(id, 0, destination, capacity);
}

static KNW_UNUSED int knc_http_set_limit(uint64_t id, int64_t limit) {
    if (limit < 0 || limit > INT_MAX)
        return 0;
    knw_job *j = knw_acquire(id, 0);
    if (!j)
        return 0;
    knw_enter();
    j->limit = limit;
    int over = j->received > limit || j->total > limit;
    if (over && j->state == 2)
        j->state = 1;
    knw_leave();
    if (over)
        knw_fail(j, "response exceeds byte limit", 0);
    knw_unref(j);
    return 1;
}

static KNW_UNUSED int knc_http_set_timeout(uint64_t id, int timeout) {
    if (timeout < 1)
        return 0;
    knw_enter();
    knw_job *j = knw_find(id, 0);
    if (j)
        j->deadline = GetTickCount64() + (ULONGLONG)timeout;
    knw_leave();
    return j != NULL;
}

static KNW_UNUSED void knc_http_cancel(uint64_t id) {
    knw_job *j = knw_acquire(id, 0);
    if (!j)
        return;
    knw_enter();
    int stop = j->state == 1;
    if (stop) {
        j->state = 4;
        snprintf(j->error, sizeof j->error, "request canceled");
    }
    knw_leave();
    if (stop)
        knw_stop(j);
    knw_unref(j);
}

static void knw_release(uint64_t id, int websocket) {
    int deferred = 0;
    knw_enter();
    knw_job *j = knw_find(id, websocket);
    if (j) {
        knw_ref(j);
        knw_job **slots = websocket ? knw_sockets : knw_http;
        int count = websocket ? KNW_WS : KNW_HTTP;
        for (int i = 0; i < count; i++)
            if (slots[i] == j) {
                slots[i] = NULL;
                break;
            }
        if (websocket && j->state == 2 && j->closing && j->socket) {
            for (int i = 0; i < KNW_WS; i++)
                if (!knw_closing[i]) {
                    knw_closing[i] = j;
                    j->retired = 1;
                    deferred = 1;
                    break;
                }
        }
        if (!deferred) {
            j->state = websocket ? 2 : 4;
            j->closing = 0;
        }
    }
    knw_leave();
    if (j) {
        if (deferred)
            knw_ws_write(j);
        else {
            knw_stop(j);
            knw_unref(j);
        }
        knw_unref(j);
    }
}

static KNW_UNUSED void knc_http_release(uint64_t id) {
    knw_release(id, 0);
}

static KNW_UNUSED uint64_t knc_ws_connect(const char *url, const char *headers, const char *protocols, int64_t message_limit, int64_t queued_limit, int timeout_ms) {
    if (!url || !headers || !protocols || strlen(protocols) > 4096 || !knw_tokens(protocols, 1))
        return 0;
    if (!message_limit)
        message_limit = KNW_DEFAULT;
    if (!queued_limit)
        queued_limit = KNW_DEFAULT;
    if (!timeout_ms)
        timeout_ms = 30000;
    if (queued_limit < 1 || queued_limit > INT_MAX)
        return 0;
    const char *scheme = !_strnicmp(url, "wss://", 6) ? "https://" : !_strnicmp(url, "ws://", 5) ? "http://"
                                                                                                 : NULL;
    if (!scheme)
        return 0;
    size_t old = scheme[4] == 's' ? 6 : 5;
    size_t n = strlen(url) + strlen(protocols) + 128;
    char *address = malloc(n), *raw = malloc(strlen(headers) + strlen(protocols) + 64);
    if (!address || !raw) {
        free(address);
        free(raw);
        return 0;
    }
    snprintf(address, n, "%s%s", scheme, url + old);
    snprintf(raw, strlen(headers) + strlen(protocols) + 64, "%s%s%s%s", headers, *protocols ? "Sec-WebSocket-Protocol: " : "", protocols, *protocols ? "\r\n" : "");
    /* Reserved handshake headers were checked before adding our protocol. */
    if (!knw_header_valid(headers, 1)) {
        free(address);
        free(raw);
        return 0;
    }
    knw_job *j = knw_new(1, "GET", address, headers, message_limit, timeout_ms);
    free(address);
    if (!j) {
        free(raw);
        return 0;
    }
    free(j->headers);
    j->headers = knw_wide(raw);
    free(raw);
    j->protocols = knw_strdup(protocols);
    j->queue_limit = queued_limit;
    if (!j->headers || !j->protocols) {
        knw_unref(j);
        return 0;
    }
    uint64_t id = knw_register(j);
    if (!id) {
        knw_unref(j);
        return 0;
    }
    knw_ref(j);
    knw_begin(j);
    knw_unref(j);
    return id;
}

static KNW_UNUSED int knc_ws_state(uint64_t id) {
    knw_enter();
    knw_job *j = knw_find(id, 1);
    int n = j ? j->state : 2;
    knw_leave();
    return n;
}

static KNW_UNUSED int knc_ws_error(uint64_t id, char *destination, int capacity) {
    return knw_error(id, 1, destination, capacity);
}

static KNW_UNUSED int knc_ws_send(uint64_t id, const void *bytes, uint64_t length, int binary) {
    if (length > INT_MAX || (!bytes && length) || (!binary && !knw_valid_utf8(bytes, (size_t)length)))
        return 0;
    knw_job *j = knw_acquire(id, 1);
    if (!j)
        return 0;
    knw_enter();
    int accepted = j->state == 1 && length <= (uint64_t)j->limit && length <= (uint64_t)((size_t)j->queue_limit - j->out_bytes) && j->out_count < 128;
    if (accepted) {
        knw_packet *packet = calloc(1, sizeof *packet);
        if (packet)
            packet->data = malloc(length ? (size_t)length : 1);
        if (!packet || !packet->data) {
            knw_packet_free(packet);
            accepted = 0;
        } else {
            if (length)
                memcpy(packet->data, bytes, (size_t)length);
            packet->length = (size_t)length;
            packet->binary = binary != 0;
            if (j->out_tail)
                j->out_tail->next = packet;
            else
                j->out_head = packet;
            j->out_tail = packet;
            j->out_bytes += (size_t)length;
            ++j->out_count;
        }
    }
    knw_leave();
    if (accepted)
        knw_ws_write(j);
    knw_unref(j);
    return accepted;
}

static KNW_UNUSED int64_t knc_ws_receive(uint64_t id, void *destination, uint64_t capacity, int consume, int *binary) {
    if (binary)
        *binary = 0;
    knw_job *j = knw_acquire(id, 1);
    if (!j)
        return -1;
    knw_packet *removed = NULL;
    int64_t result = -1;
    knw_enter();
    knw_packet *packet = j->in_head;
    if (packet) {
        result = (int64_t)packet->length;
        if (binary)
            *binary = packet->binary;
        if (consume && capacity >= packet->length && (destination || !packet->length)) {
            if (packet->length)
                memcpy(destination, packet->data, packet->length);
            j->in_head = packet->next;
            if (!j->in_head)
                j->in_tail = NULL;
            j->in_bytes -= packet->length;
            --j->in_count;
            removed = packet;
        }
    }
    knw_leave();
    knw_packet_free(removed);
    if (removed)
        knw_ws_read(j);
    knw_unref(j);
    return result;
}

static KNW_UNUSED int64_t knc_ws_buffered(uint64_t id) {
    knw_enter();
    knw_job *j = knw_find(id, 1);
    int64_t n = j ? (int64_t)j->out_bytes : 0;
    knw_leave();
    return n;
}

static KNW_UNUSED int knc_ws_protocol(uint64_t id, char *destination, int capacity) {
    knw_enter();
    knw_job *j = knw_find(id, 1);
    int n = knw_copy(j && j->selected ? j->selected : "", destination, capacity);
    knw_leave();
    return n;
}

static KNW_UNUSED void knc_ws_close(uint64_t id, int code, const char *reason) {
    knw_job *j = knw_acquire(id, 1);
    if (!j)
        return;
    if (!reason)
        reason = "";
    size_t length = strlen(reason);
    if (code < 1000 || code >= 5000 || code == 1004 || code == 1005 || code == 1006 || code == 1015 || length > 123 || !knw_valid_utf8((const unsigned char *)reason, length)) {
        knw_fail(j, "invalid WebSocket close code/reason", 0);
        knw_unref(j);
        return;
    }
    knw_enter();
    int connecting = j->state == 0;
    int change = connecting || j->state == 1;
    if (change) {
        j->state = 2;
        j->closing = !connecting;
        j->deadline = GetTickCount64() + 5000;
        j->close_code = (USHORT)code;
        memcpy(j->close_reason, reason, length + 1);
    }
    knw_leave();
    if (change) {
        if (connecting)
            knw_stop(j);
        else
            knw_ws_write(j);
    }
    knw_unref(j);
}

static KNW_UNUSED void knc_ws_release(uint64_t id) {
    knw_release(id, 1);
}

#undef KNW_UNUSED
#endif
