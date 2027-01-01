/* Large allocations can take several frames even before the first byte is
 * written. Only the storage worker owns its EGL context. The frame thread
 * remains the sole writer of kg_device, kg_resource and all pixel data. */
#include <EGL/egl.h>
#include <pthread.h>
#include <sys/prctl.h>

typedef struct kg_storage_job {
    struct kg_storage_job *next;
    unsigned width, height, levels;
    GLuint name;
    int finished, abandoned;
} kg_storage_job;

typedef struct kg_storage_queue {
    EGLDisplay display;
    EGLContext parent;
    pthread_t thread;
    pthread_mutex_t lock;
    pthread_cond_t wake;
    kg_storage_job *head, *tail;
    int stopping, unavailable;
} kg_storage_queue;

static int kg_storage_context(kg_storage_queue *q, EGLContext *shared, EGLSurface *surface) {
    EGLint id, count;
    if (!eglBindAPI(KG_GLES ? EGL_OPENGL_ES_API : EGL_OPENGL_API) ||
        !eglQueryContext(q->display, q->parent, EGL_CONFIG_ID, &id))
        return 0;
    EGLConfig config;
    const EGLint attributes[] = {EGL_CONFIG_ID, id, EGL_NONE};
    if (!eglChooseConfig(q->display, attributes, &config, 1, &count) || !count)
        return 0;
#if KG_GLES
    const EGLint version[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
#else
    const EGLint version[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 3,
                              EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT, EGL_NONE};
#endif
    *shared = eglCreateContext(q->display, config, q->parent, version);
    if (*shared == EGL_NO_CONTEXT)
        return 0;
    const EGLint parking[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
    *surface = eglCreatePbufferSurface(q->display, config, parking);
    /* A window-only config may still support a surfaceless shared context. */
    return eglMakeCurrent(q->display, *surface, *surface, *shared);
}

static void *kg_storage_main(void *opaque) {
    kg_storage_queue *q = opaque;
    prctl(PR_SET_NAME, "kg-storage", 0, 0, 0);
    EGLContext context = EGL_NO_CONTEXT;
    EGLSurface surface = EGL_NO_SURFACE;
    int usable = kg_storage_context(q, &context, &surface);
    pthread_mutex_lock(&q->lock);
    q->unavailable = !usable;
    for (;;) {
        while (!q->head && !q->stopping)
            pthread_cond_wait(&q->wake, &q->lock);
        if (!q->head)
            break;
        kg_storage_job *job = q->head;
        q->head = job->next;
        if (!q->head)
            q->tail = NULL;
        int allocate = usable && !job->abandoned;
        pthread_mutex_unlock(&q->lock);

        GLuint name = 0;
        if (allocate) {
            glGenTextures(1, &name);
            glBindTexture(GL_TEXTURE_2D, name);
            glTexStorage2D(GL_TEXTURE_2D, job->levels, GL_RGBA8, job->width, job->height);
            glBindTexture(GL_TEXTURE_2D, 0);
            /* Synchronize two contexts here, never on the frame thread. */
            glFinish();
            if (glGetError() != GL_NO_ERROR) {
                glDeleteTextures(1, &name);
                name = 0;
            }
        }

        pthread_mutex_lock(&q->lock);
        if (job->abandoned) {
            pthread_mutex_unlock(&q->lock);
            if (name)
                glDeleteTextures(1, &name);
            free(job);
            pthread_mutex_lock(&q->lock);
        } else {
            job->name = name;
            job->finished = 1;
        }
    }
    pthread_mutex_unlock(&q->lock);
    if (usable)
        eglMakeCurrent(q->display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    if (surface != EGL_NO_SURFACE)
        eglDestroySurface(q->display, surface);
    if (context != EGL_NO_CONTEXT)
        eglDestroyContext(q->display, context);
    eglReleaseThread();
    return NULL;
}

static kg_storage_queue *kg_storage_open(void) {
    EGLDisplay display = eglGetCurrentDisplay();
    EGLContext parent = eglGetCurrentContext();
    if (display == EGL_NO_DISPLAY || parent == EGL_NO_CONTEXT)
        return NULL;
    kg_storage_queue *q = calloc(1, sizeof *q);
    if (!q)
        return NULL;
    q->display = display;
    q->parent = parent;
    if (!pthread_mutex_init(&q->lock, NULL)) {
        if (!pthread_cond_init(&q->wake, NULL)) {
            if (!pthread_create(&q->thread, NULL, kg_storage_main, q))
                return q;
            pthread_cond_destroy(&q->wake);
        }
        pthread_mutex_destroy(&q->lock);
    }
    free(q);
    return NULL;
}

static void kg_storage_close(kg_storage_queue *q) {
    if (!q)
        return;
    pthread_mutex_lock(&q->lock);
    q->stopping = 1;
    pthread_cond_signal(&q->wake);
    pthread_mutex_unlock(&q->lock);
    pthread_join(q->thread, NULL);
    pthread_cond_destroy(&q->wake);
    pthread_mutex_destroy(&q->lock);
    free(q);
}

static kg_storage_job *kg_storage_start(kg_storage_queue *q, unsigned width, unsigned height, unsigned levels) {
    kg_storage_job *job = calloc(1, sizeof *job);
    if (!job)
        return NULL;
    job->width = width;
    job->height = height;
    job->levels = levels;
    pthread_mutex_lock(&q->lock);
    if (q->unavailable) {
        pthread_mutex_unlock(&q->lock);
        free(job);
        return NULL;
    }
    if (q->tail)
        q->tail->next = job;
    else
        q->head = job;
    q->tail = job;
    pthread_cond_signal(&q->wake);
    pthread_mutex_unlock(&q->lock);
    return job;
}

/* A pending job is either consumed once or left to the worker for deletion.
 * No queue or worker stores a pointer to a recyclable resource slot. */
static int kg_storage_take(kg_storage_queue *q, kg_storage_job **pending, GLuint *name, int cancel) {
    kg_storage_job *job = *pending;
    if (!job)
        return 1;
    pthread_mutex_lock(&q->lock);
    int finished = job->finished;
    if (!finished && cancel)
        job->abandoned = 1;
    pthread_mutex_unlock(&q->lock);
    if (finished) {
        *name = job->name;
        free(job);
    }
    if (finished || cancel)
        *pending = NULL;
    return finished;
}
