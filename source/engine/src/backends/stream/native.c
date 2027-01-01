#ifndef KS_LEGACY
#define KS_LEGACY 0
#endif
#ifdef __EMSCRIPTEN__
#include "context_web.h"
#elif defined(__ANDROID__)
#include "context_android.h"
#elif defined(_WIN32)
#include "context_windows.h"
#else
/* Linux EGL owns context/swap only. Resource/command execution lives in gfx. */
#include "native.h"
#include "../../internal/gfx/native.h"
#include <EGL/egl.h>
#include "window_depth_config.h"
#include <GLES3/gl3.h>
#include <X11/Xlib.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>

static struct {
    EGLDisplay display;
    EGLContext context;
    EGLSurface surface;
    uint8_t *pixels;
    int width, height, captured_w, captured_h, capture;
    char error[256];
} ks;

static int ks_fail(const char *message) {
    snprintf(ks.error, sizeof ks.error, "%s (EGL 0x%x)", message, eglGetError());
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
    if (ks.display != EGL_NO_DISPLAY) {
        eglMakeCurrent(ks.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (ks.context != EGL_NO_CONTEXT)
            eglDestroyContext(ks.display, ks.context);
        if (ks.surface != EGL_NO_SURFACE)
            eglDestroySurface(ks.display, ks.surface);
        eglTerminate(ks.display);
    }
    free(ks.pixels);
    memset(&ks, 0, sizeof ks);
}

int ks_open(void *window, void *display, int gles, int vsync, int w, int h) {
    if (ks.context)
        return ks_fail("context already open");
    ks.display = eglGetDisplay((EGLNativeDisplayType)display);
    if (ks.display == EGL_NO_DISPLAY || !eglInitialize(ks.display, NULL, NULL))
        goto fail;
    if (!eglBindAPI(gles ? EGL_OPENGL_ES_API : EGL_OPENGL_API))
        goto fail;
    XWindowAttributes wa;
    if (!XGetWindowAttributes((Display *)display, (Window)(uintptr_t)window, &wa))
        goto fail;
    EGLint renderable = gles ? (KS_LEGACY ? EGL_OPENGL_ES2_BIT : EGL_OPENGL_ES3_BIT) : EGL_OPENGL_BIT;
    EGLConfig config = ks_window_depth_config(ks.display, EGL_WINDOW_BIT, renderable, (EGLint)XVisualIDFromVisual(wa.visual), 0);
    if (!config)
        goto fail;
    ks.surface = eglCreateWindowSurface(ks.display, config, (EGLNativeWindowType)(uintptr_t)window, NULL);
    EGLint desktop[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 3, EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT, EGL_NONE};
    EGLint legacy[] = {EGL_CONTEXT_MAJOR_VERSION, 2, EGL_CONTEXT_MINOR_VERSION, 1, EGL_NONE};
    EGLint es[] = {EGL_CONTEXT_CLIENT_VERSION, KS_LEGACY ? 2 : 3, EGL_NONE};
    ks.context = eglCreateContext(ks.display, config, EGL_NO_CONTEXT, gles ? es : KS_LEGACY ? legacy
                                                                                            : desktop);
    if (ks.surface == EGL_NO_SURFACE || ks.context == EGL_NO_CONTEXT || !eglMakeCurrent(ks.display, ks.surface, ks.surface, ks.context))
        goto fail;
    kg_set_gl_loader((kg_proc_loader)eglGetProcAddress);
    if (!eglSwapInterval(ks.display, vsync ? 1 : 0) || !ks_resize(w, h))
        goto fail;
    return 1;
fail:
    ks_fail("could not create EGL context");
    char error[256];
    memcpy(error, ks.error, sizeof error);
    ks_close();
    memcpy(ks.error, error, sizeof error);
    return 0;
}

void ks_detach(void) {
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
    if (ks.capture) {
        glReadPixels(0, 0, ks.width, ks.height, GL_RGBA, GL_UNSIGNED_BYTE, ks.pixels);
        if (glGetError() != GL_NO_ERROR)
            return ks_fail("readback failed");
        ks.captured_w = ks.width;
        ks.captured_h = ks.height;
        ks.capture = 0;
    }
    return eglSwapBuffers(ks.display, ks.surface) ? 1 : ks_fail("swap failed");
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    if (!rgba || x < 0 || y < 0 || x >= ks.captured_w || y >= ks.captured_h)
        return 0;
    memcpy(rgba, ks.pixels + ((size_t)(ks.captured_h - 1 - y) * ks.captured_w + x) * 4, 4);
    return 1;
}

int ks_capture_write(const char *path) {
    if (!path || !ks.captured_w || !ks.captured_h)
        return 0;
    FILE *f = fopen(path, "wb");
    if (!f)
        return 0;
    int ok = fprintf(f, "P6\n%d %d\n255\n", ks.captured_w, ks.captured_h) > 0;
    for (int y = ks.captured_h - 1; y >= 0 && ok; y--)
        for (int x = 0; x < ks.captured_w; x++)
            if (fwrite(ks.pixels + ((size_t)y * ks.captured_w + x) * 4, 1, 3, f) != 3) {
                ok = 0;
                break;
            }
    return fclose(f) == 0 && ok;
}

#endif
