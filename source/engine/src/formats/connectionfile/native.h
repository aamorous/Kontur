#ifndef KC_CONNECTION_CRYPTO_H
#define KC_CONNECTION_CRYPTO_H
#include <stdint.h>
void kc_document_sign(uint8_t *signature, const uint8_t *seed, const uint8_t *message, int size);
int kc_document_check(const uint8_t *signature, const uint8_t *public_key, const uint8_t *message, int size);
void kc_public_key(uint8_t *out, const uint8_t *seed);
#endif
