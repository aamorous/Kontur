/* Win32 owns WGL context/presentation only; gfx owns rendering resources.
 * Pixel formats are immutable per HWND: reuse an existing compatible format
 * when a failed modern attempt is followed by a GL2 context on the same window. */
#include "native.h"
#include "../../internal/gfx/native.h"
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN 1
#endif
#include <windows.h>
#include <GL/gl.h>
#include <GL/wglext.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>

static struct {
    HWND window;
    HDC dc;
    HGLRC context;
    uint8_t *pixels;
    int width, height, captured_w, captured_h, capture;
    char error[256];
} ks_wgl;

static int ks_wgl_fail(const char *message) {
    snprintf(ks_wgl.error, sizeof ks_wgl.error, "%s (WGL 0x%lx)", message, (unsigned long)GetLastError());
    return 0;
}

const char *ks_error(void) {
    return ks_wgl.error;
}

static kg_proc ks_wgl_proc(const char *name) {
    union {
        PROC win;
        kg_proc generic;
    } result;

    result.win = wglGetProcAddress(name);
    /* Broken/legacy ICDs may return any of these instead of NULL. */
    if (!result.win || result.win == (PROC)(uintptr_t)1 || result.win == (PROC)(uintptr_t)2 ||
        result.win == (PROC)(uintptr_t)3 || result.win == (PROC)(intptr_t)-1)
        result.win = GetProcAddress(GetModuleHandleW(L"opengl32.dll"), name);
    return result.generic;
}

static int ks_wgl_pixel_format(HDC dc) {
    PIXELFORMATDESCRIPTOR desc = {0};
    desc.nSize = sizeof desc;
    desc.nVersion = 1;
    desc.dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER;
    desc.iPixelType = PFD_TYPE_RGBA;
    desc.cColorBits = 24;
    desc.cAlphaBits = 8;
    desc.cDepthBits = 16;
    desc.iLayerType = PFD_MAIN_PLANE;
    int format = GetPixelFormat(dc);
    if (!format) {
        format = ChoosePixelFormat(dc, &desc);
        if (!format || !SetPixelFormat(dc, format, &desc))
            return ks_wgl_fail("could not set OpenGL pixel format");
    }
    PIXELFORMATDESCRIPTOR actual = {0};
    if (!DescribePixelFormat(dc, format, sizeof actual, &actual) || actual.iPixelType != PFD_TYPE_RGBA ||
        (actual.dwFlags & desc.dwFlags) != desc.dwFlags || actual.cColorBits < 24 || actual.cDepthBits < 16)
        return ks_wgl_fail("incompatible existing OpenGL pixel format");
    return 1;
}

int ks_resize(int w, int h) {
    if (w <= 0 || h <= 0 || (uint64_t)w * h > SIZE_MAX / 4 || (uint64_t)w * h > INT_MAX)
        return ks_wgl_fail("invalid capture dimensions");
    if (w == ks_wgl.width && h == ks_wgl.height)
        return 1;
    if (ks_wgl.pixels) {
        uint8_t *pixels = realloc(ks_wgl.pixels, (size_t)w * h * 4);
        if (!pixels)
            return ks_wgl_fail("capture storage allocation failed");
        ks_wgl.pixels = pixels;
    }
    ks_wgl.width = w;
    ks_wgl.height = h;
    ks_wgl.captured_w = ks_wgl.captured_h = 0;
    return 1;
}

void ks_close(void) {
    if (ks_wgl.context) {
        if (wglGetCurrentContext() == ks_wgl.context)
            wglMakeCurrent(NULL, NULL);
        wglDeleteContext(ks_wgl.context);
    }
    if (ks_wgl.dc)
        ReleaseDC(ks_wgl.window, ks_wgl.dc);
    free(ks_wgl.pixels);
    memset(&ks_wgl, 0, sizeof ks_wgl);
}

int ks_open(void *window, void *display, int gles, int vsync, int width, int height) {
    (void)display;
    if (ks_wgl.context)
        return ks_wgl_fail("context already open");
    if (!window || gles)
        return ks_wgl_fail("WGL requires a Win32 window and desktop OpenGL");
    ks_wgl.window = (HWND)window;
    ks_wgl.dc = GetDC(ks_wgl.window);
    if (!ks_wgl.dc) {
        ks_wgl_fail("could not acquire WGL window DC");
        goto fail;
    }
    if (!ks_wgl_pixel_format(ks_wgl.dc))
        goto fail;
    ks_wgl.context = wglCreateContext(ks_wgl.dc);
    if (!ks_wgl.context || !wglMakeCurrent(ks_wgl.dc, ks_wgl.context)) {
        ks_wgl_fail("could not create bootstrap WGL context");
        goto fail;
    }
    PFNWGLCREATECONTEXTATTRIBSARBPROC create = (PFNWGLCREATECONTEXTATTRIBSARBPROC)ks_wgl_proc("wglCreateContextAttribsARB");
    if (create) {
        const int modern[] = {WGL_CONTEXT_MAJOR_VERSION_ARB, 3, WGL_CONTEXT_MINOR_VERSION_ARB, 3,
                              WGL_CONTEXT_PROFILE_MASK_ARB, WGL_CONTEXT_CORE_PROFILE_BIT_ARB, 0};
        const int legacy[] = {WGL_CONTEXT_MAJOR_VERSION_ARB, 2, WGL_CONTEXT_MINOR_VERSION_ARB, 1, 0};
        HGLRC context = create(ks_wgl.dc, NULL, KS_LEGACY ? legacy : modern);
        if (!context) {
            ks_wgl_fail(KS_LEGACY ? "could not create OpenGL 2.1 context" : "could not create OpenGL 3.3 context");
            goto fail;
        }
        if (!wglMakeCurrent(ks_wgl.dc, context)) {
            wglDeleteContext(context);
            ks_wgl_fail("could not activate WGL context");
            goto fail;
        }
        wglDeleteContext(ks_wgl.context);
        ks_wgl.context = context;
    } else if (!KS_LEGACY) {
        ks_wgl_fail("WGL_ARB_create_context unavailable for OpenGL 3.3");
        goto fail;
    }
    const char *version = (const char *)glGetString(GL_VERSION);
    int major = 0, minor = 0;
    if (!version || sscanf(version, "%d.%d", &major, &minor) != 2 ||
        (KS_LEGACY ? major < 2 || (major == 2 && minor < 1) : major < 3 || (major == 3 && minor < 3))) {
        ks_wgl_fail("OpenGL context version is below the requested minimum");
        goto fail;
    }
    kg_set_gl_loader(ks_wgl_proc);
    PFNWGLSWAPINTERVALEXTPROC swap_interval = (PFNWGLSWAPINTERVALEXTPROC)ks_wgl_proc("wglSwapIntervalEXT");
    if (swap_interval && !swap_interval(vsync ? 1 : 0)) {
        ks_wgl_fail("could not set WGL swap interval");
        goto fail;
    }
    if (!ks_resize(width, height))
        goto fail;
    return 1;
fail:;
    char error[256];
    memcpy(error, ks_wgl.error, sizeof error);
    ks_close();
    memcpy(ks_wgl.error, error, sizeof error);
    return 0;
}

/* Keep the context current until gfx.close has deleted its GPU resources. */
void ks_detach(void) {
}

int ks_set_window(void *window) {
    if (!window || !ks_wgl.context)
        return ks_wgl_fail("WGL context/window unavailable");
    if (ks_wgl.window == (HWND)window)
        return 1;
    HDC dc = GetDC((HWND)window);
    if (!dc)
        return ks_wgl_fail("could not acquire WGL window DC");
    if (!ks_wgl_pixel_format(dc) || !wglMakeCurrent(dc, ks_wgl.context)) {
        ReleaseDC((HWND)window, dc);
        return ks_wgl_fail("could not attach WGL context to window");
    }
    ReleaseDC(ks_wgl.window, ks_wgl.dc);
    ks_wgl.window = (HWND)window;
    ks_wgl.dc = dc;
    ks_wgl.captured_w = ks_wgl.captured_h = 0;
    return 1;
}

void ks_capture(void) {
    if (!ks_wgl.pixels) {
        ks_wgl.pixels = malloc((size_t)ks_wgl.width * ks_wgl.height * 4);
        if (!ks_wgl.pixels) {
            ks_wgl_fail("capture storage allocation failed");
            return;
        }
    }
    ks_wgl.capture = 1;
}

int ks_present(void) {
    if (ks_wgl.capture) {
        glReadPixels(0, 0, ks_wgl.width, ks_wgl.height, GL_RGBA, GL_UNSIGNED_BYTE, ks_wgl.pixels);
        if (glGetError() != GL_NO_ERROR)
            return ks_wgl_fail("readback failed");
        ks_wgl.captured_w = ks_wgl.width;
        ks_wgl.captured_h = ks_wgl.height;
        ks_wgl.capture = 0;
    }
    return SwapBuffers(ks_wgl.dc) ? 1 : ks_wgl_fail("swap failed");
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    if (!rgba || x < 0 || y < 0 || x >= ks_wgl.captured_w || y >= ks_wgl.captured_h)
        return 0;
    memcpy(rgba, ks_wgl.pixels + ((size_t)(ks_wgl.captured_h - 1 - y) * ks_wgl.captured_w + x) * 4, 4);
    return 1;
}

int ks_capture_write(const char *path) {
    if (!path || !ks_wgl.captured_w || !ks_wgl.captured_h)
        return 0;
    FILE *file = fopen(path, "wb");
    if (!file)
        return 0;
    int ok = fprintf(file, "P6\n%d %d\n255\n", ks_wgl.captured_w, ks_wgl.captured_h) > 0;
    for (int y = ks_wgl.captured_h - 1; y >= 0 && ok; y--)
        for (int x = 0; x < ks_wgl.captured_w; x++)
            if (fwrite(ks_wgl.pixels + ((size_t)y * ks_wgl.captured_w + x) * 4, 1, 3, file) != 3) {
                ok = 0;
                break;
            }
    return fclose(file) == 0 && ok;
}
