#ifndef KONTUR_TLS_PROVIDER_H
#define KONTUR_TLS_PROVIDER_H
#include <stdint.h>

/* Private transport ABI used by std:net. Socket ownership stays in std:net.
 * error() uses the SSL-compatible WANT_READ=2, WANT_WRITE=3, EOF=5/6 codes.
 * A handshake succeeds only after chain AND peer-name verification. */
typedef struct ktls_provider {
    uint32_t abi, size;
    const char *name;
    void *(*create)(int fd, const char *hostname);
    int (*handshake)(void *connection);
    int (*read)(void *connection, void *buffer, int length);
    int (*write)(void *connection, const void *buffer, int length);
    int (*error)(const void *connection, int result);
    int (*shutdown)(void *connection);
    void (*destroy)(void *connection);
    const char *(*message)(const void *connection);
} ktls_provider;

typedef const ktls_provider *(*ktls_describe)(void);
#endif
