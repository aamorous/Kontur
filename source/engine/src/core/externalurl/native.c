#ifndef _WIN32
#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#endif
#include "native.h"
#include <stddef.h>
#include <string.h>

static int valid_https(const char *url) {
    if (!url || strncmp(url, "https://", 8) || !url[8]) return 0;
    size_t size = strlen(url);
    if (size > 8192) return 0;
    for (size_t i = 0; i < size; ++i)
        if ((unsigned char)url[i] <= 32 || (unsigned char)url[i] == 127) return 0;
    return 1;
}

#if defined(__ANDROID__)
#include "../../../platform/android/jni.h"
extern const void *wnd_android_get_native_activity(void);
void kontur_url_poll(void) {}
int kontur_open_https(const char *url) {
    if (!valid_https(url)) return 0;
    return engine_android_open_https((ANativeActivity *)wnd_android_get_native_activity(), url, (int)strlen(url));
}
#elif defined(__EMSCRIPTEN__)
#include <emscripten.h>
EM_JS(int, kontur_browser_open, (const char *url), {
    if (typeof window === 'undefined') return 0;
    const target = window.open('about:blank', '_blank');
    if (!target) return 0;
    target.opener = null;
    target.location.replace(UTF8ToString(url));
    return 1;
});
void kontur_url_poll(void) {}
int kontur_open_https(const char *url) {return valid_https(url) ? kontur_browser_open(url) : 0;}
#elif defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
void kontur_url_poll(void) {}
int kontur_open_https(const char *url) {
    if (!valid_https(url)) return 0;
    wchar_t wide[8193];
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, url, -1, wide, 8193)) return 0;
    return (INT_PTR)ShellExecuteW(NULL, L"open", wide, NULL, NULL, SW_SHOWNORMAL) > 32;
}
#else
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>
extern char **environ;
static pid_t browser_children[8];
void kontur_url_poll(void) {
    for (int i = 0; i < 8; ++i)
        if (browser_children[i] > 0 && waitpid(browser_children[i], NULL, WNOHANG) != 0)
            browser_children[i] = 0;
}
int kontur_open_https(const char *url) {
    if (!valid_https(url)) return 0;
    kontur_url_poll();
    int slot = 0;
    while (slot < 8 && browser_children[slot] > 0) ++slot;
    if (slot == 8) return 0;
#if defined(__APPLE__)
    char *args[] = {"open", (char *)url, NULL};
#else
    char *args[] = {"xdg-open", (char *)url, NULL};
#endif
    pid_t child = 0;
    if (posix_spawnp(&child, args[0], NULL, NULL, args, environ) != 0) return 0;
    browser_children[slot] = child;
    return 1;
}
#endif
