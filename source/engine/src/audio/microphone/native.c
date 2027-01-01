/* Only the platform capture API lives here. Samples are consumed synchronously
 * on the application thread. No callback can outlive the calling application. */
#include "native.h"
#if defined(__ANDROID__)
#include <aaudio/AAudio.h>

void *kmic_open(int *rate, int communication) {
    AAudioStreamBuilder *builder = 0;
    AAudioStream *input = 0;
    if (AAudio_createStreamBuilder(&builder) != AAUDIO_OK) return 0;
    AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_INPUT);
    AAudioStreamBuilder_setSharingMode(builder, AAUDIO_SHARING_MODE_SHARED);
    AAudioStreamBuilder_setChannelCount(builder, 1);
    AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_I16);
    if (communication) {
        AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY);
        AAudioStreamBuilder_setInputPreset(builder, AAUDIO_INPUT_PRESET_VOICE_COMMUNICATION);
    } else {
        AAudioStreamBuilder_setInputPreset(builder, AAUDIO_INPUT_PRESET_UNPROCESSED);
    }
    AAudioStreamBuilder_setBufferCapacityInFrames(builder, 16384);
    aaudio_result_t result = AAudioStreamBuilder_openStream(builder, &input);
    if (result != AAUDIO_OK) {
        if (communication)
            AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_NONE);
        AAudioStreamBuilder_setInputPreset(builder, AAUDIO_INPUT_PRESET_VOICE_RECOGNITION);
        result = AAudioStreamBuilder_openStream(builder, &input);
    }
    AAudioStreamBuilder_delete(builder);
    if (result != AAUDIO_OK || !input) return 0;
    *rate = AAudioStream_getSampleRate(input);
    if (*rate < 8000 || *rate > 192000 || AAudioStream_getChannelCount(input) != 1 ||
        AAudioStream_getFormat(input) != AAUDIO_FORMAT_PCM_I16 ||
        AAudioStream_requestStart(input) != AAUDIO_OK) {
        AAudioStream_close(input);
        return 0;
    }
    return input;
}

int kmic_read(void *input, int16_t *samples, int capacity) {
    return AAudioStream_read(input, samples, capacity, 0);
}

void kmic_close(void *input) {
    AAudioStream_requestStop(input);
    AAudioStream_close(input);
}
#elif defined(__linux__) && !defined(__EMSCRIPTEN__)
#include <alsa/asoundlib.h>
#include <errno.h>

void *kmic_open(int *rate, int communication) {
    snd_pcm_t *input = 0;
    if (snd_pcm_open(&input, "default", SND_PCM_STREAM_CAPTURE, SND_PCM_NONBLOCK) < 0) return 0;
    *rate = 48000;
    if (snd_pcm_set_params(input, SND_PCM_FORMAT_S16_LE, SND_PCM_ACCESS_RW_INTERLEAVED,
                           1, *rate, 1, communication ? 60000 : 200000) < 0 || snd_pcm_start(input) < 0) {
        snd_pcm_close(input);
        return 0;
    }
    return input;
}

int kmic_read(void *input, int16_t *samples, int capacity) {
    snd_pcm_sframes_t n = snd_pcm_readi(input, samples, (snd_pcm_uframes_t)capacity);
    if (n == -EAGAIN) return 0;
    if (n == -EPIPE && snd_pcm_prepare(input) >= 0 && snd_pcm_start(input) >= 0) return 0;
    return (int)n;
}

void kmic_close(void *input) {
    snd_pcm_drop(input);
    snd_pcm_close(input);
}
#else
void *kmic_open(int *rate, int communication) { (void)rate; (void)communication; return 0; }
int kmic_read(void *input, int16_t *samples, int capacity) {
    (void)input; (void)samples; (void)capacity; return -1;
}
void kmic_close(void *input) { (void)input; }
#endif
