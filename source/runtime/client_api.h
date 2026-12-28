#ifndef KONTUR_CLIENT_API_H
#define KONTUR_CLIENT_API_H
#include <stdint.h>
#include <stddef.h>

/* Private platform ABI. Headers are UTF-8 name: value\r\n records.
 * Inputs are copied before returning; positive ids carry slot generations.
 * HTTP states: Invalid=0, Loading=1, Ready=2, Failed=3, Canceled=4.
 * WS states: Connecting=0, Open=1, Closed=2, Failed=3. */
typedef struct knc_http_info {
    int32_t state, status;
    int64_t received, total;
} knc_http_info;

static uint64_t knc_http_start(const char *method, const char *url, const char *headers,
                               const void *body, uint64_t body_bytes, int64_t byte_limit, int timeout_ms, int credentials);
/* Poll always initializes info. 0 means invalid; 1 means an existing id. */
static int knc_http_poll(uint64_t id, knc_http_info *info);
/* NULL destination queries immutable Ready data size; no partial copies.
 * Returns needed length, or -1 for invalid/wrong state. */
static int64_t knc_http_body(uint64_t id, void *destination, uint64_t capacity);
static int64_t knc_http_headers(uint64_t id, void *destination, uint64_t capacity);
/* Diagnostic copy is NUL-terminated; result is full length without NUL. */
static int knc_http_error(uint64_t id, char *destination, int capacity);
static int knc_http_set_limit(uint64_t id, int64_t byte_limit);
static int knc_http_set_timeout(uint64_t id, int timeout_ms);
static void knc_http_cancel(uint64_t id);
static void knc_http_release(uint64_t id);
/* Protocols are comma-separated RFC token names, or empty. Browser rejects
 * nonempty custom handshake headers. Limits include queued fragments. */
static uint64_t knc_ws_connect(const char *url, const char *headers, const char *protocols,
                               int64_t message_limit, int64_t queued_limit, int timeout_ms);
static int knc_ws_state(uint64_t id);
static int knc_ws_error(uint64_t id, char *destination, int capacity);
/* 1 accepted, 0 closed/backpressured; backpressure preserves Open state. */
static int knc_ws_send(uint64_t id, const void *bytes, uint64_t length, int binary);
/* -1 none; >=0 is first message size, including empty messages.
 * consume=0 only queries. consume=1 atomically copies/removes if cap fits. */
static int64_t knc_ws_receive(uint64_t id, void *destination, uint64_t capacity,
                              int consume, int *binary);
static int64_t knc_ws_buffered(uint64_t id);
static int knc_ws_protocol(uint64_t id, char *destination, int capacity);
static void knc_ws_close(uint64_t id, int code, const char *reason);
static void knc_ws_release(uint64_t id);
#endif
