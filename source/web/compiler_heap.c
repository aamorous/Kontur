/* Only for kontur.wasm and cc.wasm. Each compiler invocation gets a fresh
 * single-threaded instance. Repeated small frontend allocations would otherwise
 * scan a growing free list. Keep exact-size bins for the duration of that call.
 *
 * Use the allocator from the pinned xcc checkout for misses and overflow.
 * Its Header layout must match the one used by wlibc's realloc. The library
 * linked into user programs is built separately and retains its own allocator. */
#define malloc heap_alloc
#define free heap_release
#include "libsrc/stdlib/malloc.c"
#undef malloc
#undef free

#define BINS (1024 / sizeof(Header) + 1)
#define BIN_LIMIT 64

static Header *bins[BINS];
static unsigned char count[BINS];

void *malloc(size_t bytes) {
    if (bytes > INTPTR_MAX - PAGESIZE - sizeof(Header))
        return NULL;
    size_t units = (bytes + sizeof(Header) - 1) / sizeof(Header);
    if (units >= BINS || !bins[units])
        return heap_alloc(bytes);
    Header *block = bins[units];
    bins[units] = block->s.ptr;
    --count[units];
    return block + 1;
}

void free(void *ptr) {
    if (!ptr)
        return;
    Header *block = (Header *)ptr - 1;
    size_t units = block->s.size - 1;
    if (units >= BINS || count[units] >= BIN_LIMIT) {
        heap_release(ptr);
        return;
    }
    block->s.ptr = bins[units];
    bins[units] = block;
    ++count[units];
}
