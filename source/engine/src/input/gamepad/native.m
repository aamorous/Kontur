#ifndef _DARWIN_C_SOURCE
#define _DARWIN_C_SOURCE 1 /* GameController imports BSD types after native.c's POSIX headers. */
#endif
#include "native.c"
#include "../../../platform/apple/gamepad_apple.m"
static uintptr_t kg_apple_ids[4];

void kg_apple_close(void) {
    memset(kg_apple_ids, 0, sizeof(kg_apple_ids));
}

void kg_apple_poll(kg_pad pads[4]) {
    uintptr_t ids[4];
    float state[4 * 22];
    char names[4 * 128];
    gamepad_apple_poll(ids, state, names, 4, 128);
    for (int i = 0; i < 4; i++)
        if (kg_apple_ids[i]) {
            int present = 0;
            for (int j = 0; j < 4; j++)
                present |= ids[j] == kg_apple_ids[i];
            if (!present) {
                kg_apple_ids[i] = 0;
                memset(&pads[i], 0, sizeof(pads[i]));
            }
        }
    for (int j = 0; j < 4; j++)
        if (ids[j]) {
            int slot = -1;
            for (int i = 0; i < 4; i++)
                if (kg_apple_ids[i] == ids[j])
                    slot = i;
            if (slot < 0)
                for (int i = 0; i < 4; i++)
                    if (!kg_apple_ids[i]) {
                        slot = i;
                        break;
                    }
            if (slot < 0)
                continue;
            kg_apple_ids[slot] = ids[j];
            pads[slot].connected = 1;
            memcpy(pads[slot].state, state + j * 22, 21 * sizeof(float));
            memcpy(pads[slot].name, names + j * 128, 128);
        }
}
