/* Private symbol namespace for a combined native build. */
#define kg_set_gl_loader kg_d3d12_set_gl_loader
#define kg_open kg_d3d12_open
#define kg_get_caps kg_d3d12_get_caps
#define kg_close kg_d3d12_close
#define kg_error kg_d3d12_error
#define kg_get_stats kg_d3d12_get_stats
#define kg_set_profiling kg_d3d12_set_profiling
#define kg_buffer kg_d3d12_buffer
#define kg_dynamic_buffer kg_d3d12_dynamic_buffer
#define kg_write_buffer kg_d3d12_write_buffer
#define kg_texture kg_d3d12_texture
#define kg_texture_chunk kg_d3d12_texture_chunk
#define kg_compressed_texture kg_d3d12_compressed_texture
#define kg_sampler kg_d3d12_sampler
#define kg_pipeline kg_d3d12_pipeline
#define kg_target kg_d3d12_target
#define kg_destroy kg_d3d12_destroy
#define kg_begin_frame kg_d3d12_begin_frame
#define kg_upload kg_d3d12_upload
#define kg_begin_pass kg_d3d12_begin_pass
#define kg_draw_command kg_d3d12_draw_command
#define kg_end_pass kg_d3d12_end_pass
#define kg_submit kg_d3d12_submit
#define kg_cancel_frame kg_d3d12_cancel_frame

/* Native surfaces belong to the same executor namespace. */
#define kg_native_configure kg_d3d12_native_configure
#define kg_native_detach kg_d3d12_native_detach
#define kg_native_capture kg_d3d12_native_capture
#define kg_native_pixel kg_d3d12_native_pixel
#define kg_native_capture_write kg_d3d12_native_capture_write
