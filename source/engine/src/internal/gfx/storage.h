#ifndef KENGINE_GL_STORAGE_H
#define KENGINE_GL_STORAGE_H
#include "native.h"
/* Optional EGL preparation. Zero handle and ready=1 requests normal synchronous allocation. */
kg_handle kg_gl_prepare_storage(kg_handle device, kg_handle previous, uint32_t width, uint32_t height, uint32_t mipmaps, int *ready);
#endif
