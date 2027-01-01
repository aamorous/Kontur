/* Apple's platform trust store, with explicit chain + peer-name validation.
 * SecureTransport works over std:net's existing nonblocking socket. */
#include "apple.h"
#if defined(__APPLE__)
#include <Security/SecureTransport.h>
#include <Security/SecTrust.h>
#include <Security/SecPolicy.h>
#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

typedef struct {
    SSLContextRef ssl;
    CFStringRef host;
    int fd, want, verified;
    unsigned char pending[16384];
    int pending_length;
    OSStatus last;
    char message[256];
} katls_client;

static __thread char katls_last_error[256];

static OSStatus katls_recv(SSLConnectionRef raw, void *bytes, size_t *count) {
    katls_client *client = (katls_client *)raw;
    size_t requested = *count;
    ssize_t n = recv(client->fd, bytes, requested, 0);
    if (n > 0) {
        *count = (size_t)n;
        client->want = 2;
        return (size_t)n == requested ? noErr : errSSLWouldBlock;
    }
    *count = 0;
    client->want = 2;
    if (!n)
        return errSSLClosedAbort;
    return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR ? errSSLWouldBlock : errSecIO;
}

static OSStatus katls_send(SSLConnectionRef raw, const void *bytes, size_t *count) {
    katls_client *client = (katls_client *)raw;
    size_t requested = *count;
    ssize_t n = send(client->fd, bytes, requested, 0);
    if (n >= 0) {
        *count = (size_t)n;
        client->want = 3;
        return (size_t)n == requested ? noErr : errSSLWouldBlock;
    }
    *count = 0;
    client->want = 3;
    return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR ? errSSLWouldBlock : errSecIO;
}

static void katls_reason(katls_client *client, OSStatus status) {
    client->last = status;
    CFStringRef message = SecCopyErrorMessageString(status, NULL);
    if (!message || !CFStringGetCString(message, client->message, sizeof client->message, kCFStringEncodingUTF8))
        snprintf(client->message, sizeof client->message, "TLS: Security.framework status %d", (int)status);
    if (message)
        CFRelease(message);
    snprintf(katls_last_error, sizeof katls_last_error, "%s", client->message);
}

static int katls_verify(katls_client *client) {
    SecTrustRef trust = NULL;
    OSStatus status = SSLCopyPeerTrust(client->ssl, &trust);
    if (status || !trust) {
        katls_reason(client, status ? status : errSecNotTrusted);
        return 0;
    }
    SecPolicyRef policy = SecPolicyCreateSSL(true, client->host);
    if (!policy) {
        CFRelease(trust);
        katls_reason(client, errSecAllocate);
        return 0;
    }
    status = SecTrustSetPolicies(trust, policy);
    /* The TLS server supplies its chain; do not introduce hidden AIA/OCSP fetches. */
    if (!status)
        status = SecTrustSetNetworkFetchAllowed(trust, false);
    CFErrorRef error = NULL;
    int verified = !status && SecTrustEvaluateWithError(trust, &error);
    if (!verified) {
        katls_reason(client, status ? status : errSecNotTrusted);
        if (error) {
            CFStringRef text = CFErrorCopyDescription(error);
            if (text) {
                (void)CFStringGetCString(text, client->message, sizeof client->message, kCFStringEncodingUTF8);
                CFRelease(text);
            }
        }
    }
    if (error)
        CFRelease(error);
    CFRelease(policy);
    CFRelease(trust);
    client->verified = verified;
    return verified;
}

static void katls_destroy(void *raw) {
    katls_client *client = raw;
    if (!client)
        return;
    if (client->ssl)
        CFRelease(client->ssl);
    if (client->host)
        CFRelease(client->host);
    free(client);
}

static void *katls_create(int fd, const char *host) {
    katls_last_error[0] = 0;
    if (fd < 0 || !host || !*host || strlen(host) > 253) {
        snprintf(katls_last_error, sizeof katls_last_error, "TLS: invalid fd or hostname");
        return NULL;
    }
    katls_client *client = calloc(1, sizeof *client);
    if (!client) {
        snprintf(katls_last_error, sizeof katls_last_error, "TLS: out of memory");
        return NULL;
    }
    client->fd = fd;
    client->want = 2;
    client->ssl = SSLCreateContext(NULL, kSSLClientSide, kSSLStreamType);
    client->host = CFStringCreateWithCString(NULL, host, kCFStringEncodingUTF8);
    if (!client->ssl || !client->host) {
        katls_reason(client, errSecAllocate);
        katls_destroy(client);
        return NULL;
    }
    OSStatus status = SSLSetIOFuncs(client->ssl, katls_recv, katls_send);
    if (!status)
        status = SSLSetConnection(client->ssl, client);
    if (!status)
        status = SSLSetPeerDomainName(client->ssl, host, strlen(host));
    if (!status)
        status = SSLSetProtocolVersionMin(client->ssl, kTLSProtocol12);
    if (!status)
        status = SSLSetSessionOption(client->ssl, kSSLSessionOptionBreakOnServerAuth, true);
    if (status) {
        katls_reason(client, status);
        katls_destroy(client);
        return NULL;
    }
    return client;
}

static int katls_handshake(void *raw) {
    katls_client *client = raw;
    OSStatus status = SSLHandshake(client->ssl);
    if (status == errSSLServerAuthCompleted) {
        if (!katls_verify(client))
            return -1;
        status = SSLHandshake(client->ssl);
    }
    if (status == noErr) {
        if (!client->verified && !katls_verify(client))
            return -1;
        client->last = noErr;
        return 1;
    }
    katls_reason(client, status);
    return -1;
}

static int katls_read(void *raw, void *buffer, int length) {
    katls_client *client = raw;
    size_t n = 0;
    if (!buffer || length <= 0) {
        katls_reason(client, errSecParam);
        return -1;
    }
    OSStatus status = SSLRead(client->ssl, buffer, (size_t)length, &n);
    if (n) {
        client->last = noErr;
        return (int)n;
    }
    katls_reason(client, status);
    return -1;
}

static int katls_write(void *raw, const void *buffer, int length) {
    katls_client *client = raw;
    size_t n = 0;
    if (!buffer || length <= 0) {
        katls_reason(client, errSecParam);
        return -1;
    }
    if (client->pending_length) {
        if (length < client->pending_length || memcmp(buffer, client->pending, (size_t)client->pending_length)) {
            katls_reason(client, errSecParam);
            return -1;
        }
    } else {
        client->pending_length = length > (int)sizeof client->pending ? (int)sizeof client->pending : length;
        memcpy(client->pending, buffer, (size_t)client->pending_length);
    }
    OSStatus status = SSLWrite(client->ssl, client->pending, (size_t)client->pending_length, &n);
    if (n) {
        client->pending_length = 0;
        client->last = noErr;
        return (int)n;
    }
    if (status != errSSLWouldBlock)
        client->pending_length = 0;
    katls_reason(client, status);
    return -1;
}

static int katls_error(const void *raw, int result) {
    const katls_client *client = raw;
    if (result > 0)
        return 0;
    if (client->last == errSSLWouldBlock)
        return client->want;
    if (client->last == errSSLClosedGraceful)
        return 6;
    if (client->last == errSSLClosedAbort)
        return 5;
    return 1;
}

static int katls_shutdown(void *raw) {
    return SSLClose(((katls_client *)raw)->ssl) == noErr;
}

static const char *katls_message(const void *raw) {
    const katls_client *client = raw;
    return client && client->message[0] ? client->message : katls_last_error;
}

const ktls_provider *kontur_tls_platform_provider(void) {
    static const ktls_provider provider = {
        1, sizeof(ktls_provider), "Apple Security.framework (TLS 1.2)", katls_create, katls_handshake,
        katls_read, katls_write, katls_error, katls_shutdown, katls_destroy, katls_message};
    return &provider;
}

#pragma clang diagnostic pop
#endif
