#ifndef KENGINE_MUSICFILE_H
#define KENGINE_MUSICFILE_H

#include <stdint.h>

void *kmf_request(int operation, const unsigned char *location, int length,
    int64_t start_us, int64_t duration_us);
void kmf_free(void *result);
int kmf_status(const void *result);
const unsigned char *kmf_bytes(const void *result, int field, int *length);
int64_t kmf_duration(const void *result);
int kmf_rate(const void *result);
const float *kmf_samples(const void *result, int *count);

#endif
