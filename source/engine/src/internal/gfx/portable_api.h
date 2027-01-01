/* Executor contract: kp_initialize/shutdown, kp_poll, kp_delete,
 * kp_make_buffer/dynamic_buffer/texture/sampler/pipeline, kp_write_buffer
 * and kp_execute. Dynamic writes run between frames; mapped executors defer
 * native copies until the selected flight slot is safe.
 * Every backend owns its fences and native objects; the recorder owns handles,
 * bounds, command sorting and retirement. No backend calls Noop as an executor. */
void kg_close(kg_handle h);

void kg_set_gl_loader(kg_proc_loader loader) {
    kg_cpu_set_gl_loader(loader);
}

kg_handle kg_open(kg_config config) {
    kg_handle h = kg_cpu_open(config);
    if (!h)
        return 0;
    kg_device *d = kg_device_get(h);
    kp_device *v = calloc(1, sizeof *v);
    if (!v) {
        kg_cpu_close(h);
        kg_last_error = "allocate GPU device";
        return 0;
    }
    v->cpu = d;
    v->owner = d->owner;
    v->frame_count = config.frames;
    kp_devices[d->owner - 1] = v;
    memset(&d->caps, 0, sizeof d->caps);
    for (unsigned k = KG_BUFF; k < KG_KINDS; k++) {
        v->resources[k] = calloc(config.resources, sizeof(kp_resource));
        if (!v->resources[k]) {
            kg_fail(d, "allocate GPU resource pool");
            goto fail;
        }
    }
    if (!kp_initialize(v))
        goto fail;
    return h;
fail:;
    /* Preserve diagnostics after destroying the failed device. */
    static char error[1024];
    snprintf(error, sizeof error, "%s", d->error);
    kg_close(h);
    kg_last_error = error;
    return 0;
}

void kg_close(kg_handle h) {
    kp_device *v = kp_get(h);
    if (!v)
        return;
    unsigned owner = v->cpu->owner;
    /* Only shutdown may wait. It must finish before CPU resource retirement. */
    kp_wait_idle(v);
    kg_cpu_close(h);
    kp_shutdown(v);
    for (unsigned k = KG_BUFF; k < KG_KINDS; k++)
        free(v->resources[k]);
    kp_devices[owner - 1] = NULL;
    free(v);
}

const char *kg_error(kg_handle h) {
    return kg_cpu_error(h);
}

kg_caps kg_get_caps(kg_handle h) {
    return kg_cpu_get_caps(h);
}

kg_stats kg_get_stats(kg_handle h) {
    kp_device *v = kp_get(h);
    if (v)
        kg_poll(v->cpu);
    kg_stats s = kg_cpu_get_stats(h);
    if (v)
        for (unsigned i = 0; i < v->cpu->config.frames; i++)
            s.in_flight += v->frames[i].pending != 0;
    return s;
}

int kg_set_profiling(kg_handle h, int enabled) {
#ifdef KP_PROFILING_CHANGED
    kp_device *v = kp_get(h);
    int was = v && v->cpu->profiling;
#endif
    if (!kg_cpu_set_profiling(h, enabled))
        return 0;
#ifdef KP_PROFILING_CHANGED
    if (v && was != v->cpu->profiling)
        KP_PROFILING_CHANGED(v);
#endif
    return 1;
}

kg_handle kg_buffer(kg_handle h, uint32_t kind, const void *data, uint32_t bytes) {
    kg_handle r = kg_cpu_buffer(h, kind, data, bytes);
    if (r && !kp_make_buffer(kp_get(h), kp_handle_resource(kp_get(h), r, KG_BUFF), kind, data, bytes)) {
        kg_cpu_destroy(h, r);
        return 0;
    }
    return r;
}

kg_handle kg_dynamic_buffer(kg_handle h, const void *data, uint32_t bytes) {
    kg_handle handle = kg_cpu_dynamic_buffer(h, data, bytes);
    if (handle && !kp_make_dynamic_buffer(kp_get(h), kp_handle_resource(kp_get(h), handle, KG_BUFF), data, bytes)) {
        kg_cpu_destroy(h, handle);
        return 0;
    }
    return handle;
}

int kg_write_buffer(kg_handle h, kg_handle handle, uint32_t offset, const void *data, uint32_t bytes) {
    if (!kg_cpu_write_buffer(h, handle, offset, data, bytes))
        return 0;
    if (!bytes)
        return 1;
    return kp_write_buffer(kp_get(h), kp_handle_resource(kp_get(h), handle, KG_BUFF), offset, data, bytes);
}

kg_handle kg_texture(kg_handle h, uint32_t w, uint32_t height, uint32_t format, const void *data, uint32_t bytes, uint32_t mipmaps) {
    kg_handle r = kg_cpu_texture(h, w, height, format, data, bytes, mipmaps);
    if (r && !kp_make_texture(kp_get(h), kp_handle_resource(kp_get(h), r, KG_TEX), w, height, format, data, bytes, mipmaps ? 0 : 1)) {
        kg_cpu_destroy(h, r);
        return 0;
    }
    return r;
}

kg_handle kg_texture_chunk(kg_handle h, kg_handle previous, uint32_t w, uint32_t height, uint32_t mipmaps, uint32_t offset,
                           const void *data, uint32_t bytes) {
    kg_upload_plan plan;
    kg_handle handle = kg_plan_upload(kg_device_get(h), previous, w, height, mipmaps, offset, data, bytes, &plan);
    if (!handle)
        return 0;
    kp_device *v = kp_get(h);
    kp_resource *r = kp_res(v, plan.texture, KG_TEX);
    /* A nonzero byte count with deferred data needs CPU-writable storage on Metal. */
    if ((!previous && !kp_make_texture(v, r, w, height, KG_RGBA8, NULL, bytes, plan.levels)) ||
        !kp_write_chunk(v, r, &plan, data)) {
        if (!previous)
            kg_cpu_destroy(h, handle);
        return 0;
    }
    kg_commit_upload(v->cpu, &plan, bytes);
    return handle;
}

kg_handle kg_compressed_texture(kg_handle h, uint32_t w, uint32_t height, uint32_t format, const void *data, uint32_t bytes, uint32_t levels) {
    kg_handle r = kg_cpu_compressed_texture(h, w, height, format, data, bytes, levels);
    if (r && !kp_make_texture(kp_get(h), kp_handle_resource(kp_get(h), r, KG_TEX), w, height, format, data, bytes, levels)) {
        kg_cpu_destroy(h, r);
        return 0;
    }
    return r;
}

kg_handle kg_sampler(kg_handle h, uint32_t linear, uint32_t repeat, uint32_t mipmaps) {
    kg_handle r = kg_cpu_sampler(h, linear, repeat, mipmaps);
    if (r && !kp_make_sampler(kp_get(h), kp_handle_resource(kp_get(h), r, KG_SAMP), linear, repeat, mipmaps)) {
        kg_cpu_destroy(h, r);
        return 0;
    }
    return r;
}

kg_handle kg_pipeline(kg_handle h, const kg_pipeline_desc *desc) {
    kg_handle r = kg_cpu_pipeline(h, desc);
    if (r && !kp_make_pipeline(kp_get(h), kp_handle_resource(kp_get(h), r, KG_PIPE), desc)) {
        kg_cpu_destroy(h, r);
        return 0;
    }
    return r;
}

kg_handle kg_target(kg_handle h, kg_handle color, kg_handle depth) {
#ifdef KP_VALIDATE_TARGET
    kp_device *v = kp_get(h);
    if (!v || !KP_VALIDATE_TARGET(v, color, depth))
        return 0;
#endif
    return kg_cpu_target(h, color, depth);
}

int kg_destroy(kg_handle h, kg_handle r) {
    return kg_cpu_destroy(h, r);
}

int kg_begin_frame(kg_handle h) {
    kp_device *v = kp_get(h);
    if (!v)
        return -1;
    kg_device *d = v->cpu;
    if (d->recording || d->lost)
        return kg_cpu_begin_frame(h);
    if (!kg_poll(d))
        return -1;
    if (v->frames[d->slot].pending) {
        ++d->stats.busy_frames;
        return 0;
    }
#ifdef KP_FRAME_READY
    int readiness = KP_FRAME_READY(v);
    if (readiness <= 0) {
        if (!readiness)
            ++d->stats.busy_frames;
        return readiness;
    }
#endif
    return kg_record_frame(d);
}

uint32_t kg_upload(kg_handle h, uint32_t kind, const void *data, uint32_t bytes) {
    return kg_cpu_upload(h, kind, data, bytes);
}

int kg_begin_pass(kg_handle h, const kg_pass *pass) {
    kg_device *d = kg_device_get(h);
    if (!d || !pass)
        return kg_fail(d, "invalid render pass");
    if (!pass->target) {
#ifdef KG_PORTABLE_SURFACE
        kp_device *v = kp_get(h);
        if (!v->window || !pass->width || !pass->height || pass->width > v->width || pass->height > v->height)
            return kg_fail(d, "surface is detached or pass exceeds canvas dimensions");
#else
        return kg_fail(d, "portable backend requires an offscreen render target");
#endif
    }
    return kg_cpu_begin_pass(h, pass);
}

int kg_draw_command(kg_handle h, const kg_draw *draw) {
    kp_device *v = kp_get(h);
#ifdef KP_VALIDATE_DRAW
    if (v && draw && !KP_VALIDATE_DRAW(v, draw))
        return 0;
#endif
    if (v && draw && v->uniform_limit)
        for (unsigned n = 0; n < 4; n++)
            if (draw->uniform_sizes[n] > v->uniform_limit)
                return kg_fail(v->cpu, "uniform binding exceeds the backend limit");
    return kg_cpu_draw_command(h, draw);
}

int kg_end_pass(kg_handle h) {
    return kg_cpu_end_pass(h);
}

void kg_cancel_frame(kg_handle h) {
#ifdef KP_CANCEL_FRAME
    kp_device *v = kp_get(h);
    if (v && v->cpu->recording)
        KP_CANCEL_FRAME(v);
#endif
    kg_cpu_cancel_frame(h);
}

int kg_submit(kg_handle h) {
    kp_device *v = kp_get(h);
    if (!v || !v->cpu->recording)
        return 0;
    kg_device *d = v->cpu;
    if (d->in_pass)
        kg_fail(d, "pass must end before submit");
    if (d->failed) {
        kg_cancel_frame(h);
        return 0;
    }
    kg_frame *f = &d->frames[d->slot];
    kg_sort(f);
    if (!kp_execute(v, f)) {
        d->lost = 1;
        kg_cancel_frame(h);
        return 0;
    }
    v->frames[d->slot].pending = 1;
    return kg_cpu_submit(h);
}
