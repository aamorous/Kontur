#ifndef KONTUR_SERVER_NATIVE_H
#define KONTUR_SERVER_NATIVE_H
int ksrv_present(const char *name);
int ksrv_setenv(const char *name, const char *value);
int ksrv_unsetenv(const char *name);
#endif
