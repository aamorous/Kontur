#ifndef KENGINE_MICROPHONE_H
#define KENGINE_MICROPHONE_H
#include <stdint.h>
void *kmic_open(int *rate, int communication);
int kmic_read(void *input, int16_t *samples, int capacity);
void kmic_close(void *input);
#endif
