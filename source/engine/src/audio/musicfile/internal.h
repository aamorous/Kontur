#ifndef KENGINE_MUSICFILE_INTERNAL_H
#define KENGINE_MUSICFILE_INTERNAL_H

#include "native.h"
#include <stddef.h>

enum {
    KMF_PICK, KMF_POLL, KMF_INFO, KMF_COVER, KMF_CLIP, KMF_RELEASE
};
enum {
    KMF_OK, KMF_PENDING, KMF_CANCELLED, KMF_BUSY, KMF_UNAVAILABLE, KMF_INVALID,
    KMF_ACCESS, KMF_NO_AUDIO, KMF_PROTECTED, KMF_OUTSIDE, KMF_DECODE, KMF_LIMIT
};
enum {
    KMF_TITLE, KMF_LOCATION, KMF_ART, KMF_FIELDS
};
enum {
    KMF_MAX_TEXT = 16384, KMF_MAX_ART = 2 * 1024 * 1024,
    KMF_MAX_RATE = 192000, KMF_MAX_SAMPLES = 30 * KMF_MAX_RATE
};

typedef struct {
    unsigned char *data;
    int length;
} KmfBytes;
typedef struct {
    int status, rate, count;
    int64_t duration;
    KmfBytes bytes[KMF_FIELDS];
    float *samples;
} KmfResult;

int kmf_set_bytes(KmfResult *result, int field, const unsigned char *bytes, int length);
int kmf_platform(KmfResult *result, int operation, const char *location,
    int length, int64_t start, int64_t duration);

#endif
