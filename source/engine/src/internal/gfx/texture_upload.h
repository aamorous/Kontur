/* One contiguous RGBA8 chunk, in mip-major / row-major order. Splitting a
 * transfer in the middle of a row must work even with a four-byte quota.
 * At most one rectangle per level plus two partial boundary rows. */
typedef struct kg_upload_rect {
    uint32_t level, level_width, level_height, x, y, width, height, offset;
} kg_upload_rect;

typedef struct kg_upload_plan {
    kg_resource *texture;
    uint32_t levels, count, next;
    kg_upload_rect rects[32 + 2];
} kg_upload_plan;

static kg_handle kg_plan_upload(kg_device *d, kg_handle previous, uint32_t width, uint32_t height, uint32_t mipmaps,
                                uint32_t offset, const void *pixels, uint32_t bytes, kg_upload_plan *plan) {
    if (!d || d->recording || !width || !height || width > d->caps.max_texture_size || height > d->caps.max_texture_size ||
        !pixels || !bytes || ((offset | bytes) & 3) || (uint64_t)width * height > UINT32_MAX / 4 ||
        (!previous && offset)) {
        kg_fail(d, "invalid texture upload dimensions, data, offset or frame state");
        return 0;
    }
    kg_resource *r = previous ? kg_resource_get(d, previous, KG_TEX, 0) : NULL;
    if (previous && (!r || r->upload_next != (offset ? offset : UINT32_MAX) || r->width != width || r->height != height || r->kind != !!mipmaps)) {
        kg_fail(d, "stale, complete or out-of-order texture upload");
        return 0;
    }
#if KG_EGL_STORAGE
    if (r && r->storage) {
        kg_fail(d, "texture storage is still being prepared");
        return 0;
    }
#endif
    uint32_t skip = offset / 4, remaining = bytes / 4;
    uint64_t total = 0;
    plan->levels = plan->count = 0;
    for (uint32_t w = width, h = height;;) {
        uint32_t level = plan->levels++, size = w * h;
        total += (uint64_t)size * 4;
        while (skip < size && remaining) {
            uint32_t x = skip % w, y = skip / w;
            uint32_t columns = remaining < w - x ? remaining : w - x;
            uint32_t rows = columns == w ? remaining / w : 1;
            if (rows > h - y)
                rows = h - y;
            plan->rects[plan->count++] = (kg_upload_rect){level, w, h, x, y, columns, rows, bytes - remaining * 4};
            skip += columns * rows;
            remaining -= columns * rows;
        }
        if (skip >= size)
            skip -= size;
        if (!mipmaps || (w == 1 && h == 1))
            break;
        w = w > 1 ? w / 2 : 1;
        h = h > 1 ? h / 2 : 1;
    }
    if (remaining || total > UINT32_MAX) {
        kg_fail(d, "texture upload exceeds mip chain");
        return 0;
    }
    kg_handle result = previous;
    if (!previous) {
        result = kg_new_resource(d, KG_TEX, &r);
        if (!result)
            return 0;
        r->width = width;
        r->height = height;
        r->format = KG_RGBA8;
        r->kind = !!mipmaps;
    }
    plan->texture = r;
    plan->next = offset + bytes == total ? 0 : offset + bytes;
    return result;
}

/* An unsuccessful submission may be retried at exactly the same offset.
 * Only a complete texture is eligible for draws and framebuffer attachment. */
static void kg_commit_upload(kg_device *d, const kg_upload_plan *plan, uint32_t bytes) {
    plan->texture->upload_next = plan->next;
    d->pending_upload_bytes += bytes;
}
