#ifndef KENGINE_RENDERER_SELECTION_H
#define KENGINE_RENDERER_SELECTION_H
/* Names: gl/gl2 or gles/gles2 (build family), vulkan, d3d11, d3d12;
 * browser builds also accept webgl2/webgl1 for the GLES family.
 * A chain is copied, advances only forward, and survives device/context close.
 * Configure or advance only after every device has closed. */
int kg_set_backend_chain(const char *csv);
int kg_can_next_backend(void);
int kg_next_backend(void);
/* Exact IDs: modern GL/GLES 1, Vulkan 2, D3D11 4, D3D12 6, legacy GL/GLES 7. */
int kg_current_backend(void);
/* Compatibility presets: 0 platform default, 1 GL family, 2 Vulkan, 4/6 D3D. */
int kg_select_renderer(int choice);
/* Legacy GL retains the original family ID 1. */
int kg_backend(void);
/* Compatibility callback registration; device open no longer invokes it. */
void kg_gl_fallback(int (*prepare)(void));
int kg_legacy_gl(void);
int kg_can_legacy_gl(void);
/* Compatibility helper: advance to a later legacy GL step, without rewinding. */
int kg_use_legacy_gl(void);
#endif
