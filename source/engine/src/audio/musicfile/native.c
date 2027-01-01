#if defined(__linux__) && !defined(__ANDROID__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif
#include "internal.h"

#include <stdlib.h>
#include <string.h>

int kmf_set_bytes(KmfResult *result, int field, const unsigned char *bytes, int length) {
    int limit = field == KMF_ART ? KMF_MAX_ART : KMF_MAX_TEXT;
    if (length < 0 || length > limit) return KMF_LIMIT;
    if (length == 0) return KMF_OK;
    unsigned char *copy = malloc((size_t)length);
    if (!copy) return KMF_LIMIT;
    memcpy(copy, bytes, (size_t)length);
    result->bytes[field] = (KmfBytes){copy, length};
    return KMF_OK;
}

void *kmf_request(int operation, const unsigned char *location, int length,
        int64_t start, int64_t duration) {
    KmfResult *result = calloc(1, sizeof(*result));
    if (!result) return NULL;
    result->status = KMF_INVALID;
    if (operation < KMF_PICK || operation > KMF_RELEASE ||
        length < 0 || length > KMF_MAX_TEXT ||
        (length && (!location || memchr(location, 0, (size_t)length))) ||
        (operation >= KMF_INFO && length == 0) ||
        (operation == KMF_CLIP &&
            (start < 0 || start > INT64_C(3153600000000000) || duration <= 0 || duration > 30000000)))
        return result;
    result->status = kmf_platform(result, operation, (const char *)location, length, start, duration);
    return result;
}

void kmf_free(void *value) {
    KmfResult *result = value;
    if (!result) return;
    for (int field = 0; field < KMF_FIELDS; ++field) free(result->bytes[field].data);
    free(result->samples);
    free(result);
}

int kmf_status(const void *value) {
    const KmfResult *result = value;
    return result ? result->status : KMF_LIMIT;
}

const unsigned char *kmf_bytes(const void *value, int field, int *length) {
    const KmfResult *result = value;
    *length = result->bytes[field].length;
    return result->bytes[field].data;
}

int64_t kmf_duration(const void *value) {
    return ((const KmfResult *)value)->duration;
}

int kmf_rate(const void *value) {
    return ((const KmfResult *)value)->rate;
}

const float *kmf_samples(const void *value, int *count) {
    const KmfResult *result = value;
    *count = result->count;
    return result->samples;
}

#if defined(__ANDROID__)
#include "android.inc"
#elif defined(__linux__)
#include "linux.inc"
#else
int kmf_platform(KmfResult *result, int operation, const char *location,
        int length, int64_t start, int64_t duration) {
    (void)result;
    (void)operation;
    (void)location;
    (void)length;
    (void)start;
    (void)duration;
    return KMF_UNAVAILABLE;
}
#endif
