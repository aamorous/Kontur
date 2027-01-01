/* MbedTLS is a transport only. std:net owns connect/poll/send queues and fds. */
#include "provider.h"
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#include "mbedtls/ctr_drbg.h"
#include "mbedtls/entropy.h"
#include "mbedtls/error.h"
#include "mbedtls/net_sockets.h"
#include "mbedtls/ssl.h"
#include "mbedtls/x509_crt.h"
#include "psa/crypto.h"
#if !defined(MBEDTLS_THREADING_C) || !defined(MBEDTLS_THREADING_PTHREAD)
#error "Kontur TLS requires the shared PSA key store's pthread locking"
#endif

typedef struct {
    mbedtls_ssl_context ssl;
    mbedtls_ssl_config config;
    mbedtls_entropy_context entropy;
    mbedtls_ctr_drbg_context random;
    int fd, last;
    unsigned char pending[16384];
    int pending_length;
    char message[256];
} ktls_client;

static pthread_once_t ktls_ca_once = PTHREAD_ONCE_INIT;
static mbedtls_x509_crt ktls_ca;
static int ktls_ca_ready;
static char ktls_ca_error[256];
static __thread char ktls_last_error[256];

static void ktls_ca_load(void) {
    mbedtls_x509_crt_init(&ktls_ca);
    const char *file = getenv("SSL_CERT_FILE"), *directory = getenv("SSL_CERT_DIR");
    int configured = (file && *file) || (directory && *directory);
    int status = 0;
    if (psa_crypto_init() != PSA_SUCCESS) {
        snprintf(ktls_ca_error, sizeof ktls_ca_error, "TLS: secure crypto initialization failed");
        return;
    }
    if (file && *file) {
        status = mbedtls_x509_crt_parse_file(&ktls_ca, file);
        if (status < 0 || !ktls_ca.raw.p)
            goto failed;
    }
    if (directory && *directory) {
        status = mbedtls_x509_crt_parse_path(&ktls_ca, directory);
        if (status < 0 || !ktls_ca.raw.p)
            goto failed;
    }
    if (!configured) {
#ifdef __ANDROID__
        /* Conscrypt's updatable Android 14+ store, then the older system store.
         * No application-shipped trust-all callback or private OpenSSL API. */
        status = mbedtls_x509_crt_parse_path(&ktls_ca, "/apex/com.android.conscrypt/cacerts");
        if (!ktls_ca.raw.p)
            status = mbedtls_x509_crt_parse_path(&ktls_ca, "/system/etc/security/cacerts");
#else
        status = mbedtls_x509_crt_parse_file(&ktls_ca, "/etc/ssl/certs/ca-certificates.crt");
        if (!ktls_ca.raw.p)
            status = mbedtls_x509_crt_parse_file(&ktls_ca, "/etc/pki/tls/certs/ca-bundle.crt");
#endif
        if (!ktls_ca.raw.p)
            goto failed;
    }
    ktls_ca_ready = 1;
    return;
failed:
    snprintf(ktls_ca_error, sizeof ktls_ca_error, "TLS: no readable trusted CA certificates (%d)", status);
    mbedtls_x509_crt_free(&ktls_ca);
}

static void ktls_reason(ktls_client *client, int status) {
    client->last = status;
    mbedtls_strerror(status, client->message, sizeof client->message);
    snprintf(ktls_last_error, sizeof ktls_last_error, "%s", client->message);
}

static int ktls_send(void *raw, const unsigned char *bytes, size_t count) {
    ktls_client *client = raw;
#ifdef MSG_NOSIGNAL
    ssize_t n = send(client->fd, bytes, count, MSG_NOSIGNAL);
#else
    ssize_t n = send(client->fd, bytes, count, 0);
#endif
    if (n >= 0)
        return (int)n;
    if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)
        return MBEDTLS_ERR_SSL_WANT_WRITE;
    return MBEDTLS_ERR_NET_SEND_FAILED;
}

static int ktls_recv(void *raw, unsigned char *bytes, size_t count) {
    ktls_client *client = raw;
    ssize_t n = recv(client->fd, bytes, count, 0);
    if (n >= 0)
        return (int)n;
    if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)
        return MBEDTLS_ERR_SSL_WANT_READ;
    return MBEDTLS_ERR_NET_RECV_FAILED;
}

static void ktls_destroy(void *raw) {
    ktls_client *client = raw;
    if (!client)
        return;
    mbedtls_ssl_free(&client->ssl);
    mbedtls_ssl_config_free(&client->config);
    mbedtls_ctr_drbg_free(&client->random);
    mbedtls_entropy_free(&client->entropy);
    free(client);
}

static void *ktls_create(int fd, const char *hostname) {
    ktls_last_error[0] = 0;
    if (fd < 0 || !hostname || !*hostname || strlen(hostname) > 253) {
        snprintf(ktls_last_error, sizeof ktls_last_error, "TLS: invalid fd or hostname");
        return NULL;
    }
    pthread_once(&ktls_ca_once, ktls_ca_load);
    if (!ktls_ca_ready) {
        snprintf(ktls_last_error, sizeof ktls_last_error, "%s", ktls_ca_error);
        return NULL;
    }
    ktls_client *client = calloc(1, sizeof *client);
    if (!client) {
        snprintf(ktls_last_error, sizeof ktls_last_error, "TLS: out of memory");
        return NULL;
    }
    client->fd = fd;
    mbedtls_ssl_init(&client->ssl);
    mbedtls_ssl_config_init(&client->config);
    mbedtls_entropy_init(&client->entropy);
    mbedtls_ctr_drbg_init(&client->random);
    static const unsigned char personalization[] = "Kontur TLS client";
    int status = mbedtls_ctr_drbg_seed(&client->random, mbedtls_entropy_func, &client->entropy,
                                       personalization, sizeof personalization - 1);
    if (!status)
        status = mbedtls_ssl_config_defaults(&client->config, MBEDTLS_SSL_IS_CLIENT,
                                             MBEDTLS_SSL_TRANSPORT_STREAM, MBEDTLS_SSL_PRESET_DEFAULT);
    if (status)
        goto failed;
    mbedtls_ssl_conf_authmode(&client->config, MBEDTLS_SSL_VERIFY_REQUIRED);
    mbedtls_ssl_conf_ca_chain(&client->config, &ktls_ca, NULL);
    mbedtls_ssl_conf_rng(&client->config, mbedtls_ctr_drbg_random, &client->random);
    mbedtls_ssl_conf_min_tls_version(&client->config, MBEDTLS_SSL_VERSION_TLS1_2);
    status = mbedtls_ssl_setup(&client->ssl, &client->config);
    /* This configures both SNI and certificate peer-name verification. */
    if (!status)
        status = mbedtls_ssl_set_hostname(&client->ssl, hostname);
    if (status)
        goto failed;
    mbedtls_ssl_set_bio(&client->ssl, client, ktls_send, ktls_recv, NULL);
    return client;
failed:
    ktls_reason(client, status);
    ktls_destroy(client);
    return NULL;
}

static int ktls_handshake(void *raw) {
    ktls_client *client = raw;
    int status = mbedtls_ssl_handshake(&client->ssl);
    if (!status) {
        uint32_t flags = mbedtls_ssl_get_verify_result(&client->ssl);
        if (!flags) {
            client->last = 0;
            return 1;
        }
        status = MBEDTLS_ERR_X509_CERT_VERIFY_FAILED;
    }
    ktls_reason(client, status);
    uint32_t flags = mbedtls_ssl_get_verify_result(&client->ssl);
    if (flags && flags != UINT32_MAX && status != MBEDTLS_ERR_SSL_WANT_READ && status != MBEDTLS_ERR_SSL_WANT_WRITE)
        (void)mbedtls_x509_crt_verify_info(client->message, sizeof client->message, "", flags);
    return -1;
}

static int ktls_read(void *raw, void *buffer, int length) {
    ktls_client *client = raw;
    if (!buffer || length <= 0) {
        ktls_reason(client, MBEDTLS_ERR_SSL_BAD_INPUT_DATA);
        return -1;
    }
    int status = mbedtls_ssl_read(&client->ssl, buffer, (size_t)length);
    if (status > 0) {
        client->last = 0;
        return status;
    }
    ktls_reason(client, status ? status : MBEDTLS_ERR_SSL_CONN_EOF);
    return -1;
}

static int ktls_write(void *raw, const void *buffer, int length) {
    ktls_client *client = raw;
    if (!buffer || length <= 0) {
        ktls_reason(client, MBEDTLS_ERR_SSL_BAD_INPUT_DATA);
        return -1;
    }
    /* std:net may append/reallocate its send queue after WANT_WRITE. Keep the
     * exact retry address/length MbedTLS requires, without a per-write malloc. */
    if (client->pending_length) {
        if (length < client->pending_length || memcmp(buffer, client->pending, (size_t)client->pending_length)) {
            ktls_reason(client, MBEDTLS_ERR_SSL_BAD_INPUT_DATA);
            return -1;
        }
    } else {
        client->pending_length = length > (int)sizeof client->pending ? (int)sizeof client->pending : length;
        memcpy(client->pending, buffer, (size_t)client->pending_length);
    }
    int status = mbedtls_ssl_write(&client->ssl, client->pending, (size_t)client->pending_length);
    if (status > 0) {
        client->pending_length = 0;
        client->last = 0;
        return status;
    }
    if (status != MBEDTLS_ERR_SSL_WANT_READ && status != MBEDTLS_ERR_SSL_WANT_WRITE)
        client->pending_length = 0;
    ktls_reason(client, status);
    return -1;
}

static int ktls_error(const void *raw, int result) {
    const ktls_client *client = raw;
    if (result > 0)
        return 0;
    if (client->last == MBEDTLS_ERR_SSL_WANT_READ)
        return 2;
    if (client->last == MBEDTLS_ERR_SSL_WANT_WRITE)
        return 3;
    if (client->last == MBEDTLS_ERR_SSL_PEER_CLOSE_NOTIFY)
        return 6;
    if (client->last == MBEDTLS_ERR_SSL_CONN_EOF)
        return 5;
    return 1;
}

static int ktls_shutdown(void *raw) {
    ktls_client *client = raw;
    return mbedtls_ssl_close_notify(&client->ssl) == 0;
}

static const char *ktls_message(const void *raw) {
    const ktls_client *client = raw;
    return client && client->message[0] ? client->message : ktls_last_error;
}

__attribute__((visibility("default"))) const ktls_provider *kontur_tls_provider(void) {
    static const ktls_provider provider = {
        1, sizeof(ktls_provider), "MbedTLS 3.6.7", ktls_create, ktls_handshake,
        ktls_read, ktls_write, ktls_error, ktls_shutdown, ktls_destroy, ktls_message};
    return &provider;
}
