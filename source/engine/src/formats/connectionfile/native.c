#include "native.h"
#include <string.h>
/* The common Monocypher unit is linked once by the Kontur import. Only
   the optional Ed25519 extension belongs to the connection-file adapter. */
#include <monocypher/monocypher.h>
#include "vendor/monocypher-ed25519.c"
static void make_key(uint8_t secret[64], uint8_t public_key[32], const uint8_t *seed) {
    uint8_t copy[32];
    memcpy(copy, seed, sizeof(copy));
    crypto_ed25519_key_pair(secret, public_key, copy);
}
void kc_document_sign(uint8_t *signature, const uint8_t *seed, const uint8_t *message, int size) {
    uint8_t secret[64], public_key[32];
    make_key(secret, public_key, seed);
    crypto_ed25519_sign(signature, secret, message, (size_t)size);
    crypto_wipe(secret, sizeof(secret));
}
int kc_document_check(const uint8_t *signature, const uint8_t *public_key, const uint8_t *message, int size) {
    return crypto_ed25519_check(signature, public_key, message, (size_t)size);
}
void kc_public_key(uint8_t *out, const uint8_t *seed) {
    uint8_t secret[64];
    make_key(secret, out, seed);
    crypto_wipe(secret, sizeof(secret));
}
