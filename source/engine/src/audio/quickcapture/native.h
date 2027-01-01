#ifndef KENGINE_QUICKCAPTURE_H
#define KENGINE_QUICKCAPTURE_H

#include <stdint.h>

typedef struct {
    int code, state, rate, count, error, tile, pinned, elapsed;
    int16_t *samples;
} KQuickReply;

void kquick_request(int operation, KQuickReply *result);
void kquick_release(KQuickReply *result);

#endif
