#ifndef KENGINE_BOOTSTRAP_H
#define KENGINE_BOOTSTRAP_H
void ke_run(const void *description);
int ke_local_day_seconds(void);
int ke_take_dev_reload(void);
void ke_notify_update(void);
int ke_add_input_filter(int (*filter)(const void *event));
const char *ke_storage_path(void);
const char *ke_page_origin(void);
int ke_flush_storage(void);
void ke_idle_wait(int milliseconds);
float ke_ui_scale(void);
/* Physical window pixels: T,R,B,L, corner radius, cutout count, mobile,
 * horizontal physical pixels/mm, followed by four {x,y,width,height} cutout rectangles.
 * Android appends the keyboard-time top obstruction as the 25th value. */
void ke_screen_edges(float *out);
void ke_report_error(const char *message);
void ke_first_frame(void);
void ke_report_fully_drawn(void);
void ke_startup_stage(const char *message);
void ke_open_document(void);
void ke_open_attachment(void);
void ke_set_save_name(const char *name);
const char *ke_saved_name(void);
void ke_save_document(void);
int ke_state_storage_ready(void);
void ke_flush_state_storage(void);
int ke_flush_state_storage_ticket(void);
int ke_state_storage_status(int ticket);
int ke_take_state_storage_result(void);
int ke_export_document(int format);
int ke_take_export_result(void);
int ke_export_folder(const char *source, const char *name);
/* Android SAF result:0 pending,1 complete,-1 cancelled,-2 failed. */
int ke_take_folder_export_result(void);
void ke_edit_text(void);
/* Native editor snapshot/result. UTF-8, max65536bytes; cancel is not empty text. */
void ke_edit_value(const char *value, const char *caption, int flags, int limit, int request);
const char *ke_take_edit_value(int *request, int *accepted);
int ke_pending_events(void);
#ifdef __ANDROID__
int ke_has_packed_library(const char *name);
const char *ke_native_library_dir(void);
void ke_enable_android_back(void);
int ke_take_android_back(void);
int ke_copy_android_keyboard_report(void);
void ke_android_window_palette(unsigned background, unsigned navigation);
#endif
/* Linux: low three button bits + bit 3 window focus; -1 if unavailable. */
int ke_pointer_state(float *x, float *y);
int ke_take_save_result(void);
const char *ke_take_open(void);
const char *ke_take_text(void);

int ke_allocation_probe(int begin);
#endif
