#ifndef KONTUR_MBEDTLS_CONFIG_H
#define KONTUR_MBEDTLS_CONFIG_H
#include "mbedtls/mbedtls_config.h"
/* TLS 1.2/1.3 and modern cipher defaults from the pinned security release.
 * PSA's global key store needs real locking across simultaneous TLS clients. */
#define MBEDTLS_THREADING_C
#define MBEDTLS_THREADING_PTHREAD
#endif
