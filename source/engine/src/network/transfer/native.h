#ifndef KENGINE_TRANSFER_NATIVE_H
#define KENGINE_TRANSFER_NATIVE_H
#include <stdint.h>
uint32_t ktf_start(const char *path, const char *headers, int image, int encoded_limit, int decoded_limit, int timeout_ms);
void ktf_execute(uint32_t id);
int ktf_status(uint32_t id);
uint64_t ktf_received(uint32_t id);
uint64_t ktf_total(uint32_t id);
uint64_t ktf_size(uint32_t id);
int ktf_width(uint32_t id);
int ktf_height(uint32_t id);
int ktf_error(uint32_t id, char *buffer, int capacity);
unsigned char *ktf_take(uint32_t id);
unsigned char *ktf_read_window(uint32_t id, int offset, int count);
void ktf_cancel(uint32_t id);
void ktf_close(uint32_t id);
void ktf_free(void *data);
#endif
