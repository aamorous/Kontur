#ifndef KH_HOTRELOAD_H
#define KH_HOTRELOAD_H
#include <stdint.h>
uint64_t kh_open(const char *path, uint64_t bytes, uint64_t layout);
int kh_reload(uint64_t handle, const char *path);
int kh_poll(uint64_t handle, const char *path);
int kh_step(uint64_t handle, float dt);
unsigned char *kh_data(uint64_t handle);
int kh_close(uint64_t handle);
const char *kh_error(void);

/* Compiler-generated engine modules. Games do not implement this ABI. */
#include <stddef.h>
typedef void (*kh_auto_fn)(void);

typedef struct kh_auto_call {
    kh_auto_fn function;
    void *context;
    uint64_t depth;
} kh_auto_call;

typedef struct kh_auto_exports {
    uint32_t abi;
    uint32_t count;
    const char *schema;
    const kh_auto_fn *functions;
    const char *baseline;
} kh_auto_exports;

void kh_auto_log(const char *message);
void kh_auto_register(const kh_auto_exports *host);
void kh_auto_enter(uint32_t index, void *context, kh_auto_call *call);
void kh_auto_leave(const kh_auto_call *call);
int kh_auto_poll(void);
void kh_auto_shutdown(void);
const unsigned char *kh_auto_literal(const unsigned char *bytes, size_t size);
uint64_t kh_auto_generation(void);
uint64_t kh_auto_mark(void *context);
void kh_auto_unwind(void *context, uint64_t depth);
#endif
