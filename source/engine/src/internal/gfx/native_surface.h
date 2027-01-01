#ifndef KENGINE_NATIVE_SURFACE_H
#define KENGINE_NATIVE_SURFACE_H
#include <stdint.h>
/* HWND on Windows, CAMetalLayer on Apple. All calls use validated device tokens. */
int kg_native_configure(uint64_t device, void *window, uint32_t width, uint32_t height, int vsync);
void kg_native_detach(uint64_t device);
void kg_native_capture(uint64_t device);
int kg_native_pixel(uint64_t device, int x, int y, uint8_t *rgba);
int kg_native_capture_write(uint64_t device, const char *path);
#endif
