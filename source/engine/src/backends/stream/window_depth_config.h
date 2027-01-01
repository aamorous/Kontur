#ifndef KS_WINDOW_DEPTH_CONFIG_H
#define KS_WINDOW_DEPTH_CONFIG_H

#include <EGL/egl.h>
#include <stdlib.h>

/* The X window already has a visual. Android chooses its window format from
   the config after this call and therefore passes a negative visual ID. */
static EGLConfig ks_window_depth_config(EGLDisplay display, EGLint surfaces, EGLint renderable, EGLint visual, EGLint alpha) {
    const EGLint depths[] = {24, 16};
    for (size_t i = 0; i < sizeof depths / sizeof depths[0]; ++i) {
        EGLint attrs[] = {EGL_SURFACE_TYPE, surfaces, EGL_RENDERABLE_TYPE, renderable, EGL_RED_SIZE, 8,
                          EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, alpha,
                          EGL_DEPTH_SIZE, depths[i], EGL_NONE};
        EGLint count = 0;
        if (visual < 0) {
            EGLConfig first;
            if (eglChooseConfig(display, attrs, &first, 1, &count) && count)
                return first;
            continue;
        }
        if (!eglChooseConfig(display, attrs, NULL, 0, &count) || count <= 0)
            continue;
        EGLConfig *configs = calloc((size_t)count, sizeof *configs);
        if (!configs)
            return NULL;
        EGLConfig chosen = NULL;
        if (eglChooseConfig(display, attrs, configs, count, &count)) {
            for (EGLint n = 0; n < count; ++n) {
                EGLint id;
                if (eglGetConfigAttrib(display, configs[n], EGL_NATIVE_VISUAL_ID, &id) && id == visual) {
                    chosen = configs[n];
                    break;
                }
            }
        }
        free(configs);
        if (chosen)
            return chosen;
    }
    return NULL;
}

#endif
