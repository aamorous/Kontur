/* Vorbis is the codec only. Its complete working storage is bounded at open;
 * get_samples/seek never request heap memory in the real-time callback. */
#include "decode.h"
#include <stdlib.h>
#include <string.h>
#define STB_VORBIS_NO_STDIO
#define STB_VORBIS_NO_PUSHDATA_API
#define STB_VORBIS_NO_INTEGER_CONVERSION
#define STB_VORBIS_MAX_CHANNELS 8
#include "../../../vendor/stb/src/stb_vorbis.c"

typedef struct {
    void *work;
    stb_vorbis *vorbis;
    int channels, rate;
} ka_decoder;

void ka_ogg_close(void *pointer) {
    ka_decoder *d = pointer;
    if (!d)
        return;
    if (d->vorbis)
        stb_vorbis_close(d->vorbis);
    free(d->work);
    free(d);
}

void *ka_ogg_open(const void *data, int bytes, int work_bytes, int *error) {
    if (error)
        *error = VORBIS_invalid_api_mixing;
    if (!data || bytes < 4 || work_bytes < 65536 || work_bytes > 16 * 1024 * 1024)
        return NULL;
    ka_decoder *d = calloc(1, sizeof *d);
    if (!d) {
        if (error)
            *error = VORBIS_outofmem;
        return NULL;
    }
    d->work = malloc((size_t)work_bytes);
    if (!d->work) {
        if (error)
            *error = VORBIS_outofmem;
        ka_ogg_close(d);
        return NULL;
    }
    stb_vorbis_alloc arena = {(char *)d->work, work_bytes};
    int code = 0;
    d->vorbis = stb_vorbis_open_memory(data, bytes, &code, &arena);
    if (!d->vorbis) {
        if (error)
            *error = code;
        ka_ogg_close(d);
        return NULL;
    }
    stb_vorbis_info info = stb_vorbis_get_info(d->vorbis);
    d->channels = info.channels;
    d->rate = (int)info.sample_rate;
    if (d->channels < 1 || d->channels > 8 || d->rate < 1000 || d->rate > 384000) {
        if (error)
            *error = VORBIS_feature_not_supported;
        ka_ogg_close(d);
        return NULL;
    }
    if (error)
        *error = 0;
    return d;
}

int ka_ogg_channels(void *p) {
    return p ? ((ka_decoder *)p)->channels : 0;
}

int ka_ogg_rate(void *p) {
    return p ? ((ka_decoder *)p)->rate : 0;
}

uint32_t ka_ogg_frames(void *p) {
    return p ? stb_vorbis_stream_length_in_samples(((ka_decoder *)p)->vorbis) : 0;
}

int ka_ogg_read(void *p, float *output, int frames) {
    ka_decoder *d = p;
    if (!d || !output || frames < 1 || frames > 4096)
        return 0;
    return stb_vorbis_get_samples_float_interleaved(d->vorbis, d->channels, output, frames * d->channels);
}

int ka_ogg_rewind(void *p) {
    return p ? stb_vorbis_seek_start(((ka_decoder *)p)->vorbis) : 0;
}

int ka_ogg_error(void *p) {
    return p ? stb_vorbis_get_error(((ka_decoder *)p)->vorbis) : VORBIS_invalid_api_mixing;
}

float ka_f32_bits(uint32_t bits) {
    float value;
    memcpy(&value, &bits, sizeof value);
    return value;
}
