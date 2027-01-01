/* Private symbol namespace for a combined native build. */
#define kg_set_gl_loader kg_d3d11_set_gl_loader
#define kg_open kg_d3d11_open
#define kg_get_caps kg_d3d11_get_caps
#define kg_close kg_d3d11_close
#define kg_error kg_d3d11_error
#define kg_get_stats kg_d3d11_get_stats
#define kg_set_profiling kg_d3d11_set_profiling
#define kg_buffer kg_d3d11_buffer
#define kg_dynamic_buffer kg_d3d11_dynamic_buffer
#define kg_write_buffer kg_d3d11_write_buffer
#define kg_texture kg_d3d11_texture
#define kg_texture_chunk kg_d3d11_texture_chunk
#define kg_compressed_texture kg_d3d11_compressed_texture
#define kg_sampler kg_d3d11_sampler
#define kg_pipeline kg_d3d11_pipeline
#define kg_target kg_d3d11_target
#define kg_destroy kg_d3d11_destroy
#define kg_begin_frame kg_d3d11_begin_frame
#define kg_upload kg_d3d11_upload
#define kg_begin_pass kg_d3d11_begin_pass
#define kg_draw_command kg_d3d11_draw_command
#define kg_end_pass kg_d3d11_end_pass
#define kg_submit kg_d3d11_submit
#define kg_cancel_frame kg_d3d11_cancel_frame

/* Native surfaces belong to the same executor namespace. */
#define kg_native_configure kg_d3d11_native_configure
#define kg_native_detach kg_d3d11_native_detach
#define kg_native_capture kg_d3d11_native_capture
#define kg_native_pixel kg_d3d11_native_pixel
#define kg_native_capture_write kg_d3d11_native_capture_write
