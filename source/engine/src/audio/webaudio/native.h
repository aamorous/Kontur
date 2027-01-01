#ifndef KENGINE_WEBAUDIO_H
#define KENGINE_WEBAUDIO_H
#include <stdint.h>
uint32_t kwa_open(int sounds, int voices, int bytes, int encoded, int sample_rate);
void kwa_close(uint32_t context);
int kwa_valid(uint32_t context);
uint32_t kwa_load(uint32_t context, const char *key, const char *url, int stream);
uint32_t kwa_load_data(uint32_t context, const char *key, const void *data, int bytes);
int kwa_status(uint32_t context, uint32_t sound);
int kwa_error(uint32_t context, uint32_t sound, char *buffer, int capacity);
double kwa_duration(uint32_t context, uint32_t sound);
int kwa_channels(uint32_t context, uint32_t sound);
int kwa_rate(uint32_t context, uint32_t sound);
int kwa_bytes(uint32_t context);
int kwa_pending(uint32_t context);
uint32_t kwa_revision(uint32_t context);
void kwa_release(uint32_t context, uint32_t sound);
uint32_t kwa_play(uint32_t context, uint32_t sound, float volume, float pitch, float pan, int loop);
int kwa_change(uint32_t context, uint32_t voice, float volume, float pitch, float pan);
void kwa_stop(uint32_t context, uint32_t voice);
int kwa_playing(uint32_t context, uint32_t voice);
double kwa_position(uint32_t context, uint32_t voice);
void kwa_volume(uint32_t context, float volume);
float kwa_get_volume(uint32_t context);
void kwa_pause(uint32_t context, int paused);
int kwa_paused(uint32_t context);
void kwa_background(uint32_t context, int background);
int kwa_suspended(uint32_t context);
int kwa_resume(uint32_t context);
int kwa_sample_rate(uint32_t context);
#endif
