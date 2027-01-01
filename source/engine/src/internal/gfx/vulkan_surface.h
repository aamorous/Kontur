#ifndef KENGINE_VULKAN_SURFACE_H
#define KENGINE_VULKAN_SURFACE_H
#include <stdint.h>
/* Surface setup happens before device.open; no EGL/GL context is created. */
void kg_vk_surface(void *window, void *display, uint32_t width, uint32_t height, int vsync);
int kg_vk_resize(void *window, uint32_t width, uint32_t height);
void kg_vk_detach(void);
void kg_vk_capture(void);
int kg_vk_pixel(int x, int y, uint8_t *rgba);
int kg_vk_capture_write(const char *path);
const char *kg_vk_name(void);
#endif
