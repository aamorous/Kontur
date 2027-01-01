/* Android output only: dynamic AAudio (26+) with OpenSL ES fallback (24+).
 * DSP stays in Kontur. All storage is prepared before starting callbacks. */
#ifndef KENGINE_ANDROID_AUDIO_H
#define KENGINE_ANDROID_AUDIO_H
#include <aaudio/AAudio.h>
#include <SLES/OpenSLES.h>
#include <SLES/OpenSLES_Android.h>
#include <pthread.h>
#include <semaphore.h>
#include <dlfcn.h>
#include <errno.h>
#include <time.h>

typedef struct {
    aaudio_result_t (*create)(AAudioStreamBuilder **);
    aaudio_result_t (*delete_builder)(AAudioStreamBuilder *);
    void (*format)(AAudioStreamBuilder *, aaudio_format_t);
    void (*rate)(AAudioStreamBuilder *, int32_t);
    void (*channels)(AAudioStreamBuilder *, int32_t);
    void (*capacity)(AAudioStreamBuilder *, int32_t);
    void (*callback_frames)(AAudioStreamBuilder *, int32_t);
    void (*performance)(AAudioStreamBuilder *, aaudio_performance_mode_t);
    void (*sharing)(AAudioStreamBuilder *, aaudio_sharing_mode_t);
    void (*data_callback)(AAudioStreamBuilder *, AAudioStream_dataCallback, void *);
    void (*error_callback)(AAudioStreamBuilder *, AAudioStream_errorCallback, void *);
    aaudio_result_t (*open)(AAudioStreamBuilder *, AAudioStream **);
    aaudio_result_t (*start)(AAudioStream *);
    aaudio_result_t (*stop)(AAudioStream *);
    aaudio_result_t (*close)(AAudioStream *);
    int32_t (*get_rate)(AAudioStream *);
    int32_t (*get_channels)(AAudioStream *);
    aaudio_performance_mode_t (*get_performance)(AAudioStream *);
    int32_t (*burst)(AAudioStream *);
    aaudio_result_t (*buffer_size)(AAudioStream *, int32_t);
} ka_aaudio_api;

typedef struct {
    void *aa_library, *sl_library;
    ka_aaudio_api aa;
    AAudioStreamBuilder *builder;
    AAudioStream *stream, *published_stream;
    pthread_t worker;
    sem_t wake;
    int stopping, error_pending, settle_ms;
    bool worker_started, wake_ready;
    SLObjectItf sl_engine, sl_mix, sl_player;
    SLEngineItf sl_interface;
    SLPlayItf sl_play;
    SLAndroidSimpleBufferQueueItf sl_queue;
    float *float_buffer;
    int16_t *sl_buffers[2];
    int sl_next;
    int rate, channels, frames, mode;
    void (*fill)(float *, int, int, void *);
    void *user;
} ka_android_output;

// aout owns one output. Legacy AudioTrack can call back even after close,
// possibly with a recycled stream address. Give each open an opaque ticket,
// never a pointer into the mixer. Only the owner thread changes the binding.
static struct {
    uintptr_t next, active;
    unsigned readers;
    ka_android_output *owner;
} ka_aaudio_binding;

static void ka_aaudio_leave(void) {
    __atomic_sub_fetch(&ka_aaudio_binding.readers, 1, __ATOMIC_SEQ_CST);
}

static ka_android_output *ka_aaudio_enter(AAudioStream *stream, void *ticket) {
    // Pair increment-before-check with revoke-before-drain in stop.
    __atomic_add_fetch(&ka_aaudio_binding.readers, 1, __ATOMIC_SEQ_CST);
    if (ticket && (uintptr_t)ticket == __atomic_load_n(&ka_aaudio_binding.active, __ATOMIC_SEQ_CST)) {
        ka_android_output *b = ka_aaudio_binding.owner;
        if (b->stream == stream && !__atomic_load_n(&b->stopping, __ATOMIC_ACQUIRE))
            return b;
    }
    ka_aaudio_leave();
    return NULL;
}

#define KA_AUDIO_SYMBOL(target, library, name)      \
    do {                                            \
        void *symbol = dlsym((library), (name));    \
        if (!symbol)                                \
            return false;                           \
        memcpy(&(target), &symbol, sizeof(target)); \
    } while (0)

static bool ka_android_load_aaudio(ka_android_output *b) {
    b->aa_library = dlopen("libaaudio.so", RTLD_NOW | RTLD_LOCAL);
    if (!b->aa_library)
        return false;
#define KA_AA(field, name) KA_AUDIO_SYMBOL(b->aa.field, b->aa_library, "AAudio" name)
    KA_AA(create, "_createStreamBuilder");
    KA_AA(delete_builder, "StreamBuilder_delete");
    KA_AA(format, "StreamBuilder_setFormat");
    KA_AA(rate, "StreamBuilder_setSampleRate");
    KA_AA(channels, "StreamBuilder_setChannelCount");
    KA_AA(capacity, "StreamBuilder_setBufferCapacityInFrames");
    KA_AA(callback_frames, "StreamBuilder_setFramesPerDataCallback");
    KA_AA(performance, "StreamBuilder_setPerformanceMode");
    KA_AA(sharing, "StreamBuilder_setSharingMode");
    KA_AA(data_callback, "StreamBuilder_setDataCallback");
    KA_AA(error_callback, "StreamBuilder_setErrorCallback");
    KA_AA(open, "StreamBuilder_openStream");
    KA_AA(start, "Stream_requestStart");
    KA_AA(stop, "Stream_requestStop");
    KA_AA(close, "Stream_close");
    KA_AA(get_rate, "Stream_getSampleRate");
    KA_AA(get_channels, "Stream_getChannelCount");
    KA_AA(get_performance, "Stream_getPerformanceMode");
    KA_AA(burst, "Stream_getFramesPerBurst");
    KA_AA(buffer_size, "Stream_setBufferSizeInFrames");
#undef KA_AA
    return true;
}

static aaudio_data_callback_result_t ka_android_aaudio_data(AAudioStream *stream, void *user, void *output, int32_t frames) {
    ka_android_output *b = ka_aaudio_enter(stream, user);
    if (!b)
        return AAUDIO_CALLBACK_RESULT_STOP;
    b->fill(output, frames, b->channels, b->user);
    ka_aaudio_leave();
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

static bool ka_aaudio_transient(aaudio_result_t error) {
    return error == AAUDIO_ERROR_DISCONNECTED || error == AAUDIO_ERROR_TIMEOUT ||
           error == AAUDIO_ERROR_NO_SERVICE || error == AAUDIO_ERROR_UNAVAILABLE;
}

static void ka_android_aaudio_error(AAudioStream *stream, void *user, aaudio_result_t error) {
    if (!stream || !ka_aaudio_transient(error))
        return;
    ka_android_output *b = ka_aaudio_enter(stream, user);
    if (!b)
        return;
    if (!__atomic_exchange_n(&b->error_pending, 1, __ATOMIC_ACQ_REL))
        sem_post(&b->wake);
    ka_aaudio_leave();
}

static void ka_aaudio_settle(int ms) {
    struct timespec delay = {0, ms * 1000000L};
    while (nanosleep(&delay, &delay) != 0 && errno == EINTR) {
    }
}

static void ka_android_stop_aaudio(ka_android_output *b) {
    if (!b->stream)
        return;
    if (__atomic_exchange_n(&b->published_stream, NULL, __ATOMIC_ACQ_REL)) {
        __atomic_store_n(&ka_aaudio_binding.active, 0, __ATOMIC_SEQ_CST);
        while (__atomic_load_n(&ka_aaudio_binding.readers, __ATOMIC_SEQ_CST))
            ka_aaudio_settle(1);
        ka_aaudio_binding.owner = NULL;
        b->aa.stop(b->stream);
        // requestStop is asynchronous. Even after our callback returns,
        // Android 10 can still be in AudioTrack::processAudioBuffer. Give
        // the platform its own burst to unwind, longer on service loss.
        ka_aaudio_settle(__atomic_load_n(&b->error_pending, __ATOMIC_ACQUIRE) ? 100 : b->settle_ms);
    }
    b->aa.close(b->stream);
    b->stream = NULL;
    __atomic_store_n(&b->error_pending, 0, __ATOMIC_RELEASE);
}

static aaudio_result_t ka_android_start_aaudio(ka_android_output *b) {
    uintptr_t ticket = ++ka_aaudio_binding.next;
    if (!ticket)
        ticket = ++ka_aaudio_binding.next;
    b->aa.data_callback(b->builder, ka_android_aaudio_data, (void *)ticket);
    b->aa.error_callback(b->builder, ka_android_aaudio_error, (void *)ticket);
    aaudio_result_t result = b->aa.open(b->builder, &b->stream);
    if (result != AAUDIO_OK)
        return result;
    if (b->aa.get_rate(b->stream) != b->rate || b->aa.get_channels(b->stream) != b->channels) {
        ka_android_stop_aaudio(b);
        return AAUDIO_ERROR_INVALID_FORMAT;
    }
    int burst = b->aa.burst(b->stream);
    b->settle_ms = 10;
    if (burst > 0 && burst <= 8192) {
        int ms = 1 + burst * 1000 / b->rate;
        if (ms > 10)
            b->settle_ms = ms > 100 ? 100 : ms;
        // AudioTrack can deny FAST and enlarge the buffer to match the
        // normal mixer. Its reported burst can still be the callback size,
        // so two bursts may hold less than a single mixer period. Keep the
        // platform's buffer in that case, including after route changes.
        if (b->aa.get_performance(b->stream) == AAUDIO_PERFORMANCE_MODE_LOW_LATENCY) {
            int size = burst * 2;
            if (size < b->frames)
                size = b->frames;
            b->aa.buffer_size(b->stream, size);
        }
    }
    ka_aaudio_binding.owner = b;
    __atomic_store_n(&ka_aaudio_binding.active, ticket, __ATOMIC_SEQ_CST);
    __atomic_store_n(&b->published_stream, b->stream, __ATOMIC_RELEASE);
    result = b->aa.start(b->stream);
    if (result != AAUDIO_OK) {
        ka_android_stop_aaudio(b);
        return result;
    }
    return AAUDIO_OK;
}

// AudioFlinger can be temporarily absent after a route or service change.
// Reuse the worker semaphore so shutdown wakes it even during a long retry.
static bool ka_aaudio_retry(ka_android_output *b, int ms) {
    struct timespec until;
    if (clock_gettime(CLOCK_REALTIME, &until) != 0)
        return false;
    until.tv_sec += ms / 1000;
    until.tv_nsec += (ms % 1000) * 1000000L;
    if (until.tv_nsec >= 1000000000L) {
        until.tv_sec++;
        until.tv_nsec -= 1000000000L;
    }
    while (!__atomic_load_n(&b->stopping, __ATOMIC_ACQUIRE)) {
        if (sem_timedwait(&b->wake, &until) != 0 && errno != EINTR)
            return errno == ETIMEDOUT;
    }
    return false;
}

static void *ka_android_restart(void *user) {
    ka_android_output *b = user;
    for (;;) {
        int result;
        do {
            result = sem_wait(&b->wake);
        } while (result < 0 && errno == EINTR);
        if (__atomic_load_n(&b->stopping, __ATOMIC_ACQUIRE) || result < 0)
            break;
        if (!__atomic_load_n(&b->error_pending, __ATOMIC_ACQUIRE))
            continue;
        ka_android_stop_aaudio(b);
        int ms = 50;
        while (!__atomic_load_n(&b->stopping, __ATOMIC_ACQUIRE)) {
            aaudio_result_t status = ka_android_start_aaudio(b);
            if (!ka_aaudio_transient(status))
                break;
            if (!ka_aaudio_retry(b, ms))
                return NULL;
            if (ms < 1600)
                ms *= 2;
        }
    }
    return NULL;
}

static aaudio_result_t ka_android_try_aaudio(ka_android_output *b) {
    if (!ka_android_load_aaudio(b))
        return AAUDIO_ERROR_UNAVAILABLE;
    if (sem_init(&b->wake, 0, 0) != 0)
        return AAUDIO_ERROR_INTERNAL;
    b->wake_ready = true;
    aaudio_result_t result = b->aa.create(&b->builder);
    if (result != AAUDIO_OK)
        return result;
    b->aa.format(b->builder, AAUDIO_FORMAT_PCM_FLOAT);
    b->aa.rate(b->builder, b->rate);
    b->aa.channels(b->builder, b->channels);
    b->aa.capacity(b->builder, b->frames * 2);
    b->aa.callback_frames(b->builder, b->frames);
    b->aa.performance(b->builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY);
    b->aa.sharing(b->builder, AAUDIO_SHARING_MODE_SHARED);
    result = ka_android_start_aaudio(b);
    if (result != AAUDIO_OK)
        return result;
    if (pthread_create(&b->worker, NULL, ka_android_restart, b) != 0)
        return AAUDIO_ERROR_INTERNAL;
    b->worker_started = true;
    b->mode = 1;
    return AAUDIO_OK;
}

static void ka_android_sl_fill(ka_android_output *b, int index) {
    b->fill(b->float_buffer, b->frames, b->channels, b->user);
    int samples = b->frames * b->channels;
    for (int i = 0; i < samples; i++) {
        float value = b->float_buffer[i];
        b->sl_buffers[index][i] = value >= 1 ? INT16_MAX : value <= -1 ? INT16_MIN
                                                                       : (value == value ? (int16_t)(value * 32767) : 0);
    }
}

static void ka_android_sl_callback(SLAndroidSimpleBufferQueueItf queue, void *user) {
    ka_android_output *b = user;
    if (__atomic_load_n(&b->stopping, __ATOMIC_ACQUIRE))
        return;
    int index = b->sl_next;
    b->sl_next = (index + 1) % 2;
    ka_android_sl_fill(b, index);
    (*queue)->Enqueue(queue, b->sl_buffers[index], (SLuint32)(b->frames * b->channels * (int)sizeof(int16_t)));
}

static bool ka_android_try_sl(ka_android_output *b) {
    b->sl_library = dlopen("libOpenSLES.so", RTLD_NOW | RTLD_LOCAL);
    if (!b->sl_library)
        return false;
    SLresult (*create)(SLObjectItf *, SLuint32, const SLEngineOption *, SLuint32, const SLInterfaceID *, const SLboolean *);
    KA_AUDIO_SYMBOL(create, b->sl_library, "slCreateEngine");
    SLInterfaceID engine_id, play_id, queue_id;
#define KA_SL_ID(target, name)                                \
    do {                                                      \
        const SLInterfaceID *id = dlsym(b->sl_library, name); \
        if (!id)                                              \
            return false;                                     \
        target = *id;                                         \
    } while (0)
    KA_SL_ID(engine_id, "SL_IID_ENGINE");
    KA_SL_ID(play_id, "SL_IID_PLAY");
    KA_SL_ID(queue_id, "SL_IID_ANDROIDSIMPLEBUFFERQUEUE");
#undef KA_SL_ID
#define KA_SL(call)                      \
    do {                                 \
        if ((call) != SL_RESULT_SUCCESS) \
            return false;                \
    } while (0)
    KA_SL(create(&b->sl_engine, 0, NULL, 0, NULL, NULL));
    KA_SL((*b->sl_engine)->Realize(b->sl_engine, SL_BOOLEAN_FALSE));
    KA_SL((*b->sl_engine)->GetInterface(b->sl_engine, engine_id, &b->sl_interface));
    KA_SL((*b->sl_interface)->CreateOutputMix(b->sl_interface, &b->sl_mix, 0, NULL, NULL));
    KA_SL((*b->sl_mix)->Realize(b->sl_mix, SL_BOOLEAN_FALSE));
    SLDataLocator_AndroidSimpleBufferQueue queue = {SL_DATALOCATOR_ANDROIDSIMPLEBUFFERQUEUE, 2};
    SLDataFormat_PCM format = {SL_DATAFORMAT_PCM, (SLuint32)b->channels, (SLuint32)b->rate * 1000, SL_PCMSAMPLEFORMAT_FIXED_16, SL_PCMSAMPLEFORMAT_FIXED_16,
                               b->channels == 1 ? SL_SPEAKER_FRONT_CENTER : SL_SPEAKER_FRONT_LEFT | SL_SPEAKER_FRONT_RIGHT, SL_BYTEORDER_LITTLEENDIAN};
    SLDataSource source = {&queue, &format};
    SLDataLocator_OutputMix location = {SL_DATALOCATOR_OUTPUTMIX, b->sl_mix};
    SLDataSink sink = {&location, NULL};
    const SLInterfaceID ids[] = {queue_id};
    const SLboolean required[] = {SL_BOOLEAN_TRUE};
    KA_SL((*b->sl_interface)->CreateAudioPlayer(b->sl_interface, &b->sl_player, &source, &sink, 1, ids, required));
    KA_SL((*b->sl_player)->Realize(b->sl_player, SL_BOOLEAN_FALSE));
    KA_SL((*b->sl_player)->GetInterface(b->sl_player, play_id, &b->sl_play));
    KA_SL((*b->sl_player)->GetInterface(b->sl_player, queue_id, &b->sl_queue));
    b->float_buffer = malloc((size_t)b->frames * (size_t)b->channels * sizeof(float));
    if (!b->float_buffer)
        return false;
    KA_SL((*b->sl_queue)->RegisterCallback(b->sl_queue, ka_android_sl_callback, b));
    for (int i = 0; i < 2; i++) {
        size_t bytes = (size_t)b->frames * (size_t)b->channels * sizeof(int16_t);
        b->sl_buffers[i] = calloc(1, bytes);
        if (!b->sl_buffers[i])
            return false;
        // Start with silence. Kontur publishes PCM only after open returns.
        KA_SL((*b->sl_queue)->Enqueue(b->sl_queue, b->sl_buffers[i], (SLuint32)bytes));
    }
    KA_SL((*b->sl_play)->SetPlayState(b->sl_play, SL_PLAYSTATE_PLAYING));
#undef KA_SL
    b->mode = 2;
    return true;
}

static void ka_android_close(ka_android_output *b) {
    __atomic_store_n(&b->stopping, 1, __ATOMIC_RELEASE);
    if (b->worker_started) {
        sem_post(&b->wake);
        pthread_join(b->worker, NULL);
        b->worker_started = false;
    }
    ka_android_stop_aaudio(b);
    if (b->builder) {
        b->aa.delete_builder(b->builder);
        b->builder = NULL;
    }
    if (b->sl_play)
        (*b->sl_play)->SetPlayState(b->sl_play, SL_PLAYSTATE_STOPPED);
    if (b->sl_player) {
        (*b->sl_player)->Destroy(b->sl_player);
        b->sl_player = NULL;
    }
    b->sl_play = NULL;
    b->sl_queue = NULL;
    if (b->sl_mix) {
        (*b->sl_mix)->Destroy(b->sl_mix);
        b->sl_mix = NULL;
    }
    if (b->sl_engine) {
        (*b->sl_engine)->Destroy(b->sl_engine);
        b->sl_engine = NULL;
    }
    for (int i = 0; i < 2; i++) {
        free(b->sl_buffers[i]);
        b->sl_buffers[i] = NULL;
    }
    free(b->float_buffer);
    b->float_buffer = NULL;
    if (b->wake_ready) {
        sem_destroy(&b->wake);
        b->wake_ready = false;
    }
    if (b->aa_library) {
        dlclose(b->aa_library);
        b->aa_library = NULL;
    }
    if (b->sl_library) {
        dlclose(b->sl_library);
        b->sl_library = NULL;
    }
    b->mode = 0;
}

static bool ka_android_init(ka_android_output *b, int rate, int channels, int frames, void (*fill)(float *, int, int, void *), void *user) {
    memset(b, 0, sizeof *b);
    b->rate = rate;
    b->channels = channels;
    b->frames = frames;
    b->fill = fill;
    b->user = user;
    const aaudio_result_t result = ka_android_try_aaudio(b);
    if (result == AAUDIO_OK)
        return true;
    ka_android_close(b);
    // Both transports use AudioFlinger. Reopening through OpenSL ES during a
    // service restart can block the application thread instead of failing.
    if (result == AAUDIO_ERROR_NO_SERVICE || result == AAUDIO_ERROR_DISCONNECTED)
        return false;
    memset(b, 0, sizeof *b);
    b->rate = rate;
    b->channels = channels;
    b->frames = frames;
    b->fill = fill;
    b->user = user;
    if (ka_android_try_sl(b))
        return true;
    ka_android_close(b);
    return false;
}

#undef KA_AUDIO_SYMBOL
#endif
