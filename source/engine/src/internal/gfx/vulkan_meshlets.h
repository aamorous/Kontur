/* Optional compute pass for static, opaque, indexed ranges. The K shader
 * updates the instance count only. Neither a readback nor a second queue
 * is needed. Every flight slot owns its buffer and immutable descriptor. */
#define KV_CLIP_BYTES (12u * 16u)
#define KV_REGION_BYTES 64u
#define KV_COMMAND_OFFSET 32u

struct kv_meshlets {
    VkDescriptorPool pool;
    VkDescriptorSet sets[KG_MAX_FRAMES];
    kv_buffer storage[KG_MAX_FRAMES];
    VkDeviceSize offset;
    uint32_t regions, indices, stride;
    uint64_t epoch;
    kv_meshlets *next;
};

static void kv_drop_meshlets(kv_device *v, kv_meshlets *m) {
    if (!m) return;
    if (m->pool) vkDestroyDescriptorPool(v->device, m->pool, NULL);
    for (unsigned i = 0; i < KG_MAX_FRAMES; ++i)
        kv_free_buffer(v, &m->storage[i]);
    free(m);
}

static void kv_drop_visibility(kv_device *v) {
    if (v->visibility) vkDestroyPipeline(v->device, v->visibility, NULL);
    if (v->visibility_layout) vkDestroyPipelineLayout(v->device, v->visibility_layout, NULL);
    if (v->visibility_set) vkDestroyDescriptorSetLayout(v->device, v->visibility_set, NULL);
    v->visibility = VK_NULL_HANDLE;
    v->visibility_layout = VK_NULL_HANDLE;
    v->visibility_set = VK_NULL_HANDLE;
}

static int kv_visibility_pipeline(kv_device *v, const void *code, uint32_t size) {
    if (v->visibility) return 1;
    if (!code || size < 20 || size > 1024 * 1024 || (size & 3) || !kv_ensure_cache(v)) return 0;
    /* The embedded program may be byte-aligned. Vulkan needs an array of
     * words. Only the verified engine shader is passed by the K bridge. */
    uint32_t *words = malloc(size);
    if (!words) return 0;
    memcpy(words, code, size);
    VkShaderModuleCreateInfo shader = {.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
                                       .codeSize = size, .pCode = words};
    VkShaderModule module = VK_NULL_HANDLE;
    int valid = words[0] == 0x07230203 && vkCreateShaderModule(v->device, &shader, NULL, &module) == VK_SUCCESS;
    free(words);
    if (!valid) return 0;
    VkDescriptorSetLayoutBinding bindings[] = {
        {0, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, NULL},
        {1, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, NULL}};
    VkDescriptorSetLayoutCreateInfo set = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
                                           .bindingCount = 2, .pBindings = bindings};
    VkPipelineLayoutCreateInfo layout = {.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
                                         .setLayoutCount = 1, .pSetLayouts = &v->visibility_set};
    VkComputePipelineCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,
        .stage = {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_COMPUTE_BIT,
                  .module = module, .pName = "main"}};
    valid = vkCreateDescriptorSetLayout(v->device, &set, NULL, &v->visibility_set) == VK_SUCCESS &&
            vkCreatePipelineLayout(v->device, &layout, NULL, &v->visibility_layout) == VK_SUCCESS;
    if (valid) {
        ci.layout = v->visibility_layout;
        valid = vkCreateComputePipelines(v->device, v->cache, 1, &ci, NULL, &v->visibility) == VK_SUCCESS;
    }
    vkDestroyShaderModule(v->device, module, NULL);
    if (!valid) kv_drop_visibility(v);
    return valid;
}

/* Called once at upload. Only bounds cross the API, never offsets or
 * indirect arguments. The validated immutable index allocation defines them. */
int kg_vk_meshlets(kg_handle h, kg_handle handle, uint32_t stride, uint32_t step,
                   const void *bounds, uint32_t count, const void *code, uint32_t size) {
    kv_device *v = kv_get(h);
    if (!v || !v->multi_draw || v->cpu->recording || !bounds || (stride != 2 && stride != 4) ||
        step < 3 || step > 3072 || step % 3 || !count || count > 65535 ||
        count > v->properties.limits.maxDrawIndirectCount ||
        (count + 63) / 64 > v->properties.limits.maxComputeWorkGroupCount[0]) return 0;
    kg_resource *index = kg_resource_get(v->cpu, handle, KG_BUFF, 0);
    if (!index || index->kind != KG_INDEX || !index->bytes || index->bytes % (3 * stride)) return 0;
    uint32_t total = index->bytes / stride;
    kv_resource *resource = kv_res(v, index, KG_BUFF);
    VkDeviceSize bytes = count * KV_REGION_BYTES;
    if (resource->meshlets || count != 1 + (total - 1) / step ||
        bytes > v->properties.limits.maxStorageBufferRange ||
        !kv_visibility_pipeline(v, code, size)) return 0;
    kv_meshlets *m = calloc(1, sizeof *m);
    if (!m) return 0;
    /* A host flush of the clip planes must never share an atom with GPU
     * writes to indirect commands, even on non-coherent integrated memory. */
    VkDeviceSize alignment = v->properties.limits.minStorageBufferOffsetAlignment;
    if (alignment < v->properties.limits.nonCoherentAtomSize)
        alignment = v->properties.limits.nonCoherentAtomSize;
    m->offset = (KV_CLIP_BYTES + alignment - 1) & ~(alignment - 1);
    m->regions = count;
    m->indices = total;
    m->stride = stride;
    unsigned frames = v->cpu->config.frames;
    VkDescriptorPoolSize sizes[] = {{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, frames}, {VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, frames}};
    VkDescriptorPoolCreateInfo pool = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
                                        .maxSets = frames, .poolSizeCount = 2, .pPoolSizes = sizes};
    if (vkCreateDescriptorPool(v->device, &pool, NULL, &m->pool) != VK_SUCCESS) goto fail;
    for (unsigned slot = 0; slot < frames; ++slot) {
        kv_buffer *b = &m->storage[slot];
        if (!kv_make_buffer(v, b, m->offset + bytes, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT |
                            VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT)) goto fail;
        VkDescriptorSetAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
            .descriptorPool = m->pool, .descriptorSetCount = 1, .pSetLayouts = &v->visibility_set};
        if (vkAllocateDescriptorSets(v->device, &ai, &m->sets[slot]) != VK_SUCCESS) goto fail;
        VkDescriptorBufferInfo ranges[] = {{b->buffer, m->offset, bytes}, {b->buffer, 0, KV_CLIP_BYTES}};
        VkWriteDescriptorSet writes[2];
        for (unsigned i = 0; i < 2; ++i)
            writes[i] = (VkWriteDescriptorSet){.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = m->sets[slot],
                .dstBinding = i, .descriptorCount = 1, .descriptorType = sizes[i].type, .pBufferInfo = &ranges[i]};
        vkUpdateDescriptorSets(v->device, 2, writes, 0, NULL);
        unsigned char *base = (unsigned char *)b->mapped + m->offset;
        for (uint32_t i = 0; i < count; ++i) {
            unsigned char *dst = base + i * KV_REGION_BYTES;
            uint32_t first = i * step, remaining = total - first;
            uint32_t command[8] = {remaining < step ? remaining : step, 1, first, 0, 0, 0, 0, 0};
            memcpy(dst, (const unsigned char *)bounds + i * KV_COMMAND_OFFSET, KV_COMMAND_OFFSET);
            memcpy(dst + KV_COMMAND_OFFSET, command, sizeof command);
        }
        if (!kv_flush(v, b, m->offset, b->size)) goto fail;
    }
    resource->meshlets = m;
    return 1;
fail:
    kv_drop_meshlets(v, m);
    return 0;
}

/* 1 submitted, 0 invalid draw, -1 use the ordinary draw path. A second
 * instance with a different transform must not replace an earlier clip. */
int kg_vk_draw_meshlets(kg_handle h, const kg_draw *draw, const void *clip, uint32_t bytes) {
    kv_device *v = kv_get(h);
    if (!v || !draw || !clip || bytes != KV_CLIP_BYTES || !v->visibility || !v->cpu->in_pass ||
        draw->index_offset || draw->instance_count != 1) return -1;
    kg_resource *index = kg_resource_get(v->cpu, draw->indices, KG_BUFF, 0);
    if (!index) return -1;
    kv_meshlets *m = kv_res(v, index, KG_BUFF)->meshlets;
    if (!m || m->epoch == v->visibility_epoch || draw->index_size != m->stride || draw->count != m->indices) return -1;
    if (!kg_cpu_draw_command(h, draw)) return 0;
    unsigned slot = v->cpu->slot;
    kv_buffer *b = &m->storage[slot];
    memcpy(b->mapped, clip, bytes);
    if (!kv_flush(v, b, 0, bytes)) return 0;
    kg_frame *f = &v->cpu->frames[slot];
    f->commands[f->count - 1].indirect = 1;
    v->cpu->stats.upload_bytes += bytes;
    m->epoch = v->visibility_epoch;
    m->next = v->visibility_work;
    v->visibility_work = m;
    return 1;
}

static void kv_dispatch_visibility(kv_device *v, VkCommandBuffer cmd) {
    vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, v->visibility);
    for (kv_meshlets *m = v->visibility_work; m; m = m->next) {
        vkCmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, v->visibility_layout, 0, 1,
                                &m->sets[v->cpu->slot], 0, NULL);
        vkCmdDispatch(cmd, (m->regions + 63) / 64, 1, 1);
    }
    VkMemoryBarrier barrier = {.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER,
        .srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT,
        .dstAccessMask = VK_ACCESS_INDIRECT_COMMAND_READ_BIT | VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT};
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                         VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT | VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                         0, 1, &barrier, 0, NULL, 0, NULL);
}
