#ifndef KENGINE_WEBGPU_PREPARE_H
#define KENGINE_WEBGPU_PREPARE_H
#include <stdint.h>
/* Call on successive event-loop ticks: 0 pending, 1 ready, -1 unavailable.
 * Only then call gfx.open; no synchronous waiting or Asyncify is required. */
int kg_webgpu_prepare(void);
/* Configure outside recording; window is the window layer's canvas selector. */
int kg_webgpu_configure(uint64_t device, void *window, uint32_t width, uint32_t height);
void kg_webgpu_detach(uint64_t device);
/* Explicit asynchronous screenshot. Pixel/write return 0 until readback is ready. */
void kg_webgpu_capture(uint64_t device);
int kg_webgpu_pixel(uint64_t device, int x, int y, uint8_t *rgba);
int kg_webgpu_capture_write(uint64_t device, const char *path);
#endif
