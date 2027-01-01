#ifndef KENGINE_AUDIO_DECODE_H
#define KENGINE_AUDIO_DECODE_H
#include <stdint.h>
void *ka_ogg_open(const void *data, int bytes, int work_bytes, int *error);
int ka_ogg_channels(void *decoder);
int ka_ogg_rate(void *decoder);
uint32_t ka_ogg_frames(void *decoder);
int ka_ogg_read(void *decoder, float *output, int frames);
int ka_ogg_rewind(void *decoder);
int ka_ogg_error(void *decoder);
void ka_ogg_close(void *decoder);
float ka_f32_bits(uint32_t bits);
#endif
