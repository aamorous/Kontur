/* Included after the executor defines kp_device, kp_frame and kp_resource.
 * GPU objects live in fixed pools parallel to the validated CPU resource pools. */
static kp_device *kp_devices[KG_MAX_DEVICES];

static kp_device *kp_get(kg_handle h) {
    kg_device *d = kg_device_get(h);
    return d ? kp_devices[d->owner - 1] : NULL;
}

static kp_resource *kp_res(kp_device *v, kg_resource *r, unsigned kind) {
    return &v->resources[kind][r - v->cpu->resources[kind]];
}

static kp_resource *kp_handle_resource(kp_device *v, kg_handle h, unsigned kind) {
    kg_resource *r = kg_resource_get(v->cpu, h, kind, 1);
    return r ? kp_res(v, r, kind) : NULL;
}

/* Backend-independent conversion: API scissor coordinates are bottom-left.
 * Clamp before narrowing; negative and oversized rectangles never underflow. */
static int kp_scissor(const kg_draw *draw, const kg_pass *pass, uint32_t out[4]) {
    int64_t x = 0, y = 0, right = pass->width, top = pass->height;
    if (draw->scissor[2] >= 0 && draw->scissor[3] >= 0) {
        x = draw->scissor[0];
        y = draw->scissor[1];
        right = x + draw->scissor[2];
        top = y + draw->scissor[3];
        if (x < 0)
            x = 0;
        if (y < 0)
            y = 0;
        if (right > pass->width)
            right = pass->width;
        if (top > pass->height)
            top = pass->height;
    }
    if (right <= x || top <= y)
        return 0;
    out[0] = (uint32_t)x;
    out[1] = pass->height - (uint32_t)top;
    out[2] = (uint32_t)(right - x);
    out[3] = (uint32_t)(top - y);
    return 1;
}
