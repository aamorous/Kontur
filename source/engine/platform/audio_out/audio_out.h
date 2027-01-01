// audio_out.h — the sound device: one float stream the program fills from
// the device's thread (stream callback), or pushes to (aout_push). See
// audio_out.c. The Odin side: audio_out.odin (package aout).
#ifndef AOUT_INCLUDED
#define AOUT_INCLUDED
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct aout_desc {
    int sample_rate; // asked for (the device may give another: aout_sample_rate)
    int num_channels; // 1 by default
    int buffer_frames; // frames in the device's buffer
    int packet_frames; // (push mode) frames in a packet
    int num_packets; // (push mode) packets in the queue
    void (*stream_cb)(float *buffer, int num_frames, int num_channels);
    void (*stream_userdata_cb)(float *buffer, int num_frames, int num_channels, void *user_data);
    void *user_data;
    // its own messages: level 0 panic, 1 error, 2 warning, 3 info
    void (*log_cb)(uint32_t level, const char *message, uint32_t line);
} aout_desc;

void aout_setup(const aout_desc *desc);
// Linux and Android. After begin succeeds, use only setup_ready and join_setup
// until the join. Follow with the usual isvalid / shutdown, even on failure.
bool aout_begin_setup(const aout_desc *desc);
bool aout_setup_ready(void);
void aout_join_setup(void);
void aout_shutdown(void);
bool aout_isvalid(void);
void *aout_userdata(void);
aout_desc aout_query_desc(void);
int aout_sample_rate(void);
int aout_buffer_frames(void);
int aout_channels(void);
bool aout_suspended(void); // a browser's context not yet resumed
int aout_expect(void); // (push mode) frames the queue has room for
int aout_push(const float *frames, int num_frames);

#ifdef __cplusplus
}
#endif
#endif // AOUT_INCLUDED
