/* Context ownership only; the same GLES executor records and submits all draws. */
#include "native.h"
#include "../../internal/gfx/native.h"
#include "../../../platform/window/window.h"
#include <emscripten/html5.h>
#include <GLES3/gl3.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>

static struct {
    EMSCRIPTEN_WEBGL_CONTEXT_HANDLE context;
    uint8_t *pixels;
    int width, height, captured_w, captured_h, capture;
    char error[256];
} ks;

static int ks_web_version;

static int ks_fail(const char *message) {
    snprintf(ks.error, sizeof ks.error, "%s", message);
    return 0;
}

const char *ks_error(void) {
    return ks.error;
}

int ks_resize(int w, int h) {
    if (w <= 0 || h <= 0 || (uint64_t)w * h > SIZE_MAX / 4 || (uint64_t)w * h > INT_MAX)
        return ks_fail("invalid capture dimensions");
    if (w == ks.width && h == ks.height)
        return 1;
    if (ks.pixels) {
        uint8_t *p = realloc(ks.pixels, (size_t)w * h * 4);
        if (!p)
            return ks_fail("capture storage allocation failed");
        ks.pixels = p;
    }
    ks.width = w;
    ks.height = h;
    ks.captured_w = ks.captured_h = 0;
    return 1;
}

void ks_close(void) {
    if (ks.context > 0)
        emscripten_webgl_destroy_context(ks.context);
    free(ks.pixels);
    memset(&ks, 0, sizeof ks);
}

int ks_open(void *window, void *display, int gles, int vsync, int w, int h) {
    (void)window;
    (void)display;
    (void)gles;
    (void)vsync;
    if (ks.context)
        return ks_fail("context already open");
    if (KS_LEGACY && ks_web_version == 2) {
        if (!wnd_recreate_canvas())
            return ks_fail("could not replace WebGL2 canvas");
        ks_web_version = 0;
    }
    EmscriptenWebGLContextAttributes a;
    emscripten_webgl_init_context_attributes(&a);
    a.majorVersion = KS_LEGACY ? 1 : 2;
    a.minorVersion = 0;
    a.alpha = false;
    a.depth = true;
    a.stencil = false;
    a.antialias = false;
    a.preserveDrawingBuffer = false;
    ks.context = emscripten_webgl_create_context("#canvas", &a);
    if (ks.context > 0)
        ks_web_version = a.majorVersion;
    if (ks.context <= 0 || emscripten_webgl_make_context_current(ks.context) != EMSCRIPTEN_RESULT_SUCCESS) {
        ks_close();
        return ks_fail("requested WebGL context unavailable");
    }
    if (!ks_resize(w, h)) {
        ks_close();
        return ks_fail("capture allocation failed");
    }
    return 1;
}

void ks_detach(void) {
}

int ks_context_lost(void) {
    return ks.context > 0 && emscripten_is_webgl_context_lost(ks.context);
}

int ks_set_window(void *window) {
    (void)window;
    return 1;
}

void ks_capture(void) {
    if (!ks.pixels) {
        ks.pixels = malloc((size_t)ks.width * ks.height * 4);
        if (!ks.pixels) {
            ks_fail("capture storage allocation failed");
            return;
        }
    }
    ks.capture = 1;
}

int ks_present(void) {
    if (emscripten_is_webgl_context_lost(ks.context))
        return ks_fail("WebGL context lost");
    if (ks.capture) {
        glReadPixels(0, 0, ks.width, ks.height, GL_RGBA, GL_UNSIGNED_BYTE, ks.pixels);
        if (glGetError() != GL_NO_ERROR)
            return ks_fail("readback failed");
        ks.captured_w = ks.width;
        ks.captured_h = ks.height;
        ks.capture = 0;
    }
    return 1;
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    if (!rgba || x < 0 || y < 0 || x >= ks.captured_w || y >= ks.captured_h)
        return 0;
    memcpy(rgba, ks.pixels + ((size_t)(ks.captured_h - 1 - y) * ks.captured_w + x) * 4, 4);
    return 1;
}

int ks_capture_write(const char *path) {
    if (!path || !ks.captured_w)
        return 0;
    FILE *f = fopen(path, "wb");
    if (!f)
        return 0;
    fprintf(f, "P6\n%d %d\n255\n", ks.captured_w, ks.captured_h);
    int ok = !ferror(f);
    for (int y = ks.captured_h - 1; y >= 0 && ok; --y)
        for (int x = 0; x < ks.captured_w && ok; ++x)
            ok = fwrite(ks.pixels + ((size_t)y * ks.captured_w + x) * 4, 1, 3, f) == 3;
    return fclose(f) == 0 && ok;
}
