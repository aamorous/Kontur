#include "native.c"
#include "../../../platform/apple/system_apple.m"

void kd_query(kd_info *o) {
    kd_defaults(o);
    engine_apple_device((char *)o->language, sizeof(o->language), o->values);
    engine_apple_model((char *)o->model, sizeof(o->model));
    o->battery_known = engine_apple_battery(&o->battery, &o->charging);
    o->online = engine_apple_online();
#if TARGET_OS_IOS
    o->mobile = 1;
#endif
}

int kd_motion(int on) {
    engine_apple_motion(on);
#if TARGET_OS_IOS
    return 1;
#else
    return 0;
#endif
}

int kd_motion_read(float *out) {
    return engine_apple_motion_read(out);
}

int kd_vibrate(int ms) {
    (void)ms;
    return 0;
}

int kd_notify_allowed(void) {
    return engine_apple_notify_allowed();
}

void kd_notify_ask(void) {
    engine_apple_notify_ask();
}

int kd_notify(int id, const unsigned char *title, int nt, const unsigned char *text, int nx, float seconds) {
    return engine_apple_notify(id, (const char *)title, nt, (const char *)text, nx, seconds);
}

void kd_notify_cancel(int id) {
    engine_apple_notify_cancel(id);
}
