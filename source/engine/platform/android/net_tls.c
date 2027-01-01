// net_tls.c — a TCP connection, with TLS when asked (mbedTLS), behind five
// calls for net_socket.odin: the Android build's network (Android's own TLS
// isn't open to apps), also usable on a desktop to try it
// (-define:NET_SOCKETS=true). mbedTLS's structures stay in C, so the Odin side
// needs no layouts. Certificates are checked against the system's
// (Android: /apex/com.android.conscrypt/cacerts, /system/etc/security/cacerts;
// elsewhere what net_tls_init is given).
//
// A connection is non-blocking; every mbedTLS call on it holds its lock, so
// the game's thread can send while the worker waits for data (in poll(),
// outside the lock).
#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "mbedtls/ctr_drbg.h"
#include "mbedtls/entropy.h"
#include "mbedtls/error.h"
#include "mbedtls/net_sockets.h"
#include "mbedtls/ssl.h"
#include "mbedtls/x509_crt.h"
#include "psa/crypto.h"

typedef struct {
    mbedtls_net_context net;
    mbedtls_ssl_context ssl;
    int secure;
    pthread_mutex_t lock;
} Conn;

static mbedtls_entropy_context entropy;
static mbedtls_ctr_drbg_context drbg;
static mbedtls_x509_crt cas;
static mbedtls_ssl_config conf;
static int ready, ca_count;

// The CA folders (';'-separated); how many certificates were read, or -1.
int net_tls_init(const char *ca_dirs) {
    if (ready)
        return ca_count;
    if (psa_crypto_init() != PSA_SUCCESS)
        return -1; // TLS 1.3 needs it
    mbedtls_entropy_init(&entropy);
    mbedtls_ctr_drbg_init(&drbg);
    if (mbedtls_ctr_drbg_seed(&drbg, mbedtls_entropy_func, &entropy, (const unsigned char *)"engine", 6) != 0)
        return -1;
    mbedtls_x509_crt_init(&cas);
    char dirs[1024];
    snprintf(dirs, sizeof dirs, "%s", ca_dirs ? ca_dirs : "");
    for (char *d = strtok(dirs, ";"); d; d = strtok(NULL, ";")) {
        mbedtls_x509_crt_parse_path(&cas, d); // >= 0: some may not parse, fine
    }
    for (mbedtls_x509_crt *c = &cas; c && c->raw.len > 0; c = c->next)
        ca_count++;
    mbedtls_ssl_config_init(&conf);
    if (mbedtls_ssl_config_defaults(&conf, MBEDTLS_SSL_IS_CLIENT, MBEDTLS_SSL_TRANSPORT_STREAM, MBEDTLS_SSL_PRESET_DEFAULT) != 0)
        return -1;
    mbedtls_ssl_conf_authmode(&conf, MBEDTLS_SSL_VERIFY_REQUIRED);
    mbedtls_ssl_conf_ca_chain(&conf, &cas, NULL);
    mbedtls_ssl_conf_rng(&conf, mbedtls_ctr_drbg_random, &drbg);
    ready = 1;
    return ca_count;
}

static int wait_fd(int fd, int write, int ms) {
    struct pollfd p = {fd, (short)(write ? POLLOUT : POLLIN), 0};
    return poll(&p, 1, ms) > 0;
}

// Connected (and, if secure, through the TLS handshake with the name
// checked), or NULL with the reason in err.
void *net_tls_connect(const char *host, const char *port, int secure, char *err, int err_len) {
    err[0] = 0;
    if (!ready) {
        snprintf(err, err_len, "TLS not set up");
        return NULL;
    }
    Conn *c = calloc(1, sizeof(Conn));
    mbedtls_net_init(&c->net);
    pthread_mutex_init(&c->lock, NULL);
    int r = mbedtls_net_connect(&c->net, host, port, MBEDTLS_NET_PROTO_TCP);
    if (r != 0) {
        snprintf(err, err_len, "can't connect to %s:%s", host, port);
        free(c);
        return NULL;
    }
    mbedtls_net_set_nonblock(&c->net);
    c->secure = secure;
    if (secure) {
        mbedtls_ssl_init(&c->ssl);
        if ((r = mbedtls_ssl_setup(&c->ssl, &conf)) == 0 && (r = mbedtls_ssl_set_hostname(&c->ssl, host)) == 0) {
            mbedtls_ssl_set_bio(&c->ssl, &c->net, mbedtls_net_send, mbedtls_net_recv, NULL);
            int waited = 0;
            while ((r = mbedtls_ssl_handshake(&c->ssl)) == MBEDTLS_ERR_SSL_WANT_READ || r == MBEDTLS_ERR_SSL_WANT_WRITE) {
                if (waited >= 15000)
                    break;
                wait_fd(c->net.fd, r == MBEDTLS_ERR_SSL_WANT_WRITE, 200);
                waited += 200;
            }
        }
        if (r != 0) {
            uint32_t flags = mbedtls_ssl_get_verify_result(&c->ssl);
            char why[160];
            mbedtls_strerror(r, why, sizeof why);
            if (flags != 0 && flags != (uint32_t)-1)
                snprintf(err, err_len, "TLS to %s: certificate not trusted (%s)", host, why);
            else
                snprintf(err, err_len, "TLS to %s: %s", host, why);
            mbedtls_ssl_free(&c->ssl);
            mbedtls_net_free(&c->net);
            free(c);
            return NULL;
        }
    }
    return c;
}

// All of buf; 0 ok, -1 failed.
int net_tls_send(void *conn, const void *buf, int len) {
    Conn *c = conn;
    const unsigned char *p = buf;
    pthread_mutex_lock(&c->lock);
    int done = 0, waited = 0;
    while (done < len) {
        int r = c->secure ? mbedtls_ssl_write(&c->ssl, p + done, (size_t)(len - done))
                          : mbedtls_net_send(&c->net, p + done, (size_t)(len - done));
        if (r == MBEDTLS_ERR_SSL_WANT_WRITE || r == MBEDTLS_ERR_SSL_WANT_READ) {
            if (waited >= 15000)
                break;
            wait_fd(c->net.fd, r == MBEDTLS_ERR_SSL_WANT_WRITE, 200);
            waited += 200;
            continue;
        }
        if (r <= 0)
            break;
        done += r;
    }
    pthread_mutex_unlock(&c->lock);
    return done == len ? 0 : -1;
}

// What arrives within wait_ms, up to len: its size, 0 if nothing came, -1
// once the connection is closed or failed.
int net_tls_recv(void *conn, void *buf, int len, int wait_ms) {
    Conn *c = conn;
    // Already decrypted and waiting: no need to wait for the socket.
    if (!(c->secure && mbedtls_ssl_get_bytes_avail(&c->ssl) > 0) && !wait_fd(c->net.fd, 0, wait_ms))
        return 0;
    pthread_mutex_lock(&c->lock);
    int r = c->secure ? mbedtls_ssl_read(&c->ssl, buf, (size_t)len) : mbedtls_net_recv(&c->net, buf, (size_t)len);
    pthread_mutex_unlock(&c->lock);
    if (r > 0)
        return r;
    if (r == MBEDTLS_ERR_SSL_WANT_READ || r == MBEDTLS_ERR_SSL_WANT_WRITE)
        return 0;
    if (r == MBEDTLS_ERR_SSL_RECEIVED_NEW_SESSION_TICKET)
        return 0; // TLS 1.3, not data
    return -1; // 0: closed; anything else: failed
}

void net_tls_close(void *conn) {
    Conn *c = conn;
    if (c->secure) {
        mbedtls_ssl_close_notify(&c->ssl);
        mbedtls_ssl_free(&c->ssl);
    }
    mbedtls_net_free(&c->net);
    pthread_mutex_destroy(&c->lock);
    free(c);
}
