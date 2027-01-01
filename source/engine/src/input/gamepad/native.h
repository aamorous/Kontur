#ifndef KG_PAD_NATIVE_H
#define KG_PAD_NATIVE_H
#include <stdint.h>

typedef struct kg_pad {
    int connected, raw;
    uint32_t generation;
    unsigned char name[128], guid[33];
    float state[21];
    unsigned char buttons[64], hats[4];
    float axes[16];
} kg_pad;

void kg_pad_poll(void);
void kg_pad_read(int slot, kg_pad *out);
void kg_pad_close(void);
#endif
