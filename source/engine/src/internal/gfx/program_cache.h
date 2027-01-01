/* Driver-specific binaries. Keep all disk access outside the frame loop. */
#if (!KG_NOOP || defined(KG_VK_CACHE)) && !defined(__EMSCRIPTEN__)
#include <sys/stat.h>
#ifdef _WIN32
#include <direct.h>
#include <process.h>
#define KG_MKDIR(p) _mkdir(p)
#define KG_PID() _getpid()
#else
#include <unistd.h>
#define KG_MKDIR(p) mkdir(p, 0700)
#define KG_PID() getpid()
#endif
static uint64_t kg_hash_bytes(uint64_t h, const void *data, size_t n) {
    const unsigned char *p = data;
    for (size_t i = 0; i < n; i++)
        h = (h ^ p[i]) * UINT64_C(1099511628211);
    return h;
}

/* Encode numeric key fields explicitly, independent of host endianness and
 * the in-memory representation of the containing native structure. */
static uint64_t kg_hash_u32(uint64_t h, uint32_t value) {
    for (unsigned i = 0; i < 4; i++) {
        h = (h ^ (value & UINT32_C(255))) * UINT64_C(1099511628211);
        value >>= 8;
    }
    return h;
}

static int kg_cache_path(uint64_t key, const char *suffix, char *path, size_t size) {
    const char *dir = getenv("KONTUR_PIPELINE_CACHE"), *xdg = getenv("XDG_CACHE_HOME"), *home = getenv("HOME");
    char fallback[1536];
    if (dir && !*dir)
        return 0;
    if (!dir) {
        int length;
        if (xdg && *xdg)
            length = snprintf(fallback, sizeof fallback, "%s/kontur/pipelines", xdg);
        else if (home && *home)
            length = snprintf(fallback, sizeof fallback, "%s/.cache/kontur/pipelines", home);
        else
            return 0;
        if (length < 0 || (size_t)length >= sizeof fallback)
            return 0;
        dir = fallback;
    }
    if (strlen(dir) > 1500)
        return 0;
    char folders[1536];
    snprintf(folders, sizeof folders, "%s", dir);
    for (char *p = folders + 1; *p; p++)
        if (*p == '/' || *p == '\\') {
            char c = *p;
            *p = 0;
            (void)KG_MKDIR(folders);
            *p = c;
        }
    (void)KG_MKDIR(folders);
    int n = snprintf(path, size, "%s/%016llx.%s", dir, (unsigned long long)key, suffix);
    return n > 0 && (size_t)n < size;
}

/* The hash detects accidental corruption. Only use an application's private
 * cache directory: opaque driver data is never a file interchange format. */
static uint64_t kg_cache_digest(uint64_t key, uint32_t format, const void *p, uint32_t size) {
    return kg_hash_bytes(kg_hash_u32(key, format), p, size);
}

static void *kg_cache_read(const char *path, uint64_t key, uint32_t limit, uint32_t *format, uint32_t *size) {
    FILE *f = fopen(path, "rb");
    if (!f)
        return NULL;
    uint32_t header[4];
    uint64_t saved_key, digest;
    void *data = NULL;
    if (fread(header, sizeof header, 1, f) == 1 && fread(&saved_key, sizeof saved_key, 1, f) == 1 &&
        header[0] == UINT32_C(0x4b475031) && header[1] == 2 && key == saved_key && header[3] && header[3] <= limit) {
        data = malloc(header[3]);
        if (data && fread(data, 1, header[3], f) == header[3] && fread(&digest, sizeof digest, 1, f) == 1 &&
            fgetc(f) == EOF && !ferror(f) && digest == kg_cache_digest(key, header[2], data, header[3])) {
            *format = header[2];
            *size = header[3];
        } else {
            free(data);
            data = NULL;
        }
    }
    fclose(f);
    return data;
}

static void kg_cache_write(const char *path, uint64_t key, uint32_t format, const void *data, uint32_t size) {
    char temporary[1664];
    int n = snprintf(temporary, sizeof temporary, "%s.%ld.%p", path, (long)KG_PID(), data);
    if (n <= 0 || (size_t)n >= sizeof temporary)
        return;
    FILE *f = fopen(temporary, "wbx");
    if (!f)
        return;
    uint32_t header[4] = {UINT32_C(0x4b475031), 2, format, size};
    uint64_t digest = kg_cache_digest(key, format, data, size);
    int ok = fwrite(header, sizeof header, 1, f) == 1 && fwrite(&key, sizeof key, 1, f) == 1 &&
             fwrite(data, 1, size, f) == size && fwrite(&digest, sizeof digest, 1, f) == 1;
    if (fclose(f) == 0 && ok && rename(temporary, path) == 0)
        return;
    (void)remove(temporary);
}
#endif

#if !KG_NOOP && !defined(__EMSCRIPTEN__)
static uint64_t kg_program_key(const kg_pipeline_desc *desc) {
    uint64_t h = UINT64_C(14695981039346656037);
    const char *tag = "kengine-gl-program-v1";
    h = kg_hash_bytes(h, tag, strlen(tag));
    h = kg_hash_u32(h, desc->vertex_len);
    h = kg_hash_bytes(h, desc->vertex, desc->vertex_len);
    h = kg_hash_u32(h, desc->fragment_len);
    h = kg_hash_bytes(h, desc->fragment, desc->fragment_len);
    GLenum names[] = {GL_VENDOR, GL_RENDERER, GL_VERSION, GL_SHADING_LANGUAGE_VERSION};
    for (unsigned i = 0; i < 4; i++) {
        const char *s = (const char *)glGetString(names[i]);
        if (s) {
            h = kg_hash_bytes(h, s, strlen(s));
            unsigned char zero = 0;
            h = kg_hash_bytes(h, &zero, 1);
        }
    }
    return h;
}

static GLuint kg_program_load(kg_device *d, const kg_pipeline_desc *desc) {
    if (!d->program_binary || !desc->vertex || !desc->fragment)
        return 0;
    uint64_t key = kg_program_key(desc);
    char path[1600];
    if (!kg_cache_path(key, "glbin", path, sizeof path))
        return 0;
    uint32_t format = 0, length = 0;
    void *data = kg_cache_read(path, key, 64u << 20, &format, &length);
    GLuint program = 0;
    if (data) {
        program = glCreateProgram();
        glProgramBinary(program, format, data, (GLsizei)length);
        GLint linked = 0;
        glGetProgramiv(program, GL_LINK_STATUS, &linked);
        GLenum error = glGetError();
        if (!linked || error != GL_NO_ERROR) {
            glDeleteProgram(program);
            program = 0;
        } else
            ++d->stats.pipeline_cache_hits;
    }
    free(data);
    return program;
}

static void kg_program_store(kg_device *d, const kg_pipeline_desc *desc, GLuint program) {
    if (!d->program_binary)
        return;
    uint64_t key = kg_program_key(desc);
    char path[1600];
    if (!kg_cache_path(key, "glbin", path, sizeof path))
        return;
    GLint length = 0;
    glGetProgramiv(program, GL_PROGRAM_BINARY_LENGTH, &length);
    if (length <= 0 || length > 64 * 1024 * 1024)
        return;
    void *data = malloc((size_t)length);
    if (!data)
        return;
    GLsizei written = 0;
    GLenum format = 0;
    glGetProgramBinary(program, length, &written, &format, data);
    if (written <= 0 || written > length || glGetError() != GL_NO_ERROR) {
        free(data);
        return;
    }
    kg_cache_write(path, key, format, data, (uint32_t)written);
    free(data);
}
#endif
