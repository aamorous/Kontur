#ifndef KT_TEXT_INPUT_H
#define KT_TEXT_INPUT_H
#include <stdint.h>
uint32_t kt_text_owner(void);
void kt_text_bind(const char *(*read_clipboard)(void), void (*write_clipboard)(const char *), void (*keyboard)(int));
const char *kt_text_clipboard(void);
void kt_text_copy(const char *text);
void kt_text_begin(uint32_t owner);
void kt_text_field(uint32_t owner, int index, float x, float y, float w, float h, float top, float right, float bottom, float left, const unsigned char *value, int length, int capacity, int readonly);
void kt_text_end(uint32_t owner);
void kt_text_focus(uint32_t owner, int index, const unsigned char *value, int length, int caret, int anchor, int limit, int readonly, int multiline, int secret, int auto_indent, int refresh);
int kt_text_poll(uint32_t owner, char *out, int capacity, int *state);
void kt_text_selection(uint32_t owner, int caret, int anchor);
#ifdef __ANDROID__
void kt_text_relay(uint32_t owner, int index, int multiline, int secret);
int kt_text_keyboard_active(uint32_t owner);
#endif
void kt_text_menu(uint32_t owner, float x, float y, float w, float h);
void kt_text_close(uint32_t owner);
int kt_text_cover(uint32_t owner);
void kt_text_destroy(uint32_t owner);
#endif
