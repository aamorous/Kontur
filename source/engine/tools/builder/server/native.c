#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include "native.h"
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdlib.h>

static wchar_t *ksrv_wide(const char *value) {
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value, -1, NULL, 0);
    if (count == 0)
        return NULL;
    wchar_t *wide = (wchar_t *)malloc((size_t)count * sizeof(wchar_t));
    if (wide == NULL)
        return NULL;
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value, -1, wide, count)) {
        free(wide);
        return NULL;
    }
    return wide;
}

int ksrv_present(const char *name) {
    wchar_t *key = ksrv_wide(name);
    if (key == NULL)
        return 0;
    SetLastError(ERROR_SUCCESS);
    DWORD count = GetEnvironmentVariableW(key, NULL, 0);
    DWORD error = GetLastError();
    free(key);
    return count != 0 || error != ERROR_ENVVAR_NOT_FOUND;
}

int ksrv_setenv(const char *name, const char *value) {
    wchar_t *key = ksrv_wide(name), *wide = ksrv_wide(value);
    if (key == NULL || wide == NULL) {
        free(key);
        free(wide);
        return -1;
    }
    /* Keep the CRT used by host.getenv synchronized. CRT treats an empty
     * value as removal; WinAPI then restores a present-but-empty value. */
    int result = _wputenv_s(key, wide);
    if (result == 0 && !SetEnvironmentVariableW(key, wide))
        result = -1;
    free(key);
    free(wide);
    return result;
}

int ksrv_unsetenv(const char *name) {
    wchar_t *key = ksrv_wide(name);
    if (key == NULL)
        return -1;
    int result = _wputenv_s(key, L"");
    if (result == 0 && !SetEnvironmentVariableW(key, NULL) && GetLastError() != ERROR_ENVVAR_NOT_FOUND)
        result = -1;
    free(key);
    return result;
}
#else
#include <stdlib.h>

int ksrv_present(const char *name) {
    return getenv(name) != NULL;
}

int ksrv_setenv(const char *name, const char *value) {
    return setenv(name, value, 1);
}

int ksrv_unsetenv(const char *name) {
    return unsetenv(name);
}
#endif
