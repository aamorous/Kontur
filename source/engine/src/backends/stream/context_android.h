#ifndef KS_LEGACY
#define KS_LEGACY 0
#endif
/* Keep the GLES context/resources when Android replaces only the native surface. */
#include "native.h"
#include "../../internal/gfx/native.h"
#include <android/native_window.h>
#include <EGL/egl.h>
#include "window_depth_config.h"
#include <GLES3/gl3.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>

static struct {
    EGLDisplay display;
    EGLContext context;
    EGLSurface surface, parking;
    EGLConfig config;
    ANativeWindow *window;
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

void ks_detach(void) {
    if (ks.display != EGL_NO_DISPLAY) {
        if (ks.context != EGL_NO_CONTEXT && ks.parking != EGL_NO_SURFACE)
            eglMakeCurrent(ks.display, ks.parking, ks.parking, ks.context);
        else
            eglMakeCurrent(ks.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (ks.surface != EGL_NO_SURFACE)
            eglDestroySurface(ks.display, ks.surface);
    }
    ks.surface = EGL_NO_SURFACE;
    ks.window = NULL;
}

void ks_close(void) {
    ks_detach();
    if (ks.display != EGL_NO_DISPLAY) {
        eglMakeCurrent(ks.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (ks.parking != EGL_NO_SURFACE)
            eglDestroySurface(ks.display, ks.parking);
        if (ks.context != EGL_NO_CONTEXT)
            eglDestroyContext(ks.display, ks.context);
        eglTerminate(ks.display);
    }
    free(ks.pixels);
    memset(&ks, 0, sizeof ks);
}

int ks_set_window(void *window) {
    if (ks.window == window && ks.surface != EGL_NO_SURFACE)
        return 1;
    ks_detach();
    if (!window)
        return ks_fail("native surface unavailable");
    EGLint visual;
    if (!eglGetConfigAttrib(ks.display, ks.config, EGL_NATIVE_VISUAL_ID, &visual))
        return ks_fail("native format unavailable");
    if (ANativeWindow_setBuffersGeometry(window, 0, 0, visual) != 0)
        return ks_fail("native format rejected");
    ks.surface = eglCreateWindowSurface(ks.display, ks.config, window, NULL);
    if (ks.surface == EGL_NO_SURFACE || !eglMakeCurrent(ks.display, ks.surface, ks.surface, ks.context))
        return ks_fail("surface attachment failed");
    ks.window = window;
    return 1;
}

int ks_open(void *window, void *display, int gles, int vsync, int w, int h) {
    (void)display;
    (void)gles;
    if (ks.context)
        return ks_fail("context already open");
    ks.display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    EGLint context[] = {EGL_CONTEXT_CLIENT_VERSION, KS_LEGACY ? 2 : 3, EGL_NONE};
    if (ks.display == EGL_NO_DISPLAY || !eglInitialize(ks.display, NULL, NULL) || !eglBindAPI(EGL_OPENGL_ES_API))
        goto fail;
    /* An RGBA NativeActivity window must keep alpha through EGL and composition. */
    EGLint alpha = window && ANativeWindow_getFormat(window) == WINDOW_FORMAT_RGBA_8888 ? 8 : 0;
    ks.config = ks_window_depth_config(ks.display, EGL_WINDOW_BIT | EGL_PBUFFER_BIT,
                                       KS_LEGACY ? EGL_OPENGL_ES2_BIT : EGL_OPENGL_ES3_BIT, -1, alpha);
    if (!ks.config)
        goto fail;
    ks.context = eglCreateContext(ks.display, ks.config, EGL_NO_CONTEXT, context);
    EGLint parking[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
    ks.parking = eglCreatePbufferSurface(ks.display, ks.config, parking);
    if (ks.context == EGL_NO_CONTEXT || ks.parking == EGL_NO_SURFACE || !ks_set_window(window))
        goto fail;
    kg_set_gl_loader((kg_proc_loader)eglGetProcAddress);
    if (!eglSwapInterval(ks.display, vsync ? 1 : 0) || !ks_resize(w, h))
        goto fail;
    return 1;
fail: {
    ks_fail(KS_LEGACY ? "could not create GLES 2 context" : "could not create GLES 3 context");
    char error[256];
    memcpy(error, ks.error, sizeof error);
    ks_close();
    memcpy(ks.error, error, sizeof error);
    return 0;
}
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
    /* Android can take the surface away (rotation, pause, relayout). Losing it
       is not an error: skip this frame and rebuild the surface from the window. */
    if (ks.surface == EGL_NO_SURFACE) {
        if (ks.window) {
            void *window = ks.window;
            ks.window = NULL;
            ks_set_window(window);
        }
        return 1;
    }
    if (eglSwapBuffers(ks.display, ks.surface))
        return 1;
    EGLint error = eglGetError();
    if (error == EGL_BAD_SURFACE || error == EGL_BAD_NATIVE_WINDOW || error == EGL_BAD_CURRENT_SURFACE) {
        void *window = ks.window;
        ks_detach();
        if (window)
            ks_set_window(window);
        return 1;
    }
    snprintf(ks.error, sizeof ks.error, "swap failed (EGL 0x%x)", error);
    return 0;
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    if (!rgba || x < 0 || y < 0 || x >= ks.captured_w || y >= ks.captured_h)
        return 0;
    memcpy(rgba, ks.pixels + ((size_t)(ks.captured_h - 1 - y) * ks.captured_w + x) * 4, 4);
    return 1;
}

int ks_capture_write(const char *path) {
    (void)path;
    return 0;
}
