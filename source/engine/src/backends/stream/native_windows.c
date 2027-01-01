/* A context/surface belongs to the backend that opened it, even if selection
 * changes after a failed attempt. WGL must close before the next chain step. */
#include "native_windows.h"
#include "../../internal/gfx/selection.h"
#include "../../internal/gfx/dispatch_api.h"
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

static struct {
    kg_handle device;
    void *window;
    int owner, width, height, vsync;
} ks_windows;

#define KS_D3D_CALL(name, args) (ks_windows.owner == 6 ? kg_d3d12_##name args : kg_d3d11_##name args)

int ks_open(void *window, void *display, int gles, int vsync, int width, int height) {
    if (ks_windows.owner || !window || width <= 0 || height <= 0)
        return 0;
    ks_windows.window = window;
    ks_windows.width = width;
    ks_windows.height = height;
    ks_windows.vsync = vsync;
    ks_windows.owner = kg_backend();
    if (ks_windows.owner == 1)
        return ks_gl_open(window, display, gles, vsync, width, height);
    if (ks_windows.owner == 4 || ks_windows.owner == 6)
        return 1;
    ks_windows.owner = 0;
    return 0;
}

int ks_attach(uint64_t device) {
    if (ks_windows.owner == 1)
        return 1;
    if (ks_windows.owner != 4 && ks_windows.owner != 6)
        return 0;
    ks_windows.device = device;
    return KS_D3D_CALL(native_configure, (device, ks_windows.window, ks_windows.width, ks_windows.height, ks_windows.vsync));
}

void ks_close(void) {
    if (ks_windows.owner == 1)
        ks_gl_close();
    else if (ks_windows.owner == 4 || ks_windows.owner == 6)
        KS_D3D_CALL(native_detach, (ks_windows.device));
    memset(&ks_windows, 0, sizeof ks_windows);
}

void ks_detach(void) {
    if (ks_windows.owner == 1)
        ks_gl_detach();
    else if (ks_windows.owner == 4 || ks_windows.owner == 6) {
        KS_D3D_CALL(native_detach, (ks_windows.device));
        ks_windows.window = NULL;
    }
}

int ks_set_window(void *window) {
    if (ks_windows.owner == 1 && !ks_gl_set_window(window))
        return 0;
    ks_windows.window = window;
    return window != NULL;
}

int ks_resize(int width, int height) {
    if (!ks_windows.window || width <= 0 || height <= 0)
        return 0;
    if (ks_windows.owner == 1) {
        if (!ks_gl_resize(width, height))
            return 0;
    } else if (ks_windows.owner == 4 || ks_windows.owner == 6) {
        if (!KS_D3D_CALL(native_configure, (ks_windows.device, ks_windows.window, width, height, ks_windows.vsync)))
            return 0;
    } else
        return 0;
    ks_windows.width = width;
    ks_windows.height = height;
    return 1;
}

int ks_present(void) {
    return ks_windows.owner == 1 ? ks_gl_present() : ks_windows.owner == 4 || ks_windows.owner == 6;
}

void ks_capture(void) {
    if (ks_windows.owner == 1)
        ks_gl_capture();
    else if (ks_windows.owner == 4 || ks_windows.owner == 6)
        KS_D3D_CALL(native_capture, (ks_windows.device));
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    if (ks_windows.owner == 1)
        return ks_gl_pixel(x, y, rgba);
    return (ks_windows.owner == 4 || ks_windows.owner == 6) ? KS_D3D_CALL(native_pixel, (ks_windows.device, x, y, rgba)) : 0;
}

int ks_capture_write(const char *path) {
    if (ks_windows.owner == 1)
        return ks_gl_capture_write(path);
    return (ks_windows.owner == 4 || ks_windows.owner == 6) ? KS_D3D_CALL(native_capture_write, (ks_windows.device, path)) : 0;
}

const char *ks_error(void) {
    if (ks_windows.owner == 1)
        return ks_gl_error();
    return (ks_windows.owner == 4 || ks_windows.owner == 6) ? KS_D3D_CALL(error, (ks_windows.device)) : "Windows renderer context is not open";
}
