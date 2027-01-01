#ifndef KENGINE_STREAM_NATIVE_PORTABLE_H
#define KENGINE_STREAM_NATIVE_PORTABLE_H
#include <stdint.h>
int ks_open(void *window, void *display, int gles, int vsync, int width, int height);
int ks_attach(uint64_t device);
void ks_close(void);
void ks_detach(void);
int ks_set_window(void *window);
int ks_resize(int width, int height);
int ks_present(void);
void ks_capture(void);
int ks_pixel(int x, int y, uint8_t *rgba);
int ks_capture_write(const char *path);
const char *ks_error(void);
#endif
