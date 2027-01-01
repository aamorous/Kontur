/* Shared validated recorder for Metal, D3D11 and WebGPU. Include once per executor. */
struct kg_device;
struct kg_resource;
static int kp_poll(struct kg_device *d);
static void kp_delete(struct kg_device *d, unsigned kind, struct kg_resource *r);
/* Portable render pipelines currently specialize their depth attachment as D16. */
#define KG_DEPTH16_TARGETS_ONLY 1
#define KG_EXTERNAL_POLL kp_poll
#define KG_EXTERNAL_DESTROY kp_delete
#define KG_GLES 0
#define KG_NOOP 1
#define KG_GENERATION_SEED KG_PORTABLE_GENERATION_SEED
#define kg_proc kg_cpu_proc
#define kg_set_gl_loader kg_cpu_set_gl_loader
#define kg_open kg_cpu_open
#define kg_get_caps kg_cpu_get_caps
#define kg_close kg_cpu_close
#define kg_error kg_cpu_error
#define kg_get_stats kg_cpu_get_stats
#define kg_set_profiling kg_cpu_set_profiling
#define kg_buffer kg_cpu_buffer
#define kg_dynamic_buffer kg_cpu_dynamic_buffer
#define kg_write_buffer kg_cpu_write_buffer
#define kg_texture kg_cpu_texture
#define kg_compressed_texture kg_cpu_compressed_texture
#define kg_sampler kg_cpu_sampler
#define kg_pipeline kg_cpu_pipeline
#define kg_target kg_cpu_target
#define kg_destroy kg_cpu_destroy
#define kg_begin_frame kg_cpu_begin_frame
#define kg_upload kg_cpu_upload
#define kg_begin_pass kg_cpu_begin_pass
#define kg_draw_command kg_cpu_draw_command
#define kg_end_pass kg_cpu_end_pass
#define kg_submit kg_cpu_submit
#define kg_cancel_frame kg_cpu_cancel_frame
#include "implementation.h"
#undef kg_proc
#undef kg_set_gl_loader
#undef kg_open
#undef kg_get_caps
#undef kg_close
#undef kg_error
#undef kg_get_stats
#undef kg_set_profiling
#undef kg_buffer
#undef kg_dynamic_buffer
#undef kg_write_buffer
#undef kg_texture
#undef kg_compressed_texture
#undef kg_sampler
#undef kg_pipeline
#undef kg_target
#undef kg_destroy
#undef kg_begin_frame
#undef kg_upload
#undef kg_begin_pass
#undef kg_draw_command
#undef kg_end_pass
#undef kg_submit
#undef kg_cancel_frame
