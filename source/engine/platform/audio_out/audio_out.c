// audio_out.c — the sound device (audio_out.h): one float stream the engine
// mixes into (engine:audio), from the device's own thread: ALSA (Linux),
// WASAPI (Windows), CoreAudio (macOS, iOS), AAudio (Android), Web Audio (a
// browser using the compiled Kontur mixer). Android also has OpenSL ES fallback.
//
// Began as sokol_audio's (floooh/sokol, zlib licence: LICENSE beside this
// file), cut down to the stream callback.
#include "audio_out.h"

#include <stdlib.h> // alloc, free
#include <string.h> // memset, memcpy
#include <stddef.h> // size_t

#ifndef AOUT_API_IMPL
#define AOUT_API_IMPL
#endif
#ifndef AOUT_ASSERT
#include <assert.h>
#define AOUT_ASSERT(c) assert(c)
#endif

#ifndef _AOUT_PRIVATE
#if defined(__GNUC__) || defined(__clang__)
#define _AOUT_PRIVATE __attribute__((unused)) static
#else
#define _AOUT_PRIVATE static
#endif
#endif

#ifndef _AOUT_UNUSED
#define _AOUT_UNUSED(x) (void)(x)
#endif

// platform detection defines
#if defined(__APPLE__)
#define _AOUT_APPLE (1)
#include <TargetConditionals.h>
#if defined(TARGET_OS_IPHONE) && TARGET_OS_IPHONE
#define _AOUT_IOS (1)
#else
#define _AOUT_MACOS (1)
#endif
#elif defined(__EMSCRIPTEN__)
#define _AOUT_EMSCRIPTEN (1)
#elif defined(_WIN32)
#define _AOUT_WINDOWS (1)
#include <winapifamily.h>
#if (defined(WINAPI_FAMILY_PARTITION) && !WINAPI_FAMILY_PARTITION(WINAPI_PARTITION_DESKTOP))
#error "audio_out.c: no UWP"
#endif
#elif defined(__ANDROID__)
#define _AOUT_ANDROID (1)
#elif defined(__linux__) || defined(__unix__)
#define _AOUT_LINUX (1)
#else
#error "audio_out.c: unknown platform"
#endif

// platform-specific headers and definitions
#if defined(_AOUT_WINDOWS)
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunknown-pragmas"
#endif
#define _AOUT_WINTHREADS (1)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <synchapi.h>
#pragma comment(lib, "kernel32")
#pragma comment(lib, "ole32")
#ifndef CINTERFACE
#define CINTERFACE
#endif
#ifndef COBJMACROS
#define COBJMACROS
#endif
#ifndef CONST_VTABLE
#define CONST_VTABLE
#endif
#include <mmdeviceapi.h>
#include <audioclient.h>
static const IID _aout_IID_IAudioClient = {0x1cb9ad4c, 0xdbfa, 0x4c32, {0xb1, 0x78, 0xc2, 0xf5, 0x68, 0xa7, 0x03, 0xb2}};
static const IID _aout_IID_IMMDeviceEnumerator = {0xa95664d2, 0x9614, 0x4f35, {0xa7, 0x46, 0xde, 0x8d, 0xb6, 0x36, 0x17, 0xe6}};
static const CLSID _aout_CLSID_IMMDeviceEnumerator = {0xbcde0395, 0xe52f, 0x467c, {0x8e, 0x3d, 0xc4, 0x57, 0x92, 0x91, 0x69, 0x2e}};
static const IID _aout_IID_IAudioRenderClient = {0xf294acfc, 0x3146, 0x4483, {0xa7, 0xbf, 0xad, 0xdc, 0xa7, 0xc2, 0x60, 0xe2}};
static const IID _aout_IID_Devinterface_Audio_Render = {0xe6327cad, 0xdcec, 0x4949, {0xae, 0x8a, 0x99, 0x1e, 0x97, 0x6a, 0x79, 0xd2}};
static const IID _aout_IID_IActivateAudioInterface_Completion_Handler = {0x94ea2b94, 0xe9cc, 0x49e0, {0xc0, 0xff, 0xee, 0x64, 0xca, 0x8f, 0x5b, 0x90}};
static const GUID _aout_KSDATAFORMAT_SUBTYPE_IEEE_FLOAT = {0x00000003, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}};
#if defined(__cplusplus)
#define _AOUT_WIN32COM_ID(x) (x)
#else
#define _AOUT_WIN32COM_ID(x) (&x)
#endif
/* fix for Visual Studio 2015 SDKs */
#ifndef AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM
#define AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM 0x80000000
#endif
#ifndef AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY
#define AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY 0x08000000
#endif
#ifdef _MSC_VER
#pragma warning(push)
#pragma warning(disable : 4505) /* unreferenced local function has been removed */
#endif
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#elif defined(_AOUT_APPLE)
#define _AOUT_PTHREADS (1)
#include <pthread.h>
#if defined(_AOUT_IOS)
#if !defined(__cplusplus)
#if __has_feature(objc_arc) && !__has_feature(objc_arc_fields)
#error "audio_out.c on iOS needs __has_feature(objc_arc_fields) with ARC"
#endif
#endif
#include <AudioToolbox/AudioToolbox.h>
#include <AVFoundation/AVFoundation.h>
#else
#include <AudioToolbox/AudioToolbox.h>
#endif
#elif defined(_AOUT_ANDROID)
#define _AOUT_PTHREADS (1)
#include <pthread.h>
#include "android.h"
#elif defined(_AOUT_LINUX)
#if !defined(__FreeBSD__)
#include <alloca.h>
#endif
#define _AOUT_PTHREADS (1)
#include <pthread.h>
#define ALSA_PCM_NEW_HW_PARAMS_API
#include <alsa/asoundlib.h>
#elif defined(__EMSCRIPTEN__)
#define _AOUT_NOTHREADS (1)
#include <emscripten/emscripten.h>
#endif

#define _aout_def(val, def) (((val) == 0) ? (def) : (val))
#define _aout_def_flt(val, def) (((val) == 0.0f) ? (def) : (val))

#define _AOUT_DEFAULT_SAMPLE_RATE (44100)
#define _AOUT_DEFAULT_BUFFER_FRAMES (2048)
#define _AOUT_DEFAULT_PACKET_FRAMES (128)
#define _AOUT_DEFAULT_NUM_PACKETS ((_AOUT_DEFAULT_BUFFER_FRAMES / _AOUT_DEFAULT_PACKET_FRAMES) * 4)

#ifndef AOUT_RING_MAX_SLOTS
#define AOUT_RING_MAX_SLOTS (1024)
#endif

// ███████ ████████ ██████  ██    ██  ██████ ████████ ███████
// ██         ██    ██   ██ ██    ██ ██         ██    ██
// ███████    ██    ██████  ██    ██ ██         ██    ███████
//      ██    ██    ██   ██ ██    ██ ██         ██         ██
// ███████    ██    ██   ██  ██████   ██████    ██    ███████
//
// >>structs
#if defined(_AOUT_PTHREADS)

typedef struct {
    pthread_mutex_t mutex;
} _aout_mutex_t;

#elif defined(_AOUT_WINTHREADS)

typedef struct {
    CRITICAL_SECTION critsec;
} _aout_mutex_t;

#elif defined(_AOUT_NOTHREADS)

typedef struct {
    int dummy_mutex;
} _aout_mutex_t;

#endif

#if defined(_AOUT_APPLE)

typedef struct {
    AudioQueueRef ca_audio_queue;
#if defined(_AOUT_IOS)
    id ca_interruption_handler;
#endif
} _aout_apple_backend_t;

#elif defined(_AOUT_LINUX)

typedef struct {
    snd_pcm_t *device;
    float *buffer;
    int buffer_byte_size;
    int buffer_frames;
    pthread_t thread;
    bool thread_stop;
} _aout_alsa_backend_t;

#elif defined(_AOUT_ANDROID)

typedef ka_android_output _aout_android_backend_t;

#elif defined(_AOUT_WINDOWS)

typedef struct {
    HANDLE thread_handle;
    HANDLE buffer_end_event;
    LONG stop;
    UINT32 dst_buffer_frames;
    int src_buffer_frames;
    int src_buffer_byte_size;
    int src_buffer_pos;
    float *src_buffer;
} _aout_wasapi_thread_data_t;

typedef struct {
    IMMDeviceEnumerator *device_enumerator;
    IMMDevice *device;
    IAudioClient *audio_client;
    IAudioRenderClient *render_client;
    _aout_wasapi_thread_data_t thread;
    bool com_initialized;
} _aout_wasapi_backend_t;

#elif defined(_AOUT_EMSCRIPTEN)

typedef struct {
    uint8_t *buffer;
} _aout_web_backend_t;

#else
#error "unknown platform"
#endif

#if defined(_AOUT_APPLE)
typedef _aout_apple_backend_t _aout_backend_t;
#elif defined(_AOUT_EMSCRIPTEN)
typedef _aout_web_backend_t _aout_backend_t;
#elif defined(_AOUT_WINDOWS)
typedef _aout_wasapi_backend_t _aout_backend_t;
#elif defined(_AOUT_ANDROID)
typedef _aout_android_backend_t _aout_backend_t;
#elif defined(_AOUT_LINUX)
typedef _aout_alsa_backend_t _aout_backend_t;
#endif

/* a ringbuffer structure */
typedef struct {
    int head; // next slot to write to
    int tail; // next slot to read from
    int num; // number of slots in queue
    int queue[AOUT_RING_MAX_SLOTS];
} _aout_ring_t;

/* a packet FIFO structure */
typedef struct {
    bool valid;
    int packet_size; /* size of a single packets in bytes(!) */
    int num_packets; /* number of packet in fifo */
    uint8_t *base_ptr; /* packet memory chunk base pointer (dynamically allocated) */
    int cur_packet; /* current write-packet */
    int cur_offset; /* current byte-offset into current write packet */
    _aout_mutex_t mutex; /* mutex for thread-safe access */
    _aout_ring_t read_queue; /* buffers with data, ready to be streamed */
    _aout_ring_t write_queue; /* empty buffers, ready to be pushed to */
} _aout_fifo_t;

/* the device and its stream */
typedef struct {
    bool valid;
    bool setup_called;
    void (*stream_cb)(float *buffer, int num_frames, int num_channels);
    void (*stream_userdata_cb)(float *buffer, int num_frames, int num_channels, void *user_data);
    void *user_data;
    int sample_rate; /* sample rate */
    int buffer_frames; /* number of frames in streaming buffer */
    int bytes_per_frame; /* filled by backend */
    int packet_frames; /* number of frames in a packet */
    int num_packets; /* number of packets in packet queue */
    int num_channels; /* actual number of channels */
    aout_desc desc;
    _aout_fifo_t fifo;
    _aout_backend_t backend;
} _aout_state_t;

_AOUT_PRIVATE _aout_state_t _aout;

_AOUT_PRIVATE bool _aout_has_callback(void) {
    return (_aout.stream_cb || _aout.stream_userdata_cb);
}

_AOUT_PRIVATE void _aout_stream_callback(float *buffer, int num_frames, int num_channels) {
    if (_aout.stream_cb) {
        _aout.stream_cb(buffer, num_frames, num_channels);
    } else if (_aout.stream_userdata_cb) {
        _aout.stream_userdata_cb(buffer, num_frames, num_channels, _aout.user_data);
    }
}

// ██       ██████   ██████   ██████  ██ ███    ██  ██████
// ██      ██    ██ ██       ██       ██ ████   ██ ██
// ██      ██    ██ ██   ███ ██   ███ ██ ██ ██  ██ ██   ███
// ██      ██    ██ ██    ██ ██    ██ ██ ██  ██ ██ ██    ██
// ███████  ██████   ██████   ██████  ██ ██   ████  ██████
//
// >>logging

#define _AOUT_PANIC(code) _aout_log(0, #code, __LINE__)
#define _AOUT_ERROR(code) _aout_log(1, #code, __LINE__)
#define _AOUT_WARN(code) _aout_log(2, #code, __LINE__)
#define _AOUT_INFO(code) _aout_log(3, #code, __LINE__)

static void _aout_log(uint32_t log_level, const char *item, uint32_t line_nr) {
    if (_aout.desc.log_cb) {
        _aout.desc.log_cb(log_level, item, line_nr);
    }
    if (log_level == 0) {
        abort(); // a panic: going on would be undefined behaviour
    }
}

// ███    ███ ███████ ███    ███  ██████  ██████  ██    ██
// ████  ████ ██      ████  ████ ██    ██ ██   ██  ██  ██
// ██ ████ ██ █████   ██ ████ ██ ██    ██ ██████    ████
// ██  ██  ██ ██      ██  ██  ██ ██    ██ ██   ██    ██
// ██      ██ ███████ ██      ██  ██████  ██   ██    ██
//
// >>memory
_AOUT_PRIVATE void _aout_clear(void *ptr, size_t size) {
    AOUT_ASSERT(ptr && (size > 0));
    memset(ptr, 0, size);
}

_AOUT_PRIVATE void *_aout_malloc(size_t size) {
    AOUT_ASSERT(size > 0);
    void *ptr = malloc(size);
    if (0 == ptr) {
        _AOUT_PANIC(MALLOC_FAILED);
    }
    return ptr;
}

_AOUT_PRIVATE void *_aout_malloc_clear(size_t size) {
    void *ptr = _aout_malloc(size);
    _aout_clear(ptr, size);
    return ptr;
}

_AOUT_PRIVATE void _aout_free(void *ptr) {
    free(ptr);
}

// ███    ███ ██    ██ ████████ ███████ ██   ██
// ████  ████ ██    ██    ██    ██       ██ ██
// ██ ████ ██ ██    ██    ██    █████     ███
// ██  ██  ██ ██    ██    ██    ██       ██ ██
// ██      ██  ██████     ██    ███████ ██   ██
//
// >>mutex
#if defined(_AOUT_NOTHREADS)

_AOUT_PRIVATE void _aout_mutex_init(_aout_mutex_t *m) {
    (void)m;
}

_AOUT_PRIVATE void _aout_mutex_destroy(_aout_mutex_t *m) {
    (void)m;
}

_AOUT_PRIVATE void _aout_mutex_lock(_aout_mutex_t *m) {
    (void)m;
}

_AOUT_PRIVATE void _aout_mutex_unlock(_aout_mutex_t *m) {
    (void)m;
}

#elif defined(_AOUT_PTHREADS)

_AOUT_PRIVATE void _aout_mutex_init(_aout_mutex_t *m) {
    pthread_mutexattr_t attr;
    pthread_mutexattr_init(&attr);
    pthread_mutex_init(&m->mutex, &attr);
}

_AOUT_PRIVATE void _aout_mutex_destroy(_aout_mutex_t *m) {
    pthread_mutex_destroy(&m->mutex);
}

_AOUT_PRIVATE void _aout_mutex_lock(_aout_mutex_t *m) {
    pthread_mutex_lock(&m->mutex);
}

_AOUT_PRIVATE void _aout_mutex_unlock(_aout_mutex_t *m) {
    pthread_mutex_unlock(&m->mutex);
}

#elif defined(_AOUT_WINTHREADS)

_AOUT_PRIVATE void _aout_mutex_init(_aout_mutex_t *m) {
    InitializeCriticalSection(&m->critsec);
}

_AOUT_PRIVATE void _aout_mutex_destroy(_aout_mutex_t *m) {
    DeleteCriticalSection(&m->critsec);
}

_AOUT_PRIVATE void _aout_mutex_lock(_aout_mutex_t *m) {
    EnterCriticalSection(&m->critsec);
}

_AOUT_PRIVATE void _aout_mutex_unlock(_aout_mutex_t *m) {
    LeaveCriticalSection(&m->critsec);
}
#else
#error "audio_out.c: unknown platform"
#endif

// ██████  ██ ███    ██  ██████  ██████  ██    ██ ███████ ███████ ███████ ██████
// ██   ██ ██ ████   ██ ██       ██   ██ ██    ██ ██      ██      ██      ██   ██
// ██████  ██ ██ ██  ██ ██   ███ ██████  ██    ██ █████   █████   █████   ██████
// ██   ██ ██ ██  ██ ██ ██    ██ ██   ██ ██    ██ ██      ██      ██      ██   ██
// ██   ██ ██ ██   ████  ██████  ██████   ██████  ██      ██      ███████ ██   ██
//
// >>ringbuffer
_AOUT_PRIVATE int _aout_ring_idx(_aout_ring_t *ring, int i) {
    return (i % ring->num);
}

_AOUT_PRIVATE void _aout_ring_init(_aout_ring_t *ring, int num_slots) {
    AOUT_ASSERT((num_slots + 1) <= AOUT_RING_MAX_SLOTS);
    ring->head = 0;
    ring->tail = 0;
    /* one slot reserved to detect 'full' vs 'empty' */
    ring->num = num_slots + 1;
}

_AOUT_PRIVATE bool _aout_ring_full(_aout_ring_t *ring) {
    return _aout_ring_idx(ring, ring->head + 1) == ring->tail;
}

_AOUT_PRIVATE bool _aout_ring_empty(_aout_ring_t *ring) {
    return ring->head == ring->tail;
}

_AOUT_PRIVATE int _aout_ring_count(_aout_ring_t *ring) {
    int count;
    if (ring->head >= ring->tail) {
        count = ring->head - ring->tail;
    } else {
        count = (ring->head + ring->num) - ring->tail;
    }
    AOUT_ASSERT(count < ring->num);
    return count;
}

_AOUT_PRIVATE void _aout_ring_enqueue(_aout_ring_t *ring, int val) {
    AOUT_ASSERT(!_aout_ring_full(ring));
    ring->queue[ring->head] = val;
    ring->head = _aout_ring_idx(ring, ring->head + 1);
}

_AOUT_PRIVATE int _aout_ring_dequeue(_aout_ring_t *ring) {
    AOUT_ASSERT(!_aout_ring_empty(ring));
    int val = ring->queue[ring->tail];
    ring->tail = _aout_ring_idx(ring, ring->tail + 1);
    return val;
}

// ███████ ██ ███████  ██████
// ██      ██ ██      ██    ██
// █████   ██ █████   ██    ██
// ██      ██ ██      ██    ██
// ██      ██ ██       ██████
//
// >>fifo
_AOUT_PRIVATE void _aout_fifo_init_mutex(_aout_fifo_t *fifo) {
    /* this must be called before initializing both the backend and the fifo itself! */
    _aout_mutex_init(&fifo->mutex);
}

_AOUT_PRIVATE void _aout_fifo_destroy_mutex(_aout_fifo_t *fifo) {
    _aout_mutex_destroy(&fifo->mutex);
}

_AOUT_PRIVATE void _aout_fifo_init(_aout_fifo_t *fifo, int packet_size, int num_packets) {
    /* NOTE: there's a chicken-egg situation during the init phase where the
        streaming thread must be started before the fifo is actually initialized,
        thus the fifo init must already be protected from access by the fifo_read() func.
    */
    _aout_mutex_lock(&fifo->mutex);
    AOUT_ASSERT((packet_size > 0) && (num_packets > 0));
    fifo->packet_size = packet_size;
    fifo->num_packets = num_packets;
    fifo->base_ptr = (uint8_t *)_aout_malloc((size_t)(packet_size * num_packets));
    fifo->cur_packet = -1;
    fifo->cur_offset = 0;
    _aout_ring_init(&fifo->read_queue, num_packets);
    _aout_ring_init(&fifo->write_queue, num_packets);
    for (int i = 0; i < num_packets; i++) {
        _aout_ring_enqueue(&fifo->write_queue, i);
    }
    AOUT_ASSERT(_aout_ring_full(&fifo->write_queue));
    AOUT_ASSERT(_aout_ring_count(&fifo->write_queue) == num_packets);
    AOUT_ASSERT(_aout_ring_empty(&fifo->read_queue));
    AOUT_ASSERT(_aout_ring_count(&fifo->read_queue) == 0);
    fifo->valid = true;
    _aout_mutex_unlock(&fifo->mutex);
}

_AOUT_PRIVATE void _aout_fifo_shutdown(_aout_fifo_t *fifo) {
    AOUT_ASSERT(fifo->base_ptr);
    _aout_free(fifo->base_ptr);
    fifo->base_ptr = 0;
    fifo->valid = false;
}

_AOUT_PRIVATE int _aout_fifo_writable_bytes(_aout_fifo_t *fifo) {
    _aout_mutex_lock(&fifo->mutex);
    int num_bytes = (_aout_ring_count(&fifo->write_queue) * fifo->packet_size);
    if (fifo->cur_packet != -1) {
        num_bytes += fifo->packet_size - fifo->cur_offset;
    }
    _aout_mutex_unlock(&fifo->mutex);
    AOUT_ASSERT((num_bytes >= 0) && (num_bytes <= (fifo->num_packets * fifo->packet_size)));
    return num_bytes;
}

/* write new data to the write queue, this is called from main thread */
_AOUT_PRIVATE int _aout_fifo_write(_aout_fifo_t *fifo, const uint8_t *ptr, int num_bytes) {
    /* returns the number of bytes written, this will be smaller then requested
        if the write queue runs full
    */
    int all_to_copy = num_bytes;
    while (all_to_copy > 0) {
        /* need to grab a new packet? */
        if (fifo->cur_packet == -1) {
            _aout_mutex_lock(&fifo->mutex);
            if (!_aout_ring_empty(&fifo->write_queue)) {
                fifo->cur_packet = _aout_ring_dequeue(&fifo->write_queue);
            }
            _aout_mutex_unlock(&fifo->mutex);
            AOUT_ASSERT(fifo->cur_offset == 0);
        }
        /* append data to current write packet */
        if (fifo->cur_packet != -1) {
            int to_copy = all_to_copy;
            const int max_copy = fifo->packet_size - fifo->cur_offset;
            if (to_copy > max_copy) {
                to_copy = max_copy;
            }
            uint8_t *dst = fifo->base_ptr + fifo->cur_packet * fifo->packet_size + fifo->cur_offset;
            memcpy(dst, ptr, (size_t)to_copy);
            ptr += to_copy;
            fifo->cur_offset += to_copy;
            all_to_copy -= to_copy;
            AOUT_ASSERT(fifo->cur_offset <= fifo->packet_size);
            AOUT_ASSERT(all_to_copy >= 0);
        } else {
            /* early out if we're starving */
            int bytes_copied = num_bytes - all_to_copy;
            AOUT_ASSERT((bytes_copied >= 0) && (bytes_copied < num_bytes));
            return bytes_copied;
        }
        /* if write packet is full, push to read queue */
        if (fifo->cur_offset == fifo->packet_size) {
            _aout_mutex_lock(&fifo->mutex);
            _aout_ring_enqueue(&fifo->read_queue, fifo->cur_packet);
            _aout_mutex_unlock(&fifo->mutex);
            fifo->cur_packet = -1;
            fifo->cur_offset = 0;
        }
    }
    AOUT_ASSERT(all_to_copy == 0);
    return num_bytes;
}

/* read queued data, this is called form the stream callback (maybe separate thread) */
_AOUT_PRIVATE int _aout_fifo_read(_aout_fifo_t *fifo, uint8_t *ptr, int num_bytes) {
    /* NOTE: fifo_read might be called before the fifo is properly initialized */
    _aout_mutex_lock(&fifo->mutex);
    int num_bytes_copied = 0;
    if (fifo->valid) {
        AOUT_ASSERT(0 == (num_bytes % fifo->packet_size));
        AOUT_ASSERT(num_bytes <= (fifo->packet_size * fifo->num_packets));
        const int num_packets_needed = num_bytes / fifo->packet_size;
        uint8_t *dst = ptr;
        /* either pull a full buffer worth of data, or nothing */
        if (_aout_ring_count(&fifo->read_queue) >= num_packets_needed) {
            for (int i = 0; i < num_packets_needed; i++) {
                int packet_index = _aout_ring_dequeue(&fifo->read_queue);
                _aout_ring_enqueue(&fifo->write_queue, packet_index);
                const uint8_t *src = fifo->base_ptr + packet_index * fifo->packet_size;
                memcpy(dst, src, (size_t)fifo->packet_size);
                dst += fifo->packet_size;
                num_bytes_copied += fifo->packet_size;
            }
            AOUT_ASSERT(num_bytes == num_bytes_copied);
        }
    }
    _aout_mutex_unlock(&fifo->mutex);
    return num_bytes_copied;
}

// ██████  ██    ██ ███    ███ ███    ███ ██    ██
// ██   ██ ██    ██ ████  ████ ████  ████  ██  ██
// ██   ██ ██    ██ ██ ████ ██ ██ ████ ██   ████
// ██   ██ ██    ██ ██  ██  ██ ██  ██  ██    ██
// ██████   ██████  ██      ██ ██      ██    ██
//
// >>alsa
#if defined(_AOUT_LINUX)

_AOUT_PRIVATE bool _aout_alsa_stopping(void) {
#if defined(__TINYC__)
    _aout_mutex_lock(&_aout.fifo.mutex);
    bool stop = _aout.backend.thread_stop;
    _aout_mutex_unlock(&_aout.fifo.mutex);
    return stop;
#else
    return __atomic_load_n(&_aout.backend.thread_stop, __ATOMIC_ACQUIRE);
#endif
}

/* the streaming callback runs in a separate thread */
_AOUT_PRIVATE void *_aout_alsa_cb(void *param) {
    _AOUT_UNUSED(param);
    snd_pcm_uframes_t offset = 0;
    const snd_pcm_uframes_t block_frames = (snd_pcm_uframes_t)_aout.backend.buffer_frames;
    while (!_aout_alsa_stopping()) {
        /* Even a blocking device can accept less than a full block. Keep the
           remainder until it has been submitted before asking the mixer again. */
        const float *samples = _aout.backend.buffer + (size_t)offset * (size_t)_aout.num_channels;
        snd_pcm_sframes_t write_res = snd_pcm_writei(_aout.backend.device, samples, block_frames - offset);
        if (write_res < 0) {
            if (snd_pcm_recover(_aout.backend.device, (int)write_res, 1) < 0) {
                snd_pcm_wait(_aout.backend.device, 25);
            }
            continue;
        }
        if (write_res == 0) {
            snd_pcm_wait(_aout.backend.device, 25);
            continue;
        }
        offset += (snd_pcm_uframes_t)write_res;
        if (offset < block_frames) {
            continue;
        }
        offset = 0;
        if (_aout_has_callback()) {
            _aout_stream_callback(_aout.backend.buffer, _aout.backend.buffer_frames, _aout.num_channels);
        } else {
            if (0 == _aout_fifo_read(&_aout.fifo, (uint8_t *)_aout.backend.buffer, _aout.backend.buffer_byte_size)) {
                /* not enough read data available, fill the entire buffer with silence */
                _aout_clear(_aout.backend.buffer, (size_t)_aout.backend.buffer_byte_size);
            }
        }
    }
    return 0;
}

_AOUT_PRIVATE bool _aout_alsa_backend_init(void) {
    int dir;
    uint32_t rate;
    int rc = snd_pcm_open(&_aout.backend.device, "default", SND_PCM_STREAM_PLAYBACK, 0);
    if (rc < 0) {
        _AOUT_ERROR(ALSA_SND_PCM_OPEN_FAILED);
        return false;
    }

    /* configuration works by restricting the 'configuration space' step
       by step, we require all parameters except the sample rate to
       match perfectly
    */
    snd_pcm_hw_params_t *params = 0;
    snd_pcm_hw_params_alloca(&params);
    snd_pcm_hw_params_any(_aout.backend.device, params);
    snd_pcm_hw_params_set_access(_aout.backend.device, params, SND_PCM_ACCESS_RW_INTERLEAVED);
    if (0 > snd_pcm_hw_params_set_format(_aout.backend.device, params, SND_PCM_FORMAT_FLOAT_LE)) {
        _AOUT_ERROR(ALSA_FLOAT_SAMPLES_NOT_SUPPORTED);
        goto error;
    }
    if (0 > snd_pcm_hw_params_set_buffer_size(_aout.backend.device, params, (snd_pcm_uframes_t)_aout.buffer_frames)) {
        _AOUT_ERROR(ALSA_REQUESTED_BUFFER_SIZE_NOT_SUPPORTED);
        goto error;
    }
    if (0 > snd_pcm_hw_params_set_channels(_aout.backend.device, params, (uint32_t)_aout.num_channels)) {
        _AOUT_ERROR(ALSA_REQUESTED_CHANNEL_COUNT_NOT_SUPPORTED);
        goto error;
    }
    /* let ALSA pick a nearby sampling rate */
    rate = (uint32_t)_aout.sample_rate;
    dir = 0;
    if (0 > snd_pcm_hw_params_set_rate_near(_aout.backend.device, params, &rate, &dir)) {
        _AOUT_ERROR(ALSA_SND_PCM_HW_PARAMS_SET_RATE_NEAR_FAILED);
        goto error;
    }
    if (0 > snd_pcm_hw_params(_aout.backend.device, params)) {
        _AOUT_ERROR(ALSA_SND_PCM_HW_PARAMS_FAILED);
        goto error;
    }

    /* read back actual sample rate and channels */
    _aout.sample_rate = (int)rate;
    _aout.bytes_per_frame = _aout.num_channels * (int)sizeof(float);

    /* allocate the streaming buffer */
    _aout.backend.buffer_byte_size = _aout.buffer_frames * _aout.bytes_per_frame;
    _aout.backend.buffer_frames = _aout.buffer_frames;
    _aout.backend.buffer = (float *)_aout_malloc_clear((size_t)_aout.backend.buffer_byte_size);

    /* create the buffer-streaming start thread */
    if (0 != pthread_create(&_aout.backend.thread, 0, _aout_alsa_cb, 0)) {
        _AOUT_ERROR(ALSA_PTHREAD_CREATE_FAILED);
        goto error;
    }

    return true;
error:
    _aout_free(_aout.backend.buffer);
    _aout.backend.buffer = 0;
    if (_aout.backend.device) {
        snd_pcm_close(_aout.backend.device);
        _aout.backend.device = 0;
    }
    return false;
}

_AOUT_PRIVATE void _aout_alsa_backend_shutdown(void) {
    AOUT_ASSERT(_aout.backend.device);
#if defined(__TINYC__)
    _aout_mutex_lock(&_aout.fifo.mutex);
    _aout.backend.thread_stop = true;
    _aout_mutex_unlock(&_aout.fifo.mutex);
#else
    __atomic_store_n(&_aout.backend.thread_stop, true, __ATOMIC_RELEASE);
#endif
    pthread_join(_aout.backend.thread, 0);
    snd_pcm_drain(_aout.backend.device);
    snd_pcm_close(_aout.backend.device);
    _aout_free(_aout.backend.buffer);
}

// ██     ██  █████  ███████  █████  ██████  ██
// ██     ██ ██   ██ ██      ██   ██ ██   ██ ██
// ██  █  ██ ███████ ███████ ███████ ██████  ██
// ██ ███ ██ ██   ██      ██ ██   ██ ██      ██
//  ███ ███  ██   ██ ███████ ██   ██ ██      ██
//
// >>wasapi
#elif defined(_AOUT_WINDOWS)

/* fill intermediate buffer with new data and reset buffer_pos */
_AOUT_PRIVATE void _aout_wasapi_fill_buffer(void) {
    if (_aout_has_callback()) {
        _aout_stream_callback(_aout.backend.thread.src_buffer, _aout.backend.thread.src_buffer_frames, _aout.num_channels);
    } else {
        if (0 == _aout_fifo_read(&_aout.fifo, (uint8_t *)_aout.backend.thread.src_buffer, _aout.backend.thread.src_buffer_byte_size)) {
            /* not enough read data available, fill the entire buffer with silence */
            _aout_clear(_aout.backend.thread.src_buffer, (size_t)_aout.backend.thread.src_buffer_byte_size);
        }
    }
}

_AOUT_PRIVATE int _aout_wasapi_min(int a, int b) {
    return (a < b) ? a : b;
}

_AOUT_PRIVATE void _aout_wasapi_submit_buffer(int num_frames) {
    BYTE *wasapi_buffer = 0;
    if (FAILED(IAudioRenderClient_GetBuffer(_aout.backend.render_client, num_frames, &wasapi_buffer))) {
        return;
    }
    AOUT_ASSERT(wasapi_buffer);

    /* copy samples to WASAPI buffer, refill source buffer if needed */
    int num_remaining_samples = num_frames * _aout.num_channels;
    int buffer_pos = _aout.backend.thread.src_buffer_pos;
    const int buffer_size_in_samples = _aout.backend.thread.src_buffer_byte_size / (int)sizeof(float);
    float *dst = (float *)wasapi_buffer;
    const float *dst_end = dst + num_remaining_samples;
    _AOUT_UNUSED(dst_end); // suppress unused warning in release mode
    const float *src = _aout.backend.thread.src_buffer;

    while (num_remaining_samples > 0) {
        if (0 == buffer_pos) {
            _aout_wasapi_fill_buffer();
        }
        const int samples_to_copy = _aout_wasapi_min(num_remaining_samples, buffer_size_in_samples - buffer_pos);
        AOUT_ASSERT((buffer_pos + samples_to_copy) <= buffer_size_in_samples);
        AOUT_ASSERT((dst + samples_to_copy) <= dst_end);
        memcpy(dst, &src[buffer_pos], (size_t)samples_to_copy * sizeof(float));
        num_remaining_samples -= samples_to_copy;
        AOUT_ASSERT(num_remaining_samples >= 0);
        buffer_pos += samples_to_copy;
        dst += samples_to_copy;

        AOUT_ASSERT(buffer_pos <= buffer_size_in_samples);
        if (buffer_pos == buffer_size_in_samples) {
            buffer_pos = 0;
        }
    }
    _aout.backend.thread.src_buffer_pos = buffer_pos;
    IAudioRenderClient_ReleaseBuffer(_aout.backend.render_client, num_frames, 0);
}

_AOUT_PRIVATE DWORD WINAPI _aout_wasapi_thread_fn(LPVOID param) {
    (void)param;
    _aout_wasapi_submit_buffer(_aout.backend.thread.src_buffer_frames);
    IAudioClient_Start(_aout.backend.audio_client);
    while (!InterlockedCompareExchange(&_aout.backend.thread.stop, 0, 0)) {
        DWORD wait = WaitForSingleObject(_aout.backend.thread.buffer_end_event, INFINITE);
        if (wait != WAIT_OBJECT_0 || InterlockedCompareExchange(&_aout.backend.thread.stop, 0, 0))
            break;
        UINT32 padding = 0;
        if (FAILED(IAudioClient_GetCurrentPadding(_aout.backend.audio_client, &padding))) {
            continue;
        }
        AOUT_ASSERT(_aout.backend.thread.dst_buffer_frames >= padding);
        int num_frames = (int)_aout.backend.thread.dst_buffer_frames - (int)padding;
        if (num_frames > 0) {
            _aout_wasapi_submit_buffer(num_frames);
        }
    }
    return 0;
}

_AOUT_PRIVATE void _aout_wasapi_release(void) {
    if (_aout.backend.thread.src_buffer) {
        _aout_free(_aout.backend.thread.src_buffer);
        _aout.backend.thread.src_buffer = 0;
    }
    if (_aout.backend.render_client) {
        IAudioRenderClient_Release(_aout.backend.render_client);
        _aout.backend.render_client = 0;
    }
    if (_aout.backend.audio_client) {
        IAudioClient_Release(_aout.backend.audio_client);
        _aout.backend.audio_client = 0;
    }
    if (_aout.backend.device) {
        IMMDevice_Release(_aout.backend.device);
        _aout.backend.device = 0;
    }
    if (_aout.backend.device_enumerator) {
        IMMDeviceEnumerator_Release(_aout.backend.device_enumerator);
        _aout.backend.device_enumerator = 0;
    }
    if (0 != _aout.backend.thread.buffer_end_event) {
        CloseHandle(_aout.backend.thread.buffer_end_event);
        _aout.backend.thread.buffer_end_event = 0;
    }
    if (_aout.backend.com_initialized) {
        CoUninitialize();
        _aout.backend.com_initialized = false;
    }
}

_AOUT_PRIVATE bool _aout_wasapi_backend_init(void) {
    REFERENCE_TIME dur;
    HRESULT hr;
    hr = CoInitializeEx(0, COINIT_MULTITHREADED);
    // S_FALSE still acquired a COM reference. An existing STA belongs to the
    // caller; RPC_E_CHANGED_MODE must never be balanced with CoUninitialize.
    if (SUCCEEDED(hr))
        _aout.backend.com_initialized = true;
    else if (hr != RPC_E_CHANGED_MODE)
        return false;
    _aout.backend.thread.buffer_end_event = CreateEvent(0, FALSE, FALSE, 0);
    if (0 == _aout.backend.thread.buffer_end_event) {
        _AOUT_ERROR(WASAPI_CREATE_EVENT_FAILED);
        goto error;
    }
    if (FAILED(CoCreateInstance(_AOUT_WIN32COM_ID(_aout_CLSID_IMMDeviceEnumerator),
                                0, CLSCTX_ALL,
                                _AOUT_WIN32COM_ID(_aout_IID_IMMDeviceEnumerator),
                                (void **)&_aout.backend.device_enumerator))) {
        _AOUT_ERROR(WASAPI_CREATE_DEVICE_ENUMERATOR_FAILED);
        goto error;
    }
    if (FAILED(IMMDeviceEnumerator_GetDefaultAudioEndpoint(_aout.backend.device_enumerator,
                                                           eRender, eConsole,
                                                           &_aout.backend.device))) {
        _AOUT_ERROR(WASAPI_GET_DEFAULT_AUDIO_ENDPOINT_FAILED);
        goto error;
    }
    if (FAILED(IMMDevice_Activate(_aout.backend.device,
                                  _AOUT_WIN32COM_ID(_aout_IID_IAudioClient),
                                  CLSCTX_ALL, 0,
                                  (void **)&_aout.backend.audio_client))) {
        _AOUT_ERROR(WASAPI_DEVICE_ACTIVATE_FAILED);
        goto error;
    }

    WAVEFORMATEXTENSIBLE fmtex;
    _aout_clear(&fmtex, sizeof(fmtex));
    fmtex.Format.nChannels = (WORD)_aout.num_channels;
    fmtex.Format.nSamplesPerSec = (DWORD)_aout.sample_rate;
    fmtex.Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
    fmtex.Format.wBitsPerSample = 32;
    fmtex.Format.nBlockAlign = (fmtex.Format.nChannels * fmtex.Format.wBitsPerSample) / 8;
    fmtex.Format.nAvgBytesPerSec = fmtex.Format.nSamplesPerSec * fmtex.Format.nBlockAlign;
    fmtex.Format.cbSize = 22; /* WORD + DWORD + GUID */
    fmtex.Samples.wValidBitsPerSample = 32;
    if (_aout.num_channels == 1) {
        fmtex.dwChannelMask = SPEAKER_FRONT_CENTER;
    } else {
        fmtex.dwChannelMask = SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT;
    }
    fmtex.SubFormat = _aout_KSDATAFORMAT_SUBTYPE_IEEE_FLOAT;
    dur = (REFERENCE_TIME)(((double)_aout.buffer_frames) / (((double)_aout.sample_rate) * (1.0 / 10000000.0)));
    if (FAILED(IAudioClient_Initialize(_aout.backend.audio_client,
                                       AUDCLNT_SHAREMODE_SHARED,
                                       AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
                                       dur, 0, (WAVEFORMATEX *)&fmtex, 0))) {
        _AOUT_ERROR(WASAPI_AUDIO_CLIENT_INITIALIZE_FAILED);
        goto error;
    }
    if (FAILED(IAudioClient_GetBufferSize(_aout.backend.audio_client, &_aout.backend.thread.dst_buffer_frames))) {
        _AOUT_ERROR(WASAPI_AUDIO_CLIENT_GET_BUFFER_SIZE_FAILED);
        goto error;
    }
    if (FAILED(IAudioClient_GetService(_aout.backend.audio_client,
                                       _AOUT_WIN32COM_ID(_aout_IID_IAudioRenderClient),
                                       (void **)&_aout.backend.render_client))) {
        _AOUT_ERROR(WASAPI_AUDIO_CLIENT_GET_SERVICE_FAILED);
        goto error;
    }
    if (FAILED(IAudioClient_SetEventHandle(_aout.backend.audio_client, _aout.backend.thread.buffer_end_event))) {
        _AOUT_ERROR(WASAPI_AUDIO_CLIENT_SET_EVENT_HANDLE_FAILED);
        goto error;
    }
    _aout.bytes_per_frame = _aout.num_channels * (int)sizeof(float);
    _aout.backend.thread.src_buffer_frames = _aout.buffer_frames;
    _aout.backend.thread.src_buffer_byte_size = _aout.backend.thread.src_buffer_frames * _aout.bytes_per_frame;

    /* allocate an intermediate buffer for sample format conversion */
    _aout.backend.thread.src_buffer = (float *)_aout_malloc((size_t)_aout.backend.thread.src_buffer_byte_size);

    /* create streaming thread */
    _aout.backend.thread.thread_handle = CreateThread(NULL, 0, _aout_wasapi_thread_fn, 0, 0, 0);
    if (0 == _aout.backend.thread.thread_handle) {
        _AOUT_ERROR(WASAPI_CREATE_THREAD_FAILED);
        goto error;
    }
    return true;
error:
    _aout_wasapi_release();
    return false;
}

_AOUT_PRIVATE void _aout_wasapi_backend_shutdown(void) {
    if (_aout.backend.thread.thread_handle) {
        InterlockedExchange(&_aout.backend.thread.stop, 1);
        SetEvent(_aout.backend.thread.buffer_end_event);
        WaitForSingleObject(_aout.backend.thread.thread_handle, INFINITE);
        CloseHandle(_aout.backend.thread.thread_handle);
        _aout.backend.thread.thread_handle = 0;
    }
    if (_aout.backend.audio_client) {
        IAudioClient_Stop(_aout.backend.audio_client);
    }
    _aout_wasapi_release();
}

// ██     ██ ███████ ██████   █████  ██    ██ ██████  ██  ██████
// ██     ██ ██      ██   ██ ██   ██ ██    ██ ██   ██ ██ ██    ██
// ██  █  ██ █████   ██████  ███████ ██    ██ ██   ██ ██ ██    ██
// ██ ███ ██ ██      ██   ██ ██   ██ ██    ██ ██   ██ ██ ██    ██
//  ███ ███  ███████ ██████  ██   ██  ██████  ██████  ██  ██████
//
// >>webaudio
#elif defined(_AOUT_EMSCRIPTEN)

#ifdef __cplusplus
extern "C" {
#endif

EMSCRIPTEN_KEEPALIVE int _aout_emsc_pull(int num_frames) {
    AOUT_ASSERT(_aout.backend.buffer);
    if (num_frames == _aout.buffer_frames) {
        if (_aout_has_callback()) {
            _aout_stream_callback((float *)_aout.backend.buffer, num_frames, _aout.num_channels);
        } else {
            const int num_bytes = num_frames * _aout.bytes_per_frame;
            if (0 == _aout_fifo_read(&_aout.fifo, _aout.backend.buffer, num_bytes)) {
                /* not enough read data available, fill the entire buffer with silence */
                _aout_clear(_aout.backend.buffer, (size_t)num_bytes);
            }
        }
        int res = (int)_aout.backend.buffer;
        return res;
    } else {
        return 0;
    }
}

#ifdef __cplusplus
} /* extern "C" */
#endif

/* setup the WebAudio context and attach a ScriptProcessorNode */
EM_JS(int, aout_js_init, (int sample_rate, int num_channels, int buffer_size), {
    if (Module.konturWebAudio && Module.konturWebAudio.contexts.size) return 0;
    Module._aout_context = null;
    Module._aout_node = null;
    try {
    if (typeof AudioContext !== 'undefined') {
        Module._aout_context = new AudioContext({
            sampleRate: sample_rate,
            latencyHint: 'interactive',
        });
    }
    else {
        Module._aout_context = null;
        console.log('audio_out: no WebAudio');
    }
    if (Module._aout_context) {

        Module._aout_node = Module._aout_context.createScriptProcessor(buffer_size, 0, num_channels);
        Module._aout_node.onaudioprocess = (event) => {
            const num_frames = event.outputBuffer.length;
            const ptr = __aout_emsc_pull(num_frames);
            if (ptr) {
                const num_channels = event.outputBuffer.numberOfChannels;
                for (let chn = 0; chn < num_channels; chn++) {
                    const chan = event.outputBuffer.getChannelData(chn);
                    for (let i = 0; i < num_frames; i++) {
                        chan[i] = HEAPF32[(ptr>>2) + ((num_channels*i)+chn)]
                    }
                }
            }
        };
        Module._aout_node.connect(Module._aout_context.destination);

        // in some browsers, WebAudio needs to be activated on a user action
        const resume_webaudio = () => {
            if (Module._aout_context) {
                const state = Module._aout_context.state;
                if ((state === 'suspended') || (state === 'interrupted')) {
                    Module._aout_context.resume().catch((err) => {
                        console.warn('audio_out: WebAudio resume failed');
                    });
                }
            }
        };
        Module._aout_context.onstatechange = resume_webaudio;
        const visible_webaudio = () => {
            if (document.visibilityState === 'visible') resume_webaudio();
        };
        Module._aout_listeners = { resume: resume_webaudio, visible: visible_webaudio };
        document.addEventListener('visibilitychange', visible_webaudio);
        document.addEventListener('click', resume_webaudio, {once:true});
        document.addEventListener('touchend', resume_webaudio, {once:true});
        document.addEventListener('keydown', resume_webaudio, {once:true});
        return 1;
    }
    else {
        return 0;
    }
    } catch (error) {
        // Browser policy or an unavailable device is a recoverable open error.
        // Never unwind a JS exception through the owning Kontur constructor.
        const failed = Module._aout_context;
        if (Module._aout_node) {
            Module._aout_node.onaudioprocess = null;
            Module._aout_node.disconnect();
        }
        if (failed) {
            failed.onstatechange = null;
            failed.close().catch(() => {});
        }
        Module._aout_context = null;
        Module._aout_node = null;
        return 0;
    }
})

/* shutdown the WebAudioContext and ScriptProcessorNode */
EM_JS(void, aout_js_shutdown, (void), {
    \x2F\x2A\x2A @suppress {missingProperties} \x2A\x2F
    const listeners = Module._aout_listeners;
    if (listeners) {
        document.removeEventListener('visibilitychange', listeners.visible);
        document.removeEventListener('click', listeners.resume);
        document.removeEventListener('touchend', listeners.resume);
        document.removeEventListener('keydown', listeners.resume);
        Module._aout_listeners = null;
    }
    const ctx = Module._aout_context;
    if (ctx) {
        ctx.onstatechange = null;
        if (Module._aout_node) {
            Module._aout_node.onaudioprocess = null;
            Module._aout_node.disconnect();
        }
        ctx.close().catch(() => {});
        Module._aout_context = null;
        Module._aout_node = null;
    }
})

/* get the actual sample rate back from the WebAudio context */
EM_JS(int, aout_js_sample_rate, (void), {
    if (Module._aout_context) {
        return Module._aout_context.sampleRate;
    }
    else {
        return 0;
    }
})

/* get the actual buffer size in number of frames */
EM_JS(int, aout_js_buffer_frames, (void), {
    if (Module._aout_node) {
        return Module._aout_node.bufferSize;
    }
    else {
        return 0;
    }
})

/* return 1 if the WebAudio context is currently suspended (or interrupted), else 0 */
EM_JS(int, aout_js_suspended, (void), {
    if (Module._aout_context) {
        const state = Module._aout_context.state;
        if ((state === 'suspended') || (state === 'interrupted')) {
            return 1;
        } else {
            return 0;
        }
    } else {
        // shouldn't actually happen since caller makes sure that setup has been called
        return 0;
    }
})

_AOUT_PRIVATE bool _aout_webaudio_backend_init(void) {
    if (aout_js_init(_aout.sample_rate, _aout.num_channels, _aout.buffer_frames)) {
        _aout.bytes_per_frame = (int)sizeof(float) * _aout.num_channels;
        _aout.sample_rate = aout_js_sample_rate();
        _aout.buffer_frames = aout_js_buffer_frames();
        const size_t buf_size = (size_t)(_aout.buffer_frames * _aout.bytes_per_frame);
        _aout.backend.buffer = (uint8_t *)_aout_malloc(buf_size);
        return true;
    } else {
        return false;
    }
}

_AOUT_PRIVATE void _aout_webaudio_backend_shutdown(void) {
    aout_js_shutdown();
    if (_aout.backend.buffer) {
        _aout_free(_aout.backend.buffer);
        _aout.backend.buffer = 0;
    }
}

//  █████   █████  ██    ██ ██████  ██  ██████
// ██   ██ ██   ██ ██    ██ ██   ██ ██ ██    ██
// ███████ ███████ ██    ██ ██   ██ ██ ██    ██
// ██   ██ ██   ██ ██    ██ ██   ██ ██ ██    ██
// ██   ██ ██   ██  ██████  ██████  ██  ██████
//
// >>android
#elif defined(_AOUT_ANDROID)

_AOUT_PRIVATE void _aout_android_fill(float *output, int frames, int channels, void *user) {
    _AOUT_UNUSED(user);
    if (_aout_has_callback())
        _aout_stream_callback(output, frames, channels);
    else {
        int bytes = frames * channels * (int)sizeof(float);
        if (!_aout_fifo_read(&_aout.fifo, (uint8_t *)output, bytes))
            memset(output, 0, (size_t)bytes);
    }
}

_AOUT_PRIVATE void _aout_android_backend_shutdown(void) {
    ka_android_close(&_aout.backend);
}

_AOUT_PRIVATE bool _aout_android_backend_init(void) {
    _aout.bytes_per_frame = _aout.num_channels * (int)sizeof(float);
    return ka_android_init(&_aout.backend, _aout.sample_rate, _aout.num_channels, _aout.buffer_frames, _aout_android_fill, NULL);
}

//  ██████  ██████  ██████  ███████  █████  ██    ██ ██████  ██  ██████
// ██      ██    ██ ██   ██ ██      ██   ██ ██    ██ ██   ██ ██ ██    ██
// ██      ██    ██ ██████  █████   ███████ ██    ██ ██   ██ ██ ██    ██
// ██      ██    ██ ██   ██ ██      ██   ██ ██    ██ ██   ██ ██ ██    ██
//  ██████  ██████  ██   ██ ███████ ██   ██  ██████  ██████  ██  ██████
//
// >>coreaudio
#elif defined(_AOUT_APPLE)

#if defined(_AOUT_IOS)
// silence iOS AVAudioSessionInterruptionTypeBegan deprecation warning
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#if __has_feature(objc_arc)
#define _AOUT_OBJC_RELEASE(obj) \
    { obj = nil; }
#else
#define _AOUT_OBJC_RELEASE(obj) \
    {                           \
        [obj release];          \
        obj = nil;              \
    }
#endif

@interface _aout_interruption_handler : NSObject {
}
@end

@implementation _aout_interruption_handler

- (id)init {
    self = [super init];
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handle_interruption:) name:AVAudioSessionInterruptionNotification object:session];
    return self;
}

- (void)dealloc {
    [self remove_handler];
#if !__has_feature(objc_arc)
    [super dealloc];
#endif
}

- (void)remove_handler {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:@"AVAudioSessionInterruptionNotification" object:nil];
}

- (void)handle_interruption:(NSNotification *)notification {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    AOUT_ASSERT(session);
    NSDictionary *dict = notification.userInfo;
    AOUT_ASSERT(dict);
    NSInteger type = [[dict valueForKey:AVAudioSessionInterruptionTypeKey] integerValue];
    switch (type) {
    case AVAudioSessionInterruptionTypeBegan:
        if (_aout.backend.ca_audio_queue) {
            AudioQueuePause(_aout.backend.ca_audio_queue);
        }
        [session setActive:false error:nil];
        break;
    case AVAudioSessionInterruptionTypeEnded:
        [session setActive:true error:nil];
        if (_aout.backend.ca_audio_queue) {
            AudioQueueStart(_aout.backend.ca_audio_queue, NULL);
        }
        break;
    default:
        break;
    }
}

@end
#pragma clang diagnostic pop
#endif // _AOUT_IOS

/* NOTE: the buffer data callback is called on a separate thread! */
_AOUT_PRIVATE void _aout_coreaudio_callback(void *user_data, AudioQueueRef queue, AudioQueueBufferRef buffer) {
    _AOUT_UNUSED(user_data);
    if (_aout_has_callback()) {
        const int num_frames = (int)buffer->mAudioDataByteSize / _aout.bytes_per_frame;
        const int num_channels = _aout.num_channels;
        _aout_stream_callback((float *)buffer->mAudioData, num_frames, num_channels);
    } else {
        uint8_t *ptr = (uint8_t *)buffer->mAudioData;
        int num_bytes = (int)buffer->mAudioDataByteSize;
        if (0 == _aout_fifo_read(&_aout.fifo, ptr, num_bytes)) {
            /* not enough read data available, fill the entire buffer with silence */
            _aout_clear(ptr, (size_t)num_bytes);
        }
    }
    AudioQueueEnqueueBuffer(queue, buffer, 0, NULL);
}

_AOUT_PRIVATE void _aout_coreaudio_backend_shutdown(void) {
    if (_aout.backend.ca_audio_queue) {
        AudioQueueStop(_aout.backend.ca_audio_queue, true);
        AudioQueueDispose(_aout.backend.ca_audio_queue, false);
        _aout.backend.ca_audio_queue = 0;
    }
#if defined(_AOUT_IOS)
    /* remove interruption handler */
    if (_aout.backend.ca_interruption_handler != nil) {
        [_aout.backend.ca_interruption_handler remove_handler];
        _AOUT_OBJC_RELEASE(_aout.backend.ca_interruption_handler);
    }
    /* deactivate audio session */
    AVAudioSession *session = [AVAudioSession sharedInstance];
    AOUT_ASSERT(session);
    [session setActive:false error:nil];
    ;
#endif // _AOUT_IOS
}

_AOUT_PRIVATE bool _aout_coreaudio_backend_init(void) {
    AOUT_ASSERT(0 == _aout.backend.ca_audio_queue);

#if defined(_AOUT_IOS)
    /* activate audio session */
    AVAudioSession *session = [AVAudioSession sharedInstance];
    AOUT_ASSERT(session != nil);
    [session setCategory:AVAudioSessionCategoryPlayback error:nil];
    [session setActive:true error:nil];

    /* create interruption handler */
    _aout.backend.ca_interruption_handler = [[_aout_interruption_handler alloc] init];
#endif

    /* create an audio queue with fp32 samples */
    AudioStreamBasicDescription fmt;
    _aout_clear(&fmt, sizeof(fmt));
    fmt.mSampleRate = (double)_aout.sample_rate;
    fmt.mFormatID = kAudioFormatLinearPCM;
    fmt.mFormatFlags = kLinearPCMFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    fmt.mFramesPerPacket = 1;
    fmt.mChannelsPerFrame = (uint32_t)_aout.num_channels;
    fmt.mBytesPerFrame = (uint32_t)sizeof(float) * (uint32_t)_aout.num_channels;
    fmt.mBytesPerPacket = fmt.mBytesPerFrame;
    fmt.mBitsPerChannel = 32;
    OSStatus res = AudioQueueNewOutput(&fmt, _aout_coreaudio_callback, 0, NULL, NULL, 0, &_aout.backend.ca_audio_queue);
    if (0 != res) {
        _AOUT_ERROR(COREAUDIO_NEW_OUTPUT_FAILED);
        return false;
    }
    AOUT_ASSERT(_aout.backend.ca_audio_queue);

    /* create 2 audio buffers */
    for (int i = 0; i < 2; i++) {
        AudioQueueBufferRef buf = NULL;
        const uint32_t buf_byte_size = (uint32_t)_aout.buffer_frames * fmt.mBytesPerFrame;
        res = AudioQueueAllocateBuffer(_aout.backend.ca_audio_queue, buf_byte_size, &buf);
        if (0 != res) {
            _AOUT_ERROR(COREAUDIO_ALLOCATE_BUFFER_FAILED);
            _aout_coreaudio_backend_shutdown();
            return false;
        }
        buf->mAudioDataByteSize = buf_byte_size;
        _aout_clear(buf->mAudioData, buf->mAudioDataByteSize);
        AudioQueueEnqueueBuffer(_aout.backend.ca_audio_queue, buf, 0, NULL);
    }

    /* init or modify actual playback parameters */
    _aout.bytes_per_frame = (int)fmt.mBytesPerFrame;

    /* ...and start playback */
    res = AudioQueueStart(_aout.backend.ca_audio_queue, NULL);
    if (0 != res) {
        _AOUT_ERROR(COREAUDIO_START_FAILED);
        _aout_coreaudio_backend_shutdown();
        return false;
    }
    return true;
}

// ██   ██ ██ ████████  █████
// ██   ██ ██    ██    ██   ██
// ██   ██ ██    ██    ███████
// ██   ██ ██    ██    ██   ██
//  █████  ██    ██    ██   ██
//
// >>vita
#else
#error "unsupported platform"
#endif

bool _aout_backend_init(void) {
#if defined(_AOUT_LINUX)
    return _aout_alsa_backend_init();
#elif defined(_AOUT_WINDOWS)
    return _aout_wasapi_backend_init();
#elif defined(_AOUT_EMSCRIPTEN)
    return _aout_webaudio_backend_init();
#elif defined(_AOUT_ANDROID)
    return _aout_android_backend_init();
#elif defined(_AOUT_APPLE)
    return _aout_coreaudio_backend_init();
#else
#error "unknown platform"
#endif
}

void _aout_backend_shutdown(void) {
#if defined(_AOUT_LINUX)
    _aout_alsa_backend_shutdown();
#elif defined(_AOUT_WINDOWS)
    _aout_wasapi_backend_shutdown();
#elif defined(_AOUT_EMSCRIPTEN)
    _aout_webaudio_backend_shutdown();
#elif defined(_AOUT_ANDROID)
    _aout_android_backend_shutdown();
#elif defined(_AOUT_APPLE)
    _aout_coreaudio_backend_shutdown();
#else
#error "unknown platform"
#endif
}

// ██████  ██    ██ ██████  ██      ██  ██████
// ██   ██ ██    ██ ██   ██ ██      ██ ██
// ██████  ██    ██ ██████  ██      ██ ██
// ██      ██    ██ ██   ██ ██      ██ ██
// ██       ██████  ██████  ███████ ██  ██████
//
// >>public
AOUT_API_IMPL void aout_setup(const aout_desc *desc) {
    AOUT_ASSERT(!_aout.valid);
    AOUT_ASSERT(!_aout.setup_called);
    AOUT_ASSERT(desc);
    _aout_clear(&_aout, sizeof(_aout));
    _aout.setup_called = true;
    _aout.desc = *desc;
    _aout.stream_cb = desc->stream_cb;
    _aout.stream_userdata_cb = desc->stream_userdata_cb;
    _aout.user_data = desc->user_data;
    _aout.sample_rate = _aout_def(_aout.desc.sample_rate, _AOUT_DEFAULT_SAMPLE_RATE);
    _aout.buffer_frames = _aout_def(_aout.desc.buffer_frames, _AOUT_DEFAULT_BUFFER_FRAMES);
    _aout.packet_frames = _aout_def(_aout.desc.packet_frames, _AOUT_DEFAULT_PACKET_FRAMES);
    _aout.num_packets = _aout_def(_aout.desc.num_packets, _AOUT_DEFAULT_NUM_PACKETS);
    _aout.num_channels = _aout_def(_aout.desc.num_channels, 1);
    _aout_fifo_init_mutex(&_aout.fifo);
    if (_aout_backend_init()) {
        /* the backend might not support the requested exact buffer size,
           make sure the actual buffer size is still a multiple of
           the requested packet size
        */
        if (0 != (_aout.buffer_frames % _aout.packet_frames)) {
            _AOUT_ERROR(BACKEND_BUFFER_SIZE_ISNT_MULTIPLE_OF_PACKET_SIZE);
            _aout_backend_shutdown();
            return;
        }
        AOUT_ASSERT(_aout.bytes_per_frame > 0);
        _aout_fifo_init(&_aout.fifo, _aout.packet_frames * _aout.bytes_per_frame, _aout.num_packets);
        _aout.valid = true;
    } else {
        _aout_fifo_destroy_mutex(&_aout.fifo);
    }
}

#if defined(_AOUT_ANDROID) || defined(_AOUT_LINUX)
// AudioFlinger and ALSA may wait for a driver or a service restart. Only the
// device owner begins, polls or joins a setup. desc.user_data stays pinned
// until the join and aout_shutdown, including when the owner abandons a job.
static struct {
    pthread_t thread;
    aout_desc desc;
    bool active;
    int done;
} _aout_open_job;

static void *_aout_open_worker(void *unused) {
    (void)unused;
    aout_setup(&_aout_open_job.desc);
    __atomic_store_n(&_aout_open_job.done, 1, __ATOMIC_RELEASE);
    return NULL;
}

AOUT_API_IMPL bool aout_begin_setup(const aout_desc *desc) {
    if (!desc || _aout_open_job.active || _aout.setup_called)
        return false;
    _aout_open_job.desc = *desc;
    __atomic_store_n(&_aout_open_job.done, 0, __ATOMIC_RELAXED);
    if (pthread_create(&_aout_open_job.thread, NULL, _aout_open_worker, NULL) != 0) {
        _aout_open_job.desc = (aout_desc){0};
        return false;
    }
    _aout_open_job.active = true;
    return true;
}

AOUT_API_IMPL bool aout_setup_ready(void) {
    return _aout_open_job.active && __atomic_load_n(&_aout_open_job.done, __ATOMIC_ACQUIRE);
}

AOUT_API_IMPL void aout_join_setup(void) {
    if (_aout_open_job.active) {
        // The callback target must outlive every native use of the descriptor.
        if (pthread_join(_aout_open_job.thread, NULL) != 0)
            abort();
        _aout_open_job.desc = (aout_desc){0};
        _aout_open_job.active = false;
    }
}
#endif

AOUT_API_IMPL void aout_shutdown(void) {
    AOUT_ASSERT(_aout.setup_called);
    _aout.setup_called = false;
    if (_aout.valid) {
        _aout_backend_shutdown();
        _aout_fifo_shutdown(&_aout.fifo);
        _aout_fifo_destroy_mutex(&_aout.fifo);
        _aout.valid = false;
    }
}

AOUT_API_IMPL bool aout_isvalid(void) {
    return _aout.valid;
}

AOUT_API_IMPL void *aout_userdata(void) {
    AOUT_ASSERT(_aout.setup_called);
    return _aout.desc.user_data;
}

AOUT_API_IMPL aout_desc aout_query_desc(void) {
    AOUT_ASSERT(_aout.setup_called);
    return _aout.desc;
}

AOUT_API_IMPL int aout_sample_rate(void) {
    AOUT_ASSERT(_aout.setup_called);
    return _aout.sample_rate;
}

AOUT_API_IMPL int aout_buffer_frames(void) {
    AOUT_ASSERT(_aout.setup_called);
    return _aout.buffer_frames;
}

AOUT_API_IMPL int aout_channels(void) {
    AOUT_ASSERT(_aout.setup_called);
    return _aout.num_channels;
}

AOUT_API_IMPL bool aout_suspended(void) {
    AOUT_ASSERT(_aout.setup_called);
#if defined(_AOUT_EMSCRIPTEN)
    if (_aout.valid) {
        return 1 == aout_js_suspended();
    } else {
        return false;
    }
#else
    return false;
#endif
}

AOUT_API_IMPL int aout_expect(void) {
    AOUT_ASSERT(_aout.setup_called);
    if (_aout.valid) {
        const int num_frames = _aout_fifo_writable_bytes(&_aout.fifo) / _aout.bytes_per_frame;
        return num_frames;
    } else {
        return 0;
    }
}

AOUT_API_IMPL int aout_push(const float *frames, int num_frames) {
    AOUT_ASSERT(_aout.setup_called);
    AOUT_ASSERT(frames && (num_frames > 0));
    if (_aout.valid) {
        const int num_bytes = num_frames * _aout.bytes_per_frame;
        const int num_written = _aout_fifo_write(&_aout.fifo, (const uint8_t *)frames, num_bytes);
        return num_written / _aout.bytes_per_frame;
    } else {
        return 0;
    }
}

#undef _aout_def
#undef _aout_def_flt

#if defined(_AOUT_WINDOWS)
#ifdef _MSC_VER
#pragma warning(pop)
#endif
#endif
