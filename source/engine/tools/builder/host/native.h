#ifndef KONTUR_BUILD_HOST_H
#define KONTUR_BUILD_HOST_H
#include <stdint.h>
const char *kb_error(void);
void kb_init(void);
void kb_warn(const char *text);
const char *kb_host_os(void);
const char *kb_host_arch(void);
int kb_arg_count(void);
const char *kb_arg(int index);
const char *kb_getenv(const char *key);
int kb_list_count(const char *path);
const char *kb_list_name(int index);
const char *kb_libc(void);
const char *kb_cwd(void);
const char *kb_executable(void);
const char *kb_game_settings(const char *path);
const char *kb_engine_sources(void);
const char *kb_shader_archive(const char *folder);
const char *kb_real(const char *path);
const char *kb_find(const char *name);
int kb_chdir(const char *path);
int kb_env(const char *key, const char *value);
int kb_add_user_path(const char *directory);
int kb_env_exists(const char *key);
int kb_env_restore(const char *key, const char *value, int existed);
int64_t kb_emit_delta(const char *path, int64_t offset);
int kb_mkdir(const char *path);
int kb_private_directory(const char *path);
int kb_plain_file(const char *path);
int kb_kind(const char *path);
int64_t kb_stamp(const char *path);
int64_t kb_size(const char *path);
int kb_write(const char *path, const void *data, int64_t size);
int64_t kb_lock(const char *path);
void kb_unlock(int64_t handle);
int kb_unlink(const char *path);
int kb_link(const char *from, const char *to);
int kb_is_link(const char *path);
int kb_chmod(const char *path);
int kb_pid(void);
int kb_jobs(void);
const char *kb_float9(float value);
#endif
