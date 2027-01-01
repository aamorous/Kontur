#include <string.h>
#include <wchar.h>
#include <stdlib.h>
#ifdef _WIN32
int wmain(int count, wchar_t **args) {
    if (count == 2 && !wcscmp(args[1], L"--fail"))
        return 37;
    if (count == 2 && !wcscmp(args[1], L"--negative"))
        return -1;
    const wchar_t *value = _wgetenv(L"KONTUR_BUILD_TEST_UTF8");
    if (!value || wcscmp(value, L"раз\\путь"))
        return 4;
    return count == 6 && !wcscmp(args[1], L"one two") &&
                   !wcscmp(args[2], L"a\"b") && !wcscmp(args[3], L"folder\\") &&
                   !wcscmp(args[4], L"") && !wcscmp(args[5], L"раз")
               ? 0
               : 3;
}
#else
int main(int count, char **args) {
    if (count == 2 && !strcmp(args[1], "--fail"))
        return 37;
    if (count == 2 && !strcmp(args[1], "--negative"))
        return -1;
    const char *value = getenv("KONTUR_BUILD_TEST_UTF8");
    if (!value || strcmp(value, "раз\\путь"))
        return 4;
    return count == 6 && !strcmp(args[1], "one two") &&
                   !strcmp(args[2], "a\"b") && !strcmp(args[3], "folder\\") &&
                   !strcmp(args[4], "") && !strcmp(args[5], "раз")
               ? 0
               : 3;
}
#endif
