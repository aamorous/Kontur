#include "native_auto.h"
#include "../../internal/gfx/selection.h"
#define KS_LEGACY (kg_legacy_gl())
#define ks_open ks_gl_open
#define ks_close ks_gl_close
#define ks_detach ks_gl_detach
#define ks_set_window ks_gl_set_window
#define ks_resize ks_gl_resize
#define ks_present ks_gl_present
#define ks_capture ks_gl_capture
#define ks_pixel ks_gl_pixel
#define ks_capture_write ks_gl_capture_write
#define ks_error ks_gl_error
#include "native.c"
#undef ks_open
#undef ks_close
#undef ks_detach
#undef ks_set_window
#undef ks_resize
#undef ks_present
#undef ks_capture
#undef ks_pixel
#undef ks_capture_write
#undef ks_error
#define ks_open ks_vk_open
#define ks_close ks_vk_close
#define ks_detach ks_vk_detach
#define ks_set_window ks_vk_set_window
#define ks_resize ks_vk_resize
#define ks_present ks_vk_present
#define ks_capture ks_vk_capture
#define ks_pixel ks_vk_pixel
#define ks_capture_write ks_vk_capture_write
#define ks_error ks_vk_error
#include "native_vulkan.c"
#undef ks_open
#undef ks_close
#undef ks_detach
#undef ks_set_window
#undef ks_resize
#undef ks_present
#undef ks_capture
#undef ks_pixel
#undef ks_capture_write
#undef ks_error

/* The adapter owns its opened context until close, independently of the next
 * chain selection. No context/device open performs an implicit fallback. */
static int ks_owner;

int ks_open(void *window, void *display, int gles, int vsync, int width, int height) {
    if (ks_owner)
        return 0;
    int owner = kg_current_backend();
    int ready = owner == 2 ? ks_vk_open(window, display, gles, vsync, width, height) : ks_gl_open(window, display, gles, vsync, width, height);
    if (ready)
        ks_owner = owner;
    return ready;
}

void ks_close(void) {
    if (ks_owner == 2)
        ks_vk_close();
    else if (ks_owner)
        ks_gl_close();
    ks_owner = 0;
}

void ks_detach(void) {
    if (ks_owner == 2)
        ks_vk_detach();
    else if (ks_owner)
        ks_gl_detach();
}

int ks_set_window(void *window) {
    return ks_owner == 2 ? ks_vk_set_window(window) : ks_owner ? ks_gl_set_window(window)
                                                               : 0;
}

int ks_resize(int width, int height) {
    return ks_owner == 2 ? ks_vk_resize(width, height) : ks_owner ? ks_gl_resize(width, height)
                                                                  : 0;
}

int ks_present(void) {
    return ks_owner == 2 ? ks_vk_present() : ks_owner ? ks_gl_present()
                                                      : 0;
}

void ks_capture(void) {
    if (ks_owner == 2)
        ks_vk_capture();
    else if (ks_owner)
        ks_gl_capture();
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    return ks_owner == 2 ? ks_vk_pixel(x, y, rgba) : ks_owner ? ks_gl_pixel(x, y, rgba)
                                                              : 0;
}

int ks_capture_write(const char *path) {
    return ks_owner == 2 ? ks_vk_capture_write(path) : ks_owner ? ks_gl_capture_write(path)
                                                                : 0;
}

const char *ks_error(void) {
    return (ks_owner ? ks_owner : kg_current_backend()) == 2 ? ks_vk_error() : ks_gl_error();
}
