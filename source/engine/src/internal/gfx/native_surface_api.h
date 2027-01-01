/* Backend-specific configure/drop/capture implementations precede this file. */
int kg_native_configure(uint64_t h, void *window, uint32_t width, uint32_t height, int vsync) {
    kp_device *v = kp_get(h);
    if (!v)
        return 0;
    if (v->cpu->recording || !window || !width || !height || width > v->cpu->caps.max_texture_size || height > v->cpu->caps.max_texture_size)
        return kg_fail(v->cpu, "configure native surface outside a frame with valid dimensions");
    for (unsigned n = 0; n < KG_MAX_DEVICES; n++)
        if (kp_devices[n] && kp_devices[n] != v && kp_devices[n]->window == window)
            return kg_fail(v->cpu, "native surface already belongs to another device");
    if (v->window == window && v->width == width && v->height == height && v->vsync == !!vsync)
        return 1;
    return kp_configure(v, window, width, height, !!vsync);
}

void kg_native_detach(uint64_t h) {
    kp_device *v = kp_get(h);
    if (!v)
        return;
    if (v->cpu->recording) {
        kg_fail(v->cpu, "detach surface outside a frame");
        return;
    }
    kp_detach(v);
}

void kg_native_capture(uint64_t h) {
    kp_device *v = kp_get(h);
    if (!v)
        return;
    if (v->cpu->recording || !v->window) {
        kg_fail(v->cpu, "capture requires a surface outside recording");
        return;
    }
    kp_capture(v);
}

int kg_native_pixel(uint64_t h, int x, int y, uint8_t *rgba) {
    kp_device *v = kp_get(h);
    if (!v || !rgba)
        return 0;
    kg_poll(v->cpu);
    if (x < 0 || y < 0 || (uint32_t)x >= v->captured_width || (uint32_t)y >= v->captured_height)
        return 0;
    memcpy(rgba, v->pixels + ((size_t)y * v->captured_width + x) * 4, 4);
    return 1;
}

int kg_native_capture_write(uint64_t h, const char *path) {
    kp_device *v = kp_get(h);
    if (!v || !path)
        return 0;
    kg_poll(v->cpu);
    if (!v->captured_width || !v->captured_height)
        return 0;
    FILE *file = fopen(path, "wb");
    if (!file)
        return 0;
    int ok = fprintf(file, "P6\n%u %u\n255\n", v->captured_width, v->captured_height) > 0;
    for (size_t i = 0; i < (size_t)v->captured_width * v->captured_height && ok; i++)
        ok = fwrite(v->pixels + i * 4, 1, 3, file) == 3;
    return fclose(file) == 0 && ok;
}
