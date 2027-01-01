#include "native_portable.h"
#include "../../internal/gfx/native_surface.h"
#include "../../internal/gfx/native.h"
#include <stddef.h>

static struct {
    uint64_t device;
    void *window;
    int width, height, vsync;
} ks_native;

int ks_open(void *window, void *display, int gles, int vsync, int width, int height) {
    (void)display;
    (void)gles;
    if (ks_native.device || !window || width <= 0 || height <= 0)
        return 0;
    ks_native.window = window;
    ks_native.width = width;
    ks_native.height = height;
    ks_native.vsync = vsync;
    return 1;
}

int ks_attach(uint64_t device) {
    ks_native.device = device;
    return kg_native_configure(device, ks_native.window, ks_native.width, ks_native.height, ks_native.vsync);
}

void ks_close(void) {
    kg_native_detach(ks_native.device);
    ks_native.device = 0;
    ks_native.window = NULL;
}

void ks_detach(void) {
    kg_native_detach(ks_native.device);
    ks_native.window = NULL;
}

int ks_set_window(void *window) {
    ks_native.window = window;
    return window != NULL;
}

int ks_resize(int w, int h) {
    if (w <= 0 || h <= 0 || !kg_native_configure(ks_native.device, ks_native.window, w, h, ks_native.vsync))
        return 0;
    ks_native.width = w;
    ks_native.height = h;
    return 1;
}

int ks_present(void) {
    return 1;
}

void ks_capture(void) {
    kg_native_capture(ks_native.device);
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    return kg_native_pixel(ks_native.device, x, y, rgba);
}

int ks_capture_write(const char *path) {
    return kg_native_capture_write(ks_native.device, path);
}

const char *ks_error(void) {
    return kg_error(ks_native.device);
}
