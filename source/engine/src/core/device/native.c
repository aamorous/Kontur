#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include "native.h"
#include <string.h>
#include <stdlib.h>
#include <stdio.h>

static void kd_defaults(kd_info *o) {
    memset(o, 0, sizeof(*o));
    const float initial[11] = {-1, 0, 0, -1, -1, 0, -1, -1, -1, 0, 0};
    memcpy(o->values, initial, sizeof(initial));
    o->online = -1;
}
#if defined(__ANDROID__)
#include "../../../platform/android/jni.h"
#include "../../../platform/window/window.h"

static ANativeActivity *kd_activity(void) {
    return (ANativeActivity *)wnd_android_get_native_activity();
}

void kd_query(kd_info *o) {
    kd_defaults(o);
    o->mobile = 1;
    ANativeActivity *a = kd_activity();
    if (!a)
        return;
    engine_android_device(a, (char *)o->language, sizeof(o->language), o->values);
    engine_android_model(a, (char *)o->model, sizeof(o->model));
    o->battery_known = engine_android_battery(a, &o->battery, &o->charging);
    o->online = engine_android_online(a);
}

int kd_motion(int on) {
    engine_android_motion(on);
    return 1;
}

int kd_motion_read(float *out) {
    return engine_android_motion_read(out);
}

int kd_vibrate(int ms) {
    ANativeActivity *a = kd_activity();
    if (!a)
        return 0;
    engine_android_vibrate(a, ms);
    return 1;
}

int kd_notify_allowed(void) {
    ANativeActivity *a = kd_activity();
    return a ? engine_android_notify_allowed(a) : -1;
}

void kd_notify_ask(void) {
    ANativeActivity *a = kd_activity();
    if (a)
        engine_android_notify_ask(a);
}

int kd_notify(int id, const unsigned char *title, int nt, const unsigned char *text, int nx, float seconds) {
    ANativeActivity *a = kd_activity();
    return a ? engine_android_notify(a, id, title, nt, text, nx, seconds) : 0;
}

void kd_notify_cancel(int id) {
    ANativeActivity *a = kd_activity();
    if (a)
        engine_android_notify_cancel(a, id);
}
#elif defined(__EMSCRIPTEN__)
#include "web.c"
#elif defined(__APPLE__)
/* native.m provides this platform's implementation. */
#else
#if defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <dirent.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <sys/sysinfo.h>
#endif

#ifndef _WIN32
static void kd_copy(unsigned char *out, size_t capacity, const char *value) {
    size_t n = 0;
    while (n + 1 < capacity && value[n]) {
        out[n] = (unsigned char)value[n];
        n++;
    }
    out[n] = 0;
}

static int kd_line(const char *path, char *out, size_t capacity) {
    FILE *f = fopen(path, "rb");
    if (!f) {
        out[0] = 0;
        return 0;
    }
    size_t n = fread(out, 1, capacity - 1, f);
    fclose(f);
    while (n && (out[n - 1] == '\n' || out[n - 1] == '\r' || out[n - 1] == ' '))
        n--;
    out[n] = 0;
    return (int)n;
}
#endif
void kd_query(kd_info *o) {
    kd_defaults(o);
#ifdef _WIN32
    wchar_t wide[128];
    int n = GetUserDefaultLocaleName(wide, 128);
    if (n > 0)
        WideCharToMultiByte(CP_UTF8, 0, wide, -1, (char *)o->language, sizeof(o->language), NULL, NULL);
    const wchar_t *names[2] = {L"SystemManufacturer", L"SystemProductName"};
    size_t pos = 0;
    for (int i = 0; i < 2; i++) {
        DWORD size = sizeof(wide);
        if (RegGetValueW(HKEY_LOCAL_MACHINE, L"HARDWARE\\DESCRIPTION\\System\\BIOS", names[i], RRF_RT_REG_SZ, NULL, wide, &size) == ERROR_SUCCESS) {
            char utf8[384];
            int bytes = WideCharToMultiByte(CP_UTF8, 0, wide, -1, utf8, sizeof(utf8), NULL, NULL);
            if (bytes > 1) {
                if (pos && pos < 127)
                    o->model[pos++] = ' ';
                for (int j = 0; j < bytes - 1 && pos < 127; j++)
                    o->model[pos++] = (unsigned char)utf8[j];
            }
        }
    }
    DWORD light = 0, size = sizeof(light);
    if (RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"AppsUseLightTheme", RRF_RT_REG_DWORD, NULL, &light, &size) == ERROR_SUCCESS)
        o->values[0] = light == 0 ? 1.f : 0.f;
    DEVMODEW mode;
    memset(&mode, 0, sizeof(mode));
    mode.dmSize = sizeof(mode);
    if (EnumDisplaySettingsW(NULL, ENUM_CURRENT_SETTINGS, &mode)) {
        o->values[2] = mode.dmDisplayFrequency > 1 ? (float)mode.dmDisplayFrequency : 0;
        o->values[9] = (float)mode.dmPelsWidth;
        o->values[10] = (float)mode.dmPelsHeight;
    }
    SYSTEM_POWER_STATUS power;
    if (GetSystemPowerStatus(&power)) {
        o->values[3] = power.SystemStatusFlag == 1 ? 1.f : 0.f;
        if (power.BatteryLifePercent <= 100 && !(power.BatteryFlag & 128)) {
            o->battery = power.BatteryLifePercent / 100.f;
            o->charging = power.ACLineStatus == 1;
            o->battery_known = 1;
        }
    }
    MEMORYSTATUSEX memory;
    memset(&memory, 0, sizeof(memory));
    memory.dwLength = sizeof(memory);
    if (GlobalMemoryStatusEx(&memory))
        o->values[5] = (float)(memory.ullTotalPhys / (1024 * 1024));
    /* Network reachability, no DNS or Internet request. */
    HMODULE wininet = LoadLibraryW(L"wininet.dll");
    if (wininet) {
        union {
            FARPROC p;
            BOOL(WINAPI *f)
            (LPDWORD, DWORD);
        } u;

        u.p = GetProcAddress(wininet, "InternetGetConnectedState");
        DWORD flags = 0;
        if (u.f)
            o->online = u.f(&flags, 0) ? 1 : 0;
        FreeLibrary(wininet);
    }
#else
    char maker[128], model[128], buffer[1024];
    kd_line("/sys/class/dmi/id/sys_vendor", maker, sizeof(maker));
    kd_line("/sys/class/dmi/id/product_name", model, sizeof(model));
    kd_copy(o->model, sizeof(o->model), maker);
    size_t at = strlen((char *)o->model);
    if (at && model[0] && at < 127)
        o->model[at++] = ' ';
    kd_copy(o->model + at, sizeof(o->model) - at, model);
    const char *vars[4] = {"LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"};
    for (int i = 0; i < 4; i++) {
        const char *v = getenv(vars[i]);
        if (v && *v && strcmp(v, "C") && strcmp(v, "POSIX")) {
            kd_copy(o->language, sizeof(o->language), v);
            break;
        }
    }
    const char *theme = getenv("GTK_THEME");
    if (theme && (strstr(theme, "dark") || strstr(theme, "Dark")))
        o->values[0] = 1;
    const char *user_dir = getenv("HOME");
    if (user_dir) {
        const char *configs[2] = {"gtk-4.0", "gtk-3.0"};
        for (int i = 0; i < 2 && o->values[0] < 0; i++) {
            char path[4096];
            int count = snprintf(path, sizeof(path), "%s/.config/%s/settings.ini", user_dir, configs[i]);
            if (count < 0 || (size_t)count >= sizeof(path))
                continue;
            FILE *f = fopen(path, "r");
            if (!f)
                continue;
            while (fgets(buffer, sizeof(buffer), f)) {
                char key[128], value[256];
                if (sscanf(buffer, " %127[^=] = %255s", key, value) != 2)
                    continue;
                size_t n = strlen(key);
                while (n && key[n - 1] == ' ')
                    key[--n] = 0;
                if (strcmp(key, "gtk-application-prefer-dark-theme") == 0)
                    o->values[0] = (!strcmp(value, "1") || !strcmp(value, "true")) ? 1.f : 0.f;
                if (!strcmp(key, "gtk-theme-name") && strstr(value, "dark"))
                    o->values[0] = 1;
            }
            fclose(f);
        }
    }
    if (kd_line("/sys/firmware/acpi/platform_profile", buffer, sizeof(buffer)))
        o->values[3] = strcmp(buffer, "low-power") == 0 ? 1.f : 0.f;
    struct sysinfo memory;
    if (sysinfo(&memory) == 0)
        o->values[5] = (float)((double)memory.totalram * memory.mem_unit / (1024 * 1024));
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) == 0) {
        o->online = 0;
        for (struct ifaddrs *i = interfaces; i; i = i->ifa_next)
            if (i->ifa_addr && !(i->ifa_flags & 8) && (i->ifa_flags & 1) && (i->ifa_flags & 64))
                o->online = 1;
        freeifaddrs(interfaces);
    }
    DIR *directory = opendir("/sys/class/power_supply");
    if (directory) {
        struct dirent *e;
        while ((e = readdir(directory))) {
            if (e->d_name[0] == '.')
                continue;
            char base[1024], path[1100];
            snprintf(base, sizeof(base), "/sys/class/power_supply/%s", e->d_name);
            snprintf(path, sizeof(path), "%s/type", base);
            if (!kd_line(path, buffer, sizeof(buffer)) || strcmp(buffer, "Battery"))
                continue;
            snprintf(path, sizeof(path), "%s/capacity", base);
            if (!kd_line(path, buffer, sizeof(buffer)))
                continue;
            char *end;
            long percent = strtol(buffer, &end, 10);
            if (*end || percent < 0 || percent > 100)
                continue;
            o->battery = (float)percent / 100.f;
            o->battery_known = 1;
            snprintf(path, sizeof(path), "%s/status", base);
            kd_line(path, buffer, sizeof(buffer));
            o->charging = !strcmp(buffer, "Charging") || !strcmp(buffer, "Full");
            break;
        }
        closedir(directory);
    }
    directory = opendir("/sys/class/drm");
    if (directory) {
        struct dirent *e;
        while ((e = readdir(directory))) {
            if (e->d_name[0] == '.')
                continue;
            char path[1024];
            snprintf(path, sizeof(path), "/sys/class/drm/%s/status", e->d_name);
            if (!kd_line(path, buffer, sizeof(buffer)) || strcmp(buffer, "connected"))
                continue;
            snprintf(path, sizeof(path), "/sys/class/drm/%s/modes", e->d_name);
            kd_line(path, buffer, sizeof(buffer));
            int w = 0, h = 0;
            if (sscanf(buffer, "%dx%d", &w, &h) == 2 && w > 0 && h > 0) {
                o->values[9] = (float)w;
                o->values[10] = (float)h;
                break;
            }
        }
        closedir(directory);
    }
#endif
}

int kd_motion(int on) {
    (void)on;
    return 0;
}

int kd_motion_read(float *out) {
    memset(out, 0, 6 * sizeof(float));
    return 0;
}

int kd_vibrate(int ms) {
    (void)ms;
    return 0;
}

int kd_notify_allowed(void) {
    return -1;
}

void kd_notify_ask(void) {
}

int kd_notify(int id, const unsigned char *title, int nt, const unsigned char *text, int nx, float seconds) {
    (void)id;
    (void)title;
    (void)nt;
    (void)text;
    (void)nx;
    (void)seconds;
    return 0;
}

void kd_notify_cancel(int id) {
    (void)id;
}
#endif
