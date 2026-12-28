// Optional, headless GLES 3.1 compute. Each job owns its staging buffer.
// Only the CLI's native Android build links EGL/GLES. Plain C exports can
// omit both libraries and retain the identical parallel CPU implementation.
#ifdef KONTUR_GLES31
#include <EGL/egl.h>
#include <GLES3/gl31.h>
#include <time.h>

enum { K_COMPUTE_PROBE = 4096, K_COMPUTE_TILE = 16384 };
typedef struct {
    const char *body, *status;
    char device[112];
    u32 *copy;
    int count, start;
    i64 ns;
    bool ready, valid;
} k_ComputeJob;

// Gate protects the per-loop decision. The condition synchronizes only the
// trial and the split point. Neither thread holds a lock while computing.
static pthread_mutex_t k_compute_gate = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t k_compute_sync = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t k_compute_split = PTHREAD_COND_INITIALIZER;

static i64 k_compute_clock(void) {
    struct timespec t;
    return clock_gettime(CLOCK_MONOTONIC, &t) ? 0 : (i64)t.tv_sec * 1000000000 + t.tv_nsec;
}

static bool k_compute_dispatch(GLuint buffer, u32 *data, int count) {
    GLsizeiptr bytes = (GLsizeiptr)count * sizeof(u32);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, buffer);
    glBufferData(GL_SHADER_STORAGE_BUFFER, bytes, data, GL_DYNAMIC_COPY);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, buffer);
    if (glGetError() != GL_NO_ERROR) return false;
    glDispatchCompute((GLuint)(count + 63) / 64, 1, 1);
    glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT);
    if (glGetError() != GL_NO_ERROR) return false;
    const void *mapped = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, bytes, GL_MAP_READ_BIT);
    if (!mapped) return false;
    memcpy(data, mapped, (size_t)bytes);
    return glUnmapBuffer(GL_SHADER_STORAGE_BUFFER) == GL_TRUE && glGetError() == GL_NO_ERROR;
}

// No Android Activity, window, drawing surface or existing rendering context
// is required. Keep one initialized display for the process. eglTerminate on
// the default display could invalidate a host application's own resources.
static EGLDisplay k_compute_display = EGL_NO_DISPLAY;
static void *k_compute_worker(void *opaque) {
    k_ComputeJob *job = (k_ComputeJob *)opaque;
    EGLDisplay display = k_compute_display;
    EGLContext context = EGL_NO_CONTEXT;
    EGLSurface surface = EGL_NO_SURFACE;
    const EGLint attrs[] = {EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_NONE};
    const EGLint size[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
    const EGLint api[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
    EGLConfig cfg;
    EGLint count = 0;
    GLuint shader = 0, program = 0, buffer = 0;
    GLint major = 0, minor = 0, ok = 0;
    const GLchar *text[] = {
        "#version 310 es\nprecision highp int;\nlayout(local_size_x=64) in;"
        "layout(std430,binding=0) buffer Data{uint values[];};"
        "void main(){uint i=gl_GlobalInvocationID.x;if(i>=uint(values.length()))return;uint x=values[i];",
        job->body, "values[i]=x;}"
    };
    job->status = "EGL unavailable";
    if (display == EGL_NO_DISPLAY) {
        display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        if (display == EGL_NO_DISPLAY || !eglInitialize(display, NULL, NULL)) goto cleanup;
        k_compute_display = display;
    }
    if (!eglBindAPI(EGL_OPENGL_ES_API) || !eglChooseConfig(display, attrs, &cfg, 1, &count) || count != 1) goto cleanup;
    surface = eglCreatePbufferSurface(display, cfg, size);
    if (surface == EGL_NO_SURFACE) goto cleanup;
    context = eglCreateContext(display, cfg, EGL_NO_CONTEXT, api);
    if (context == EGL_NO_CONTEXT || !eglMakeCurrent(display, surface, surface, context)) goto cleanup;
    glGetIntegerv(GL_MAJOR_VERSION, &major);
    glGetIntegerv(GL_MINOR_VERSION, &minor);
    const GLubyte *renderer = glGetString(GL_RENDERER);
    snprintf(job->device, sizeof(job->device), "ES %d.%d %.80s", major, minor, renderer ? (const char *)renderer : "?");
    job->status = "GLES 3.1 unavailable";
    if (major < 3 || (major == 3 && minor < 1) || glGetError() != GL_NO_ERROR) goto cleanup;

    job->status = "shader rejected";
    shader = glCreateShader(GL_COMPUTE_SHADER);
    if (!shader) goto cleanup;
    glShaderSource(shader, 3, text, NULL);
    glCompileShader(shader);
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) goto cleanup;
    program = glCreateProgram();
    if (!program) goto cleanup;
    glAttachShader(program, shader);
    glLinkProgram(program);
    glGetProgramiv(program, GL_LINK_STATUS, &ok);
    if (!ok) goto cleanup;
    glUseProgram(program);
    glGenBuffers(1, &buffer);
    job->status = "probe failed";
    i64 begin = k_compute_clock();
    if (!buffer || !k_compute_dispatch(buffer, job->copy, K_COMPUTE_PROBE)) goto cleanup;
    job->ns = k_compute_clock() - begin;
    job->status = "CPU finished first";
    pthread_mutex_lock(&k_compute_sync);
    job->ready = true;
    while (job->start < 0) pthread_cond_wait(&k_compute_split, &k_compute_sync);
    pthread_mutex_unlock(&k_compute_sync);

    if (job->start < job->count) {
        job->status = "dispatch failed";
        for (int i = job->start; i < job->count; i += K_COMPUTE_TILE) {
            int n = job->count - i;
            if (!k_compute_dispatch(buffer, job->copy + i, n < K_COMPUTE_TILE ? n : K_COMPUTE_TILE)) goto cleanup;
        }
        job->valid = true;
        job->status = "verified probe";
    }
cleanup:
    if (buffer) glDeleteBuffers(1, &buffer);
    if (program) glDeleteProgram(program);
    if (shader) glDeleteShader(shader);
    if (context != EGL_NO_CONTEXT) {
        eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        eglDestroyContext(display, context);
    }
    if (surface != EGL_NO_SURFACE) eglDestroySurface(display, surface);
    eglReleaseThread();
    pthread_mutex_lock(&k_compute_sync);
    job->ready = true;
    pthread_mutex_unlock(&k_compute_sync);
    return NULL;
}
#endif

static K_UNUSED void k_compute_map(k_ParFn cpu, u32 *data, k_int n, int cost, const char *body, k_int *cpu_limit) {
#ifdef KONTUR_GLES31
    // Cap scratch space at 4 MiB. Start processing disjoint CPU batches while
    // the driver warms up. Commit the remaining lanes only after full readback.
    if (n >= 32768 && n <= 1048576 && n * cost >= 64000000 && !K_PAR_IN &&
        pthread_mutex_trylock(&k_compute_gate) == 0) {
        k_ComputeJob job = {0};
        job.count = (int)n;
        job.start = -1;
        job.body = body;
        job.status = n <= *cpu_limit ? "cached CPU" : "no worker";
        int done = 0;
        i64 cpu_ns = 0;
        if (n > *cpu_limit && (job.copy = (u32 *)malloc((size_t)n * sizeof(u32)))) {
            memcpy(job.copy, data, (size_t)n * sizeof(u32));
            pthread_t worker;
            if (!pthread_create(&worker, NULL, k_compute_worker, &job)) {
                i64 begin = k_compute_clock();
                for (;;) {
                    int batch = job.count - done;
                    if (batch > K_COMPUTE_PROBE) batch = K_COMPUTE_PROBE;
                    k_par_for(cpu, data + done, batch);
                    done += batch;
                    pthread_mutex_lock(&k_compute_sync);
                    if (job.ready || done == job.count) break;
                    pthread_mutex_unlock(&k_compute_sync);
                }
                cpu_ns = (k_compute_clock() - begin) * K_COMPUTE_PROBE / done;
                job.start = job.count;
                if (job.ready && job.ns > 0) {
                    if (memcmp(data, job.copy, K_COMPUTE_PROBE * sizeof(u32))) job.status = "probe mismatch";
                    else if (done < job.count) {
                        if (job.ns >= cpu_ns) job.status = "CPU faster";
                        else job.start = done;
                    }
                }
                pthread_cond_signal(&k_compute_split);
                pthread_mutex_unlock(&k_compute_sync);
                pthread_join(worker, NULL);
                if (job.valid) {
                    memcpy(data + done, job.copy + done, (size_t)(job.count - done) * sizeof(u32));
                } else {
                    // Also check a late probe which lost the race with the CPU.
                    if (job.ns > 0 && memcmp(data, job.copy, K_COMPUTE_PROBE * sizeof(u32)))
                        job.status = "probe mismatch";
                    // A cold start on a small input need not rule out larger jobs.
                    *cpu_limit = job.ns > 0 && job.start == job.count && strcmp(job.status, "probe mismatch")
                                   ? n : INT64_MAX;
                }
            }
            free(job.copy);
        }
        const char *trace = getenv("KONTUR_COMPUTE_TRACE");
        if (trace && !strcmp(trace, "1"))
            fprintf(stderr, "compute %s | %s | %s | GPU %d/%d | probe CPU %.2f ms GLES %.2f ms\n",
                    job.valid ? "CPU+GLES" : "CPU", job.device, job.status,
                    job.valid ? job.count - done : 0, job.count, cpu_ns / 1e6, job.ns / 1e6);
        pthread_mutex_unlock(&k_compute_gate);
        if (!job.valid && done < n) k_par_for(cpu, data + done, n - done);
        return;
    }
#else
    (void)cost; (void)body; (void)cpu_limit;
#endif
    k_par_for(cpu, data, n);
}
