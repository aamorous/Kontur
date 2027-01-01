#ifndef KD_DEVICE_NATIVE_H
#define KD_DEVICE_NATIVE_H

typedef struct kd_info {
    unsigned char model[128], language[32];
    float values[11], battery;
    int charging, battery_known, online, mobile;
} kd_info;

void kd_query(kd_info *out);
int kd_motion(int on);
int kd_motion_read(float *out);
int kd_vibrate(int milliseconds);
int kd_notify_allowed(void);
void kd_notify_ask(void);
int kd_notify(int id, const unsigned char *title, int title_len, const unsigned char *text, int text_len, float seconds);
void kd_notify_cancel(int id);
#endif
