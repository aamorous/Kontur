/* Load-only path. Packed code never participates in frame allocation/rendering. */
#include "libpack.h"
#include <stdint.h>
#include <string.h>
#include <pthread.h>
/* Implemented by std:xz in the generated Kontur translation unit. */
int kontur_xz_decode_exact(const void *input, size_t input_size, void *output, size_t output_size);

typedef struct {
    const uint8_t *input;
    uint8_t *output;
    size_t input_size, output_size;
    int result, started;
    pthread_t thread;
} KeXZPiece;

static uint32_t ke_le32(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static uint64_t ke_le64(const uint8_t *p) {
    return ke_le32(p) | (uint64_t)ke_le32(p + 4) << 32;
}

static uint64_t ke_fnv64(const uint8_t *p, size_t size) {
    uint64_t hash = UINT64_C(0xcbf29ce484222325);
    for (size_t i = 0; i < size; i++)
        hash = (hash ^ p[i]) * UINT64_C(0x100000001b3);
    return hash;
}

size_t ke_kxz_size(const void *data, size_t length) {
    const uint8_t *p = data;
    if (!p || length < 32 || memcmp(p, "KXZ1", 4))
        return 0;
    uint32_t count = ke_le32(p + 4), piece = ke_le32(p + 24);
    uint64_t size = ke_le64(p + 8);
    if (!count || count > 4 || length < 32 + count * 4 || !piece || piece > 64 * 1024 * 1024 ||
        !size || size > 256 * 1024 * 1024 || size <= (uint64_t)(count - 1) * piece || size > (uint64_t)count * piece)
        return 0;
    size_t remaining = length - 32 - count * 4;
    for (uint32_t i = 0; i < count; i++) {
        uint32_t packed = ke_le32(p + 32 + i * 4);
        if (!packed || packed > remaining)
            return 0;
        remaining -= packed;
    }
    return remaining ? 0 : (size_t)size;
}

static void *ke_decode_piece(void *arg) {
    KeXZPiece *piece = arg;
    piece->result = kontur_xz_decode_exact(piece->input, piece->input_size, piece->output, piece->output_size);
    return NULL;
}

int ke_kxz_decode(const void *data, size_t length, void *output, size_t capacity) {
    size_t size = ke_kxz_size(data, length);
    if (!size || !output || capacity != size)
        return 1;
    const uint8_t *p = data;
    uint32_t count = ke_le32(p + 4), piece_size = ke_le32(p + 24);
    size_t offset = 32 + count * 4;
    KeXZPiece pieces[4] = {{0}};
    for (uint32_t i = 0; i < count; i++) {
        KeXZPiece *piece = &pieces[i];
        size_t at = (size_t)i * piece_size;
        piece->input = p + offset;
        piece->input_size = ke_le32(p + 32 + i * 4);
        piece->output = (uint8_t *)output + at;
        piece->output_size = size - at < piece_size ? size - at : piece_size;
        offset += piece->input_size;
        if (count > 1 && !pthread_create(&piece->thread, NULL, ke_decode_piece, piece))
            piece->started = 1;
        else
            ke_decode_piece(piece);
    }
    int failed = 0;
    for (uint32_t i = 0; i < count; i++) {
        if (pieces[i].started)
            pthread_join(pieces[i].thread, NULL);
        failed |= pieces[i].result;
    }
    return failed || ke_fnv64(output, size) != ke_le64(p + 16);
}

#if defined(__ANDROID__) && !defined(KE_PACKED_BOOTSTRAP)
#include <android/asset_manager.h>
#include <android/log.h>
#include <android/native_activity.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include "../../../platform/window/window.h"

static pthread_mutex_t ke_library_lock = PTHREAD_MUTEX_INITIALIZER;
static char ke_library_paths[3][4096];

static int ke_library_slot(const char *name) {
    if (name && !strcmp(name, "libkonturcad.so"))
        return 0;
    if (name && !strcmp(name, "libpdfium.so"))
        return 1;
    if (name && !strcmp(name, "libmupdf.so"))
        return 2;
    return -1;
}

/* Menu capability checks must never wait on the decoder or its lock. */
int ke_has_packed_library(const char *name) {
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (ke_library_slot(name) < 0 || !activity || !activity->assetManager)
        return 0;
    char asset_name[96], header[4];
    snprintf(asset_name, sizeof asset_name, "lib/%s.kxz", name);
    AAsset *asset = AAssetManager_open(activity->assetManager, asset_name, AASSET_MODE_RANDOM);
    if (!asset)
        return 0;
    int packed = AAsset_getLength64(asset) > 36 && AAsset_read(asset, header, 4) == 4 && !memcmp(header, "KXZ1", 4);
    AAsset_close(asset);
    return packed;
}

const char *ke_library_path(const char *name) {
    int slot = ke_library_slot(name);
    if (slot < 0)
        return NULL;
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (!activity || !activity->internalDataPath)
        return NULL;
    pthread_mutex_lock(&ke_library_lock);
    char *path = ke_library_paths[slot];
    if (*path) {
        pthread_mutex_unlock(&ke_library_lock);
        return path;
    }
    char asset_name[96], folder[4096], temporary[4096];
    snprintf(asset_name, sizeof asset_name, "lib/%s.kxz", name);
    AAsset *asset = AAssetManager_open(activity->assetManager, asset_name, AASSET_MODE_BUFFER);
    const uint8_t *packed = asset ? AAsset_getBuffer(asset) : NULL;
    size_t length = asset ? (size_t)AAsset_getLength64(asset) : 0;
    size_t size = ke_kxz_size(packed, length);
    int success = 0;
    if (size && snprintf(folder, sizeof folder, "%s/lib", activity->internalDataPath) < (int)sizeof folder &&
        snprintf(path, 4096, "%s/%016llx-%s", folder, (unsigned long long)ke_le64(packed + 16), name) < 4096 &&
        snprintf(temporary, sizeof temporary, "%s.tmp", path) < (int)sizeof temporary) {
        struct stat info;
        if (!stat(path, &info) && S_ISREG(info.st_mode) && (uint64_t)info.st_size == size)
            success = 1;
        else {
            __android_log_print(ANDROID_LOG_INFO, "Kontur", "Unpacking %s (%zu bytes)", name, size);
            mkdir(folder, 0700);
            int fd = open(temporary, O_CREAT | O_TRUNC | O_RDWR, 0700);
            if (fd >= 0 && !ftruncate(fd, (off_t)size)) {
                void *out = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
                if (out != MAP_FAILED) {
                    success = !ke_kxz_decode(packed, length, out, size);
                    if (success)
                        success = !msync(out, size, MS_SYNC);
                    munmap(out, size);
                }
            }
            if (fd >= 0)
                close(fd);
            if (success)
                success = !rename(temporary, path);
            if (!success)
                unlink(temporary);
        }
    }
    if (asset)
        AAsset_close(asset);
    if (!success) {
        *path = 0;
        __android_log_print(ANDROID_LOG_ERROR, "Kontur", "Cannot unpack %s", name);
    } else
        __android_log_print(ANDROID_LOG_INFO, "Kontur", "Library ready: %s", name);
    pthread_mutex_unlock(&ke_library_lock);
    return success ? path : NULL;
}
#endif
