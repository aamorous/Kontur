/* D3D11 startup-only HLSL fallback. No compiler DLL is bundled or loaded for
 * offline DXBC. The cache is optional: failures always fall back to compilation. */
#include <wchar.h>

typedef struct kp_shader {
    const void *data;
    size_t length;
    void *cached;
    ID3DBlob *blob;
    int cache_hit;
} kp_shader;

static void kp_shader_drop(kp_shader *s) {
    free(s->cached);
    KP_RELEASE(s->blob);
    memset(s, 0, sizeof *s);
}

static uint64_t kp_shader_hash(uint64_t h, const void *data, size_t length) {
    const unsigned char *bytes = data;
    for (size_t n = 0; n < length; n++)
        h = (h ^ bytes[n]) * UINT64_C(1099511628211);
    return h;
}

static uint64_t kp_shader_key(const void *source, size_t length, const char *profile) {
    uint64_t key = kp_shader_hash(UINT64_C(14695981039346656037), "kontur-dxbc-v1", 14);
    key = kp_shader_hash(key, profile, strlen(profile));
    key = kp_shader_hash(key, source, length);
    /* Compiler version changes invalidate cached bytecode. Querying the DLL's
     * metadata does not load it. DXBC itself is independent of the GPU driver. */
    wchar_t path[MAX_PATH];
    UINT n = GetSystemDirectoryW(path, MAX_PATH);
    WIN32_FILE_ATTRIBUTE_DATA info;
    if (n && n + 20 < MAX_PATH) {
        wcscat(path, L"\\d3dcompiler_47.dll");
        if (GetFileAttributesExW(path, GetFileExInfoStandard, &info)) {
            key = kp_shader_hash(key, &info.ftLastWriteTime, sizeof info.ftLastWriteTime);
            key = kp_shader_hash(key, &info.nFileSizeHigh, sizeof info.nFileSizeHigh);
            key = kp_shader_hash(key, &info.nFileSizeLow, sizeof info.nFileSizeLow);
        }
    }
    return key;
}

static int kp_shader_path(uint64_t key, wchar_t *path, size_t capacity) {
    /* UTF-16 throughout, including explicit overrides and non-ASCII user names. */
    wchar_t directory[2048];
    SetLastError(ERROR_SUCCESS);
    DWORD n = GetEnvironmentVariableW(L"KONTUR_PIPELINE_CACHE", directory, 2000);
    if (!n) {
        if (GetLastError() != ERROR_ENVVAR_NOT_FOUND)
            return 0; /* empty disables */
        n = GetEnvironmentVariableW(L"LOCALAPPDATA", directory, 1900);
        if (!n || n >= 1900)
            return 0;
        wcscat(directory, L"\\Kontur\\pipelines");
    } else if (n >= 2000)
        return 0;
    size_t length = wcslen(directory);
    for (size_t i = 1; i < length; i++)
        if (directory[i] == L'/' || directory[i] == L'\\') {
            wchar_t separator = directory[i];
            directory[i] = 0;
            (void)CreateDirectoryW(directory, NULL);
            directory[i] = separator;
        }
    (void)CreateDirectoryW(directory, NULL);
    int written = swprintf(path, capacity, L"%ls\\%016llx.dxbc", directory, (unsigned long long)key);
    return written > 0 && (size_t)written < capacity;
}

static int kp_shader_cache_load(uint64_t key, kp_shader *s) {
    wchar_t path[2100];
    if (!kp_shader_path(key, path, 2100))
        return 0;
    FILE *file = _wfopen(path, L"rb");
    if (!file)
        return 0;
    uint64_t header[4];
    if (fread(header, sizeof header, 1, file) != 1 || header[0] != UINT64_C(0x314342445247504b) || header[1] != key || header[2] < 4 || header[2] > 64 * 1024 * 1024) {
        fclose(file);
        return 0;
    }
    void *data = malloc((size_t)header[2]);
    if (!data) {
        fclose(file);
        return 0;
    }
    int valid = fread(data, 1, (size_t)header[2], file) == (size_t)header[2] && fgetc(file) == EOF;
    fclose(file);
    if (!valid || memcmp(data, "DXBC", 4) || kp_shader_hash(UINT64_C(14695981039346656037), data, (size_t)header[2]) != header[3]) {
        free(data);
        return 0;
    }
    s->data = s->cached = data;
    s->length = (size_t)header[2];
    s->cache_hit = 1;
    return 1;
}

static void kp_shader_cache_store(uint64_t key, const kp_shader *s) {
    wchar_t path[2100], temporary[2180];
    if (!kp_shader_path(key, path, 2100))
        return;
    /* CREATE_NEW reserves a unique writer even when threads/processes compile
     * the same source. Readers see only a complete, atomically replaced file. */
    HANDLE reserved = INVALID_HANDLE_VALUE;
    for (unsigned attempt = 0; attempt < 8 && reserved == INVALID_HANDLE_VALUE; attempt++) {
        swprintf(temporary, 2180, L"%ls.%lu.%lu.%u.tmp", path, (unsigned long)GetCurrentProcessId(), (unsigned long)GetCurrentThreadId(), attempt);
        reserved = CreateFileW(temporary, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
    }
    if (reserved == INVALID_HANDLE_VALUE)
        return;
    uint64_t header[4] = {UINT64_C(0x314342445247504b), key, s->length, kp_shader_hash(UINT64_C(14695981039346656037), s->data, s->length)};
    DWORD written = 0;
    int ok = WriteFile(reserved, header, sizeof header, &written, NULL) && written == sizeof header;
    if (ok)
        ok = WriteFile(reserved, s->data, (DWORD)s->length, &written, NULL) && written == s->length;
    if (!CloseHandle(reserved))
        ok = 0;
    if (ok)
        (void)MoveFileExW(temporary, path, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
    (void)DeleteFileW(temporary);
}

static int kp_shader_prepare(kp_device *v, const void *source, size_t length, const char *profile, kp_shader *s) {
    if (!source || length < 4)
        return kg_fail(v->cpu, "D3D11 requires DXBC or HLSL SM5 shaders");
    if (!memcmp(source, "DXBC", 4)) {
        s->data = source;
        s->length = length;
        return 1;
    }
    uint64_t key = kp_shader_key(source, length, profile);
    if (kp_shader_cache_load(key, s))
        return 1;
    if (!v->shader_compiler) {
        v->shader_compiler = LoadLibraryExW(L"d3dcompiler_47.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!v->shader_compiler)
            return kg_fail(v->cpu, "D3D11 HLSL fallback needs the system d3dcompiler_47.dll; alternatively embed offline DXBC");
        FARPROC address = GetProcAddress(v->shader_compiler, "D3DCompile");
        /* FARPROC and pD3DCompile share Windows function-pointer representation. */
        memcpy(&v->compile_shader, &address, sizeof v->compile_shader);
    }
    if (!v->compile_shader)
        return kg_fail(v->cpu, "D3DCompile unavailable in system shader compiler");
    ID3DBlob *errors = NULL;
    HRESULT result = v->compile_shader(source, length, NULL, NULL, NULL, "main", profile, D3DCOMPILE_OPTIMIZATION_LEVEL3, 0, &s->blob, &errors);
    if (FAILED(result)) {
        char message[1024];
        snprintf(message, sizeof message, "D3D11 %s: %.*s", profile, errors ? (int)(ID3D10Blob_GetBufferSize(errors) < 900 ? ID3D10Blob_GetBufferSize(errors) : 900) : 0, errors ? (char *)ID3D10Blob_GetBufferPointer(errors) : "");
        KP_RELEASE(errors);
        return kg_fail(v->cpu, message);
    }
    KP_RELEASE(errors);
    s->data = ID3D10Blob_GetBufferPointer(s->blob);
    s->length = ID3D10Blob_GetBufferSize(s->blob);
    kp_shader_cache_store(key, s);
    return 1;
}
