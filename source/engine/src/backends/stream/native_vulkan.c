#include "native_vulkan.h"
#include "../../internal/gfx/native.h"
#include "../../internal/gfx/vulkan_surface.h"
#include <stddef.h>
static void *ks_window;

int ks_open(void *window, void *display, int gles, int vsync, int width, int height) {
    (void)gles;
    if (width <= 0 || height <= 0)
        return 0;
    ks_window = window;
    kg_vk_surface(window, display, (uint32_t)width, (uint32_t)height, vsync);
    return 1;
}

void ks_close(void) {
    ks_window = NULL;
    kg_vk_surface(NULL, NULL, 0, 0, 1);
}

void ks_detach(void) {
    ks_window = NULL;
    kg_vk_detach();
}

int ks_set_window(void *window) {
    ks_window = window;
    return window != NULL;
}

int ks_resize(int width, int height) {
    return width > 0 && height > 0 && kg_vk_resize(ks_window, (uint32_t)width, (uint32_t)height);
}

int ks_present(void) {
    return 1;
} /* submission also presents the Vulkan image */

void ks_capture(void) {
    kg_vk_capture();
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    return kg_vk_pixel(x, y, rgba);
}

int ks_capture_write(const char *path) {
    return kg_vk_capture_write(path);
}

const char *ks_error(void) {
    return kg_error(0);
}
