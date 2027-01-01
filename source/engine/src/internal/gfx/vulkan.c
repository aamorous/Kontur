/* Vulkan executor. CPU validation/pools/commands are shared with GL and Noop.
 * Resource creation may wait for uploads. The normal frame path never waits for
 * a fence, allocates host memory, or compiles shaders/pipelines. */
#if defined(__ANDROID__)
#define VK_USE_PLATFORM_ANDROID_KHR
#include <android/native_window.h>
#else
#define VK_USE_PLATFORM_XLIB_KHR
#include <X11/Xlib.h>
#endif
#if defined(KG_VK_DYNAMIC)
#define VK_NO_PROTOTYPES
#endif
#include <vulkan/vulkan.h>
#if defined(KG_VK_DYNAMIC)
#include "vulkan_loader.h"
#endif
#include "gpu_time.h"
#include <math.h>
#include "vulkan_surface.h"
struct kg_device;
struct kg_resource;
static int kv_poll(struct kg_device *d);
static void kv_delete(struct kg_device *d, unsigned kind, struct kg_resource *r);
#define KG_EXTERNAL_POLL kv_poll
#define KG_EXTERNAL_DESTROY kv_delete
#define KG_EXTERNAL_STAGING 1
#define KG_DYNAMIC_SLOTS 1
#define KG_VK_CACHE 1
#define KG_GLES 0
#define KG_NOOP 1
#define KG_GENERATION_SEED 0x80000000u
#define kg_proc kg_cpu_proc
#define kg_set_gl_loader kg_cpu_set_gl_loader
#define kg_open kg_cpu_open
#define kg_get_caps kg_cpu_get_caps
#define kg_close kg_cpu_close
#define kg_error kg_cpu_error
#define kg_get_stats kg_cpu_get_stats
#define kg_set_profiling kg_cpu_set_profiling
#define kg_buffer kg_cpu_buffer
#define kg_dynamic_buffer kg_cpu_dynamic_buffer
#define kg_write_buffer kg_cpu_write_buffer
#define kg_texture kg_cpu_texture
#define kg_compressed_texture kg_cpu_compressed_texture
#define kg_sampler kg_cpu_sampler
#define kg_pipeline kg_cpu_pipeline
#define kg_target kg_cpu_target
#define kg_destroy kg_cpu_destroy
#define kg_begin_frame kg_cpu_begin_frame
#define kg_upload kg_cpu_upload
#define kg_begin_pass kg_cpu_begin_pass
#define kg_draw_command kg_cpu_draw_command
#define kg_end_pass kg_cpu_end_pass
#define kg_submit kg_cpu_submit
#define kg_cancel_frame kg_cpu_cancel_frame
#include "implementation.h"
#undef kg_proc
#undef kg_set_gl_loader
#undef kg_open
#undef kg_get_caps
#undef kg_close
#undef kg_error
#undef kg_get_stats
#undef kg_set_profiling
#undef kg_buffer
#undef kg_dynamic_buffer
#undef kg_write_buffer
#undef kg_texture
#undef kg_compressed_texture
#undef kg_sampler
#undef kg_pipeline
#undef kg_target
#undef kg_destroy
#undef kg_begin_frame
#undef kg_upload
#undef kg_begin_pass
#undef kg_draw_command
#undef kg_end_pass
#undef kg_submit
#undef kg_cancel_frame
#ifdef KG_VK_DISPATCH
#include "dispatch_vk.h"
#endif

#define KV_IMAGES 8
#define KV_FORMATS 4
#define KV_PASSES 36
#define KV_DEPTH_MODES 3
#define KV_PIPELINES (KV_FORMATS * KV_DEPTH_MODES)

typedef struct kv_buffer {
    VkBuffer buffer;
    VkDeviceMemory memory;
    void *mapped;
    VkDeviceSize size;
    int coherent;
} kv_buffer;

typedef struct kv_image {
    VkImage image;
    VkDeviceMemory memory;
    VkImageView view, attachment;
    VkFormat format;
    uint32_t width, height, levels;
    int external;
} kv_image;

typedef struct kv_upload {
    kv_buffer staging;
    VkCommandBuffer command;
    VkFence fence;
    VkImage destination;
    kv_image retired;
} kv_upload;

typedef struct kv_meshlets kv_meshlets;

typedef struct kv_resource {
    kv_meshlets *meshlets;
    kv_buffer buffer, dynamic[KG_MAX_FRAMES];
    kv_image image;
    VkSampler sampler;
    VkDescriptorSetLayout descriptors;
    VkPipelineLayout layout;
    VkShaderModule modules[2];
    VkPipeline pipelines[KV_PIPELINES];
    VkFramebuffer framebuffer;
    uint64_t descriptor_generation;
} kv_resource;

typedef struct kv_frame {
    kv_buffer streams[4];
    VkDeviceSize atlas_offset;
    uint32_t atlas_used, atlas_saved;
    VkCommandPool pool;
    VkCommandBuffer command;
    VkDescriptorPool descriptors;
    VkFence fence;
    VkSemaphore acquire;
    VkQueryPool queries;
    int pending, timestamp, acquired;
    uint32_t image;

    /* Slot-local immutable sets, reused after fence completion. Four-way groups
     * absorb collisions; full groups evict only CPU lookup entries. The pool
     * keeps every referenced set alive until its fence. */
    struct {
        kg_handle pipeline, textures[8], samplers[8];
        uint32_t sizes[4];
        VkDescriptorSet set;
    } bindings[64];

    uint8_t binding_next[16]; /* Four candidates per group; round-robin replacement on misses. */
    uint32_t descriptor_count;
    uint64_t binding_epoch;
} kv_frame;

typedef struct kv_device {
    kg_device *cpu;
    VkInstance instance;
    VkPhysicalDevice physical;
    VkDevice device;
    VkQueue queue;
    uint32_t family, timestamp_bits;
    int multi_draw;
    uint32_t atlas_capacity;
    VkPipeline visibility;
    VkPipelineLayout visibility_layout;
    VkDescriptorSetLayout visibility_set;
    uint64_t visibility_epoch;
    kv_meshlets *visibility_work;
    float timestamp_period;
    VkPhysicalDeviceProperties properties;
    VkPhysicalDeviceMemoryProperties memory;
    VkSurfaceKHR surface;
    VkSwapchainKHR swapchain;
    VkFormat color_format, precise_depth;
    VkExtent2D window_extent;
    uint32_t width, height, image_count;
    kv_image images[KV_IMAGES], depths[KV_IMAGES];
    VkFramebuffer framebuffers[KV_IMAGES];
    /* Present-wait semaphores belong to swapchain images, not frame slots:
     * a render fence alone does not prove the presentation engine consumed one. */
    VkSemaphore present[KV_IMAGES];
    unsigned char initialized[KV_IMAGES], depth_ready[KV_IMAGES];
    VkRenderPass passes[KV_FORMATS][KV_DEPTH_MODES][KV_PASSES];
    VkPipelineCache cache;
    uint64_t cache_digest;
    unsigned target_formats;
    VkCommandPool upload_pool;
    kv_upload uploads[KG_MAX_FRAMES];
    unsigned next_upload;
    kv_frame frames[KG_MAX_FRAMES];
    kv_resource *resources[KG_KINDS];
    kv_buffer readback;
    unsigned char *pixels;
    uint64_t binding_epoch;
    uint32_t captured_width, captured_height;
    int capture, lost, recreate;
    int rotated; /* кадр повёрнут системой (preTransform = IDENTITY при повороте): SUBOPTIMAL — норма */
    void *window, *display;
    int vsync;
    char name[320];
} kv_device;

static kv_device *kv_devices[KG_MAX_DEVICES];

static struct {
    void *window, *display;
    uint32_t width, height;
    int vsync;
} kv_surface;

static kv_device *kv_current(void) {
    for (unsigned i = 0; i < KG_MAX_DEVICES; i++)
        if (kv_devices[i])
            return kv_devices[i];
    return NULL;
}

static kv_device *kv_get(kg_handle h) {
    kg_device *d = kg_device_get(h);
    return d ? kv_devices[d->owner - 1] : NULL;
}

/* Resource allocation needs both the CPU slot and the corresponding
 * Vulkan device. Reject unbound slots before creating a CPU handle. */
static kv_device *kv_resource_device(kg_handle h) {
    kg_device *d = kg_device_get(h);
    kv_device *v = d ? kv_devices[d->owner - 1] : NULL;
    if (!v || v->cpu != d) {
        kg_fail(d, "Vulkan device unavailable for resource creation");
        return NULL;
    }
    return v;
}

static int kv_error(kv_device *v, const char *what, VkResult result) {
    if (v) {
        snprintf(v->cpu->error, sizeof v->cpu->error, "%s (Vulkan %d)", what, (int)result);
        if (v->cpu->recording)
            v->cpu->failed = 1;
    } else
        kg_last_error = what;
    return 0;
}

static int kv_ok(kv_device *v, VkResult result, const char *what) {
    return result == VK_SUCCESS ? 1 : kv_error(v, what, result);
}

static kv_resource *kv_res(kv_device *v, kg_resource *r, unsigned kind) {
    return &v->resources[kind][r - v->cpu->resources[kind]];
}

static uint32_t kv_memory_type(kv_device *v, uint32_t bits, VkMemoryPropertyFlags required, VkMemoryPropertyFlags preferred) {
    uint32_t fallback = UINT32_MAX;
    for (uint32_t i = 0; i < v->memory.memoryTypeCount; i++)
        if ((bits & (1u << i)) && (v->memory.memoryTypes[i].propertyFlags & required) == required) {
            if ((v->memory.memoryTypes[i].propertyFlags & preferred) == preferred)
                return i;
            if (fallback == UINT32_MAX)
                fallback = i;
        }
    return fallback;
}

static void kv_free_buffer(kv_device *v, kv_buffer *b) {
    if (b->mapped)
        vkUnmapMemory(v->device, b->memory);
    if (b->buffer)
        vkDestroyBuffer(v->device, b->buffer, NULL);
    if (b->memory)
        vkFreeMemory(v->device, b->memory, NULL);
    memset(b, 0, sizeof *b);
}

static int kv_make_buffer(kv_device *v, kv_buffer *b, VkDeviceSize size, VkBufferUsageFlags usage) {
    VkBufferCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = size, .usage = usage, .sharingMode = VK_SHARING_MODE_EXCLUSIVE};
    if (!kv_ok(v, vkCreateBuffer(v->device, &ci, NULL, &b->buffer), "create buffer"))
        return 0;
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(v->device, b->buffer, &req);
    uint32_t type = kv_memory_type(v, req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT, VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    if (type == UINT32_MAX) {
        kv_free_buffer(v, b);
        return kv_error(v, "host-visible memory unavailable", VK_ERROR_FEATURE_NOT_PRESENT);
    }
    VkMemoryAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = req.size, .memoryTypeIndex = type};
    if (!kv_ok(v, vkAllocateMemory(v->device, &ai, NULL, &b->memory), "allocate buffer memory") || !kv_ok(v, vkBindBufferMemory(v->device, b->buffer, b->memory, 0), "bind buffer") || !kv_ok(v, vkMapMemory(v->device, b->memory, 0, VK_WHOLE_SIZE, 0, &b->mapped), "map buffer")) {
        kv_free_buffer(v, b);
        return 0;
    }
    b->size = size;
    b->coherent = !!(v->memory.memoryTypes[type].propertyFlags & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    return 1;
}

/* Mapped allocations may be larger than the logical buffer. Flush whole
 * non-coherent atoms, ending at the allocation boundary for the final atom. */
static VkMappedMemoryRange kv_range(const kv_buffer *b, VkDeviceSize atom, VkDeviceSize first, VkDeviceSize end) {
    VkDeviceSize offset = first & ~(atom - 1);
    VkDeviceSize top = (end + atom - 1) & ~(atom - 1);
    return (VkMappedMemoryRange){.sType = VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE, .memory = b->memory,
                                 .offset = offset, .size = top >= b->size ? VK_WHOLE_SIZE : top - offset};
}

static int kv_flush(kv_device *v, kv_buffer *b, VkDeviceSize first, VkDeviceSize end) {
    if (b->coherent || first == end)
        return 1;
    VkMappedMemoryRange range = kv_range(b, v->properties.limits.nonCoherentAtomSize, first, end);
    return kv_ok(v, vkFlushMappedMemoryRanges(v->device, 1, &range), "flush stream");
}

static void kv_free_image(kv_device *v, kv_image *i);

static void kv_release_upload(kv_device *v, kv_upload *upload) {
    if (upload->command)
        vkFreeCommandBuffers(v->device, v->upload_pool, 1, &upload->command);
    upload->command = VK_NULL_HANDLE;
    upload->destination = VK_NULL_HANDLE;
    if (upload->retired.image)
        kv_free_image(v, &upload->retired);
}

static kv_upload *kv_acquire_upload(kv_device *v) {
    kv_upload *upload = &v->uploads[v->next_upload];
    if (upload->destination) {
        VkResult status = vkGetFenceStatus(v->device, upload->fence);
        if (status == VK_NOT_READY)
            status = vkWaitForFences(v->device, 1, &upload->fence, VK_TRUE, UINT64_MAX);
        if (!kv_ok(v, status, "reclaim texture upload"))
            return NULL;
        kv_release_upload(v, upload);
    }
    if (!upload->fence) {
        VkFenceCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
        if (!kv_ok(v, vkCreateFence(v->device, &ci, NULL, &upload->fence), "create upload fence"))
            return NULL;
    }
    return upload;
}

static void kv_free_image(kv_device *v, kv_image *i) {
    if (i->image)
        for (unsigned n = 0; n < KG_MAX_FRAMES; n++) {
            kv_upload *upload = &v->uploads[n];
            if (upload->destination != i->image)
                continue;
            /* The first outstanding chunk owns the abandoned image. Once its
             * fence signals, pass ownership to any remaining chunk. No wait,
             * allocation or reference to the recyclable resource slot. */
            upload->retired = *i;
            memset(i, 0, sizeof *i);
            return;
        }
    if (i->attachment)
        vkDestroyImageView(v->device, i->attachment, NULL);
    if (i->view)
        vkDestroyImageView(v->device, i->view, NULL);
    if (!i->external && i->image)
        vkDestroyImage(v->device, i->image, NULL);
    if (i->memory)
        vkFreeMemory(v->device, i->memory, NULL);
    memset(i, 0, sizeof *i);
}

static VkImageAspectFlags kv_aspect(VkFormat format) {
    return (format == VK_FORMAT_D16_UNORM || format == VK_FORMAT_X8_D24_UNORM_PACK32 || format == VK_FORMAT_D32_SFLOAT) ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT;
}

static int kv_image_view(kv_device *v, kv_image *i) {
    VkImageViewCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = i->image, .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = i->format, .subresourceRange = {kv_aspect(i->format), 0, i->levels, 0, 1}};
    return kv_ok(v, vkCreateImageView(v->device, &ci, NULL, &i->view), "create image view");
}

static VkImageView kv_attachment_view(kv_device *v, kv_image *i) {
    if (i->levels == 1)
        return i->view;
    /* Sampling sees the full chain; framebuffer attachments always address
     * mip zero. Create its view only when a mipmapped texture becomes a target. */
    if (!i->attachment) {
        VkImageViewCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = i->image, .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = i->format, .subresourceRange = {kv_aspect(i->format), 0, 1, 0, 1}};
        if (!kv_ok(v, vkCreateImageView(v->device, &ci, NULL, &i->attachment), "create attachment view"))
            return VK_NULL_HANDLE;
    }
    return i->attachment;
}

static int kv_make_image(kv_device *v, kv_image *i, uint32_t w, uint32_t h, uint32_t levels, VkFormat format, VkImageUsageFlags usage) {
    i->width = w;
    i->height = h;
    i->levels = levels;
    i->format = format;
    VkImageCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = VK_IMAGE_TYPE_2D, .format = format, .extent = {w, h, 1}, .mipLevels = levels, .arrayLayers = 1, .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL, .usage = usage, .sharingMode = VK_SHARING_MODE_EXCLUSIVE, .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED};
    if (!kv_ok(v, vkCreateImage(v->device, &ci, NULL, &i->image), "create image"))
        return 0;
    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(v->device, i->image, &req);
    /* The window depth buffer never participates in texture sampling,
     * transfers or readback. Tile GPUs can keep its discarded contents
     * on chip. Sampled depth targets must remain fully backed. */
    uint32_t type = UINT32_MAX;
    if (usage & VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT)
        type = kv_memory_type(v, req.memoryTypeBits, VK_MEMORY_PROPERTY_LAZILY_ALLOCATED_BIT, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    if (type == UINT32_MAX)
        type = kv_memory_type(v, req.memoryTypeBits, 0, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    if (type == UINT32_MAX) {
        kv_free_image(v, i);
        return kv_error(v, "image memory unavailable", VK_ERROR_FEATURE_NOT_PRESENT);
    }
    VkMemoryAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = req.size, .memoryTypeIndex = type};
    if (!kv_ok(v, vkAllocateMemory(v->device, &ai, NULL, &i->memory), "allocate image memory") || !kv_ok(v, vkBindImageMemory(v->device, i->image, i->memory, 0), "bind image") || !kv_image_view(v, i)) {
        kv_free_image(v, i);
        return 0;
    }
    return 1;
}

/* Images are uploaded on the graphics queue and may be sampled in either
 * shader. A swapchain acquire waits at COLOR_ATTACHMENT_OUTPUT, including
 * the very first transition from UNDEFINED. Keep its dependency chain there
 * so the next frame can start vertex work before presentation completes. */
static VkPipelineStageFlags kv_image_stage(VkImageLayout layout, int destination) {
    switch (layout) {
    case VK_IMAGE_LAYOUT_UNDEFINED:
        return VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT;
    case VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL:
    case VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL:
        return VK_PIPELINE_STAGE_TRANSFER_BIT;
    case VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL:
    case VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL:
        return VK_PIPELINE_STAGE_VERTEX_SHADER_BIT | VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;
    case VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL:
        return VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT;
    case VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL:
        return VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    case VK_IMAGE_LAYOUT_PRESENT_SRC_KHR:
        return destination ? VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT : VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    default:
        return VK_PIPELINE_STAGE_ALL_COMMANDS_BIT;
    }
}

static void kv_barrier(VkCommandBuffer cmd, VkImage image, VkImageAspectFlags aspect, uint32_t first, uint32_t levels, VkImageLayout old, VkImageLayout next, VkAccessFlags src, VkAccessFlags dst) {
    VkImageMemoryBarrier b = {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, .srcAccessMask = src, .dstAccessMask = dst, .oldLayout = old, .newLayout = next, .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = image, .subresourceRange = {aspect, first, levels, 0, 1}};
    VkPipelineStageFlags before = kv_image_stage(old, 0);
    if (old == VK_IMAGE_LAYOUT_UNDEFINED && next == VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL)
        before = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    vkCmdPipelineBarrier(cmd, before, kv_image_stage(next, 1), 0, 0, NULL, 0, NULL, 1, &b);
}

static int kv_upload_image(kv_device *v, kv_image *i, const void *data, uint32_t bytes, uint32_t supplied_levels,
                           uint32_t block, const kg_upload_plan *plan) {
    /* Empty targets need a transition and possibly a clear, not a CPU
     * round trip. Keep the image alive through the upload fence just as
     * for textures with data. Draw submission uses the same queue. */
    kv_upload *upload = kv_acquire_upload(v);
    if (!upload)
        return 0;
    kv_buffer *staging = &upload->staging;
    VkCommandBuffer cmd = VK_NULL_HANDLE;
    int success = 0;
    if (data) {
        if (staging->size < bytes) {
            kv_free_buffer(v, staging);
            if (!kv_make_buffer(v, staging, bytes, VK_BUFFER_USAGE_TRANSFER_SRC_BIT))
                goto done;
        }
        memcpy(staging->mapped, data, bytes);
        if (!kv_flush(v, staging, 0, bytes))
            goto done;
    }
    VkCommandBufferAllocateInfo ca = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = v->upload_pool, .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = 1};
    if (!kv_ok(v, vkAllocateCommandBuffers(v->device, &ca, &cmd), "allocate upload command"))
        goto done;
    VkCommandBufferBeginInfo bi = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    if (!kv_ok(v, vkBeginCommandBuffer(cmd, &bi), "begin upload"))
        goto done;
    VkImageAspectFlags aspect = kv_aspect(i->format);
    if (!plan || !plan->texture->upload_next)
        kv_barrier(cmd, i->image, aspect, 0, i->levels, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 0, VK_ACCESS_TRANSFER_WRITE_BIT);
    /* Generated mips are initialized by their blit. Clearing them first both
     * wastes bandwidth and creates unsynchronized transfer write-after-write. */
    uint32_t clear_levels = supplied_levels == 1 ? 1 : i->levels;
    if (plan) {
        VkBufferImageCopy copies[sizeof plan->rects / sizeof *plan->rects];
        for (unsigned n = 0; n < plan->count; ++n) {
            const kg_upload_rect *a = plan->rects + n;
            copies[n] = (VkBufferImageCopy){.bufferOffset = a->offset,
                                            .imageSubresource = {aspect, a->level, 0, 1},
                                            .imageOffset = {(int32_t)a->x, (int32_t)a->y, 0},
                                            .imageExtent = {a->width, a->height, 1}};
        }
        vkCmdCopyBufferToImage(cmd, staging->buffer, i->image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, plan->count, copies);
    } else if (data) {
        VkBufferImageCopy copies[32];
        memset(copies, 0, sizeof copies);
        uint32_t w = i->width, h = i->height;
        VkDeviceSize offset = 0;
        for (uint32_t n = 0; n < supplied_levels; n++) {
            copies[n].bufferOffset = offset;
            copies[n].imageSubresource = (VkImageSubresourceLayers){aspect, n, 0, 1};
            copies[n].imageExtent = (VkExtent3D){w, h, 1};
            uint32_t bpp = i->format == VK_FORMAT_R8_UNORM ? 1 : i->format == VK_FORMAT_D16_UNORM ? 2
                                                                                                  : 4;
            offset += block ? ((VkDeviceSize)(w + block - 1) / block) * ((h + block - 1) / block) * 16 : (VkDeviceSize)w * h * bpp;
            w = w > 1 ? w / 2 : 1;
            h = h > 1 ? h / 2 : 1;
        }
        vkCmdCopyBufferToImage(cmd, staging->buffer, i->image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, supplied_levels, copies);
    } else if (aspect == VK_IMAGE_ASPECT_DEPTH_BIT) {
        VkClearDepthStencilValue clear = {1, 0};
        VkImageSubresourceRange range = {aspect, 0, clear_levels, 0, 1};
        vkCmdClearDepthStencilImage(cmd, i->image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &clear, 1, &range);
    } else {
        VkClearColorValue clear = {{0, 0, 0, 0}};
        VkImageSubresourceRange range = {aspect, 0, clear_levels, 0, 1};
        vkCmdClearColorImage(cmd, i->image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &clear, 1, &range);
    }
    if (!plan && supplied_levels == 1 && i->levels > 1) {
        int32_t w = (int32_t)i->width, h = (int32_t)i->height;
        for (uint32_t n = 1; n < i->levels; n++) {
            kv_barrier(cmd, i->image, aspect, n - 1, 1, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_TRANSFER_READ_BIT);
            int32_t nw = w > 1 ? w / 2 : 1, nh = h > 1 ? h / 2 : 1;
            VkImageBlit blit = {.srcSubresource = {aspect, n - 1, 0, 1}, .srcOffsets = {{0, 0, 0}, {w, h, 1}}, .dstSubresource = {aspect, n, 0, 1}, .dstOffsets = {{0, 0, 0}, {nw, nh, 1}}};
            vkCmdBlitImage(cmd, i->image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, i->image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &blit, VK_FILTER_LINEAR);
            w = nw;
            h = nh;
        }
        /* All but the final mip are now blit sources. Publish the chain
         * together instead of inserting a shader dependency on every level. */
        VkImageMemoryBarrier ready[2] = {{.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
                                          .srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_TRANSFER_WRITE_BIT,
                                          .dstAccessMask = VK_ACCESS_SHADER_READ_BIT,
                                          .oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                          .newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                                          .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                          .image = i->image, .subresourceRange = {aspect, 0, i->levels - 1, 0, 1}}};
        ready[1] = ready[0];
        ready[1].oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        ready[1].srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        ready[1].subresourceRange.baseMipLevel = i->levels - 1;
        ready[1].subresourceRange.levelCount = 1;
        vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, kv_image_stage(ready[0].newLayout, 1), 0, 0, NULL, 0, NULL, 2, ready);
    } else if (!plan || !plan->next)
        kv_barrier(cmd, i->image, aspect, 0, i->levels, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, aspect == VK_IMAGE_ASPECT_DEPTH_BIT ? VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL : VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_SHADER_READ_BIT);
    if (!kv_ok(v, vkEndCommandBuffer(cmd), "end upload"))
        goto done;
    VkSubmitInfo si = {.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cmd};
    VkFence fence = upload->fence;
    if (!kv_ok(v, vkResetFences(v->device, 1, &fence), "reset upload fence"))
        goto done;
    if (!kv_ok(v, vkQueueSubmit(v->queue, 1, &si, fence), "submit upload"))
        goto done;
    upload->command = cmd;
    upload->destination = i->image;
    v->next_upload = (v->next_upload + 1) % KG_MAX_FRAMES;
    cmd = VK_NULL_HANDLE;
    /* Large one-shot transfers stay bounded. Only their own fence must
     * complete before releasing their staging allocation. */
    if (!plan && bytes > 4u * 1024 * 1024) {
        if (!kv_ok(v, vkWaitForFences(v->device, 1, &fence, VK_TRUE, UINT64_MAX), "finish large texture upload"))
            goto done;
        kv_release_upload(v, upload);
        kv_free_buffer(v, staging);
    }
    success = 1;
done:
    if (cmd)
        vkFreeCommandBuffers(v->device, v->upload_pool, 1, &cmd);
    return success;
}

static unsigned kv_format_index(VkFormat f) {
    return f == VK_FORMAT_R8_UNORM ? 1 : f == VK_FORMAT_R8G8B8A8_SRGB                                ? 2
                                     : f == VK_FORMAT_B8G8R8A8_UNORM || f == VK_FORMAT_B8G8R8A8_SRGB ? 3
                                                                                                     : 0;
}

static VkFormat kv_format(unsigned f) {
    static const VkFormat formats[] = {VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_R8_UNORM, VK_FORMAT_R8G8B8A8_SRGB, VK_FORMAT_D16_UNORM, VK_FORMAT_ASTC_4x4_UNORM_BLOCK, VK_FORMAT_ASTC_6x6_UNORM_BLOCK, VK_FORMAT_ASTC_8x8_UNORM_BLOCK, VK_FORMAT_ETC2_R8G8B8A8_UNORM_BLOCK, VK_FORMAT_BC3_UNORM_BLOCK, VK_FORMAT_BC7_UNORM_BLOCK};
    return f < sizeof formats / sizeof formats[0] ? formats[f] : VK_FORMAT_UNDEFINED;
}

static unsigned kv_pass_index(const kg_pass *p, unsigned depth) {
    unsigned color = (p->color_load * 2 + p->color_store) * 6;
    return color + (depth ? p->depth_load * 2 + p->depth_store : 0);
}

static unsigned kv_depth_index(const kv_image *depth) {
    return !depth ? 0 : depth->format == VK_FORMAT_D16_UNORM ? 1 : 2;
}

/* The presentation surface has exactly one depth attachment configuration. */
static unsigned kv_first_depth(const kv_device *v, unsigned format) {
    return format == 3 ? (v->precise_depth ? 2 : 1) : 0;
}

static void kv_select_depth(kv_device *v) {
    /* Depth24 is render-only. D32 is also suitable on devices without packed D24. */
    const VkFormat candidates[] = {VK_FORMAT_X8_D24_UNORM_PACK32, VK_FORMAT_D32_SFLOAT};
    const VkFormatFeatureFlags need = VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT | VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT;
    for (unsigned i = 0; i < sizeof candidates / sizeof candidates[0]; ++i) {
        VkFormatProperties p;
        vkGetPhysicalDeviceFormatProperties(v->physical, candidates[i], &p);
        if ((p.optimalTilingFeatures & need) == need) {
            v->precise_depth = candidates[i];
            break;
        }
    }
}

/* Populate a format pair at target creation, outside frame recording.
 * A color-only pass has no depth load/store distinction. */
static int kv_prepare_passes(kv_device *v, unsigned fmt, unsigned depth) {
    VkAttachmentLoadOp loads[] = {VK_ATTACHMENT_LOAD_OP_LOAD, VK_ATTACHMENT_LOAD_OP_CLEAR, VK_ATTACHMENT_LOAD_OP_DONT_CARE};
    for (unsigned cl = 0; cl < 3; cl++)
        for (unsigned cs = 0; cs < 2; cs++)
            for (unsigned dl = 0; dl < (depth ? 3u : 1u); dl++)
                for (unsigned ds = 0; ds < (depth ? 2u : 1u); ds++) {
                    VkFormat format = fmt == 3 ? v->color_format : kv_format(fmt);
                    VkImageLayout resting_depth = fmt == 3 ? VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL : VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL;
                    VkAttachmentDescription a[2] = {{.format = format, .samples = VK_SAMPLE_COUNT_1_BIT, .loadOp = loads[cl], .storeOp = cs ? VK_ATTACHMENT_STORE_OP_DONT_CARE : VK_ATTACHMENT_STORE_OP_STORE, .stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE, .stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE, .initialLayout = fmt == 3 ? VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, .finalLayout = fmt == 3 ? VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL},
                                                    {.format = depth == 2 ? v->precise_depth : VK_FORMAT_D16_UNORM, .samples = VK_SAMPLE_COUNT_1_BIT, .loadOp = loads[dl], .storeOp = ds ? VK_ATTACHMENT_STORE_OP_DONT_CARE : VK_ATTACHMENT_STORE_OP_STORE, .stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE, .stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE, .initialLayout = resting_depth, .finalLayout = resting_depth}};
                    VkAttachmentReference color = {0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL}, z = {1, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL};
                    VkSubpassDescription sub = {.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS, .colorAttachmentCount = 1, .pColorAttachments = &color, .pDepthStencilAttachment = depth ? &z : NULL};
                    VkSubpassDependency deps[2] = {{.srcSubpass = VK_SUBPASS_EXTERNAL, .dstSubpass = 0, .srcStageMask = VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, .dstStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT, .srcAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT, .dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT | VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT, .dependencyFlags = VK_DEPENDENCY_BY_REGION_BIT},
                                                   {.srcSubpass = 0, .dstSubpass = VK_SUBPASS_EXTERNAL, .srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT, .dstStageMask = VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, .srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT, .dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT, .dependencyFlags = VK_DEPENDENCY_BY_REGION_BIT}};
                    VkRenderPassCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO, .attachmentCount = depth ? 2 : 1, .pAttachments = a, .subpassCount = 1, .pSubpasses = &sub, .dependencyCount = 2, .pDependencies = deps};
                    unsigned index = ((cl * 2 + cs) * 3 + dl) * 2 + ds;
                    if (v->passes[fmt][depth][index])
                        continue;
                    VkRenderPass handle = VK_NULL_HANDLE;
                    if (!kv_ok(v, vkCreateRenderPass(v->device, &ci, NULL, &handle), "create render pass"))
                        return 0;
                    v->passes[fmt][depth][index] = handle;
                }
    return 1;
}

static int kv_framebuffer(kv_device *v, VkFramebuffer *out, VkImageView color, const kv_image *depth, uint32_t w, uint32_t h, unsigned format) {
    VkImageView views[] = {color, depth ? depth->view : VK_NULL_HANDLE};
    VkFramebufferCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO, .renderPass = v->passes[format][kv_depth_index(depth)][0], .attachmentCount = depth ? 2 : 1, .pAttachments = views, .width = w, .height = h, .layers = 1};
    return kv_ok(v, vkCreateFramebuffer(v->device, &ci, NULL, out), "create framebuffer");
}

static int kv_poll(kg_device *d) {
    kv_device *v = kv_devices[d->owner - 1];
    if (!v || !v->device)
        return 1;
    /* Reclaim canceled images even if no new texture is ever submitted. */
    for (unsigned n = 0; n < KG_MAX_FRAMES; ++n) {
        kv_upload *upload = &v->uploads[n];
        if (!upload->retired.image)
            continue;
        VkResult ready = vkGetFenceStatus(v->device, upload->fence);
        if (ready == VK_NOT_READY)
            continue;
        if (!kv_ok(v, ready, "poll canceled texture upload")) {
            d->lost = 1;
            return 0;
        }
        kv_release_upload(v, upload);
    }
    for (unsigned n = 0; n < d->config.frames; n++) {
        kv_frame *f = &v->frames[n];
        if (!f->pending)
            continue;
        VkResult ready = vkGetFenceStatus(v->device, f->fence);
        if (ready == VK_NOT_READY)
            continue;
        if (!kv_ok(v, ready, "poll frame fence")) {
            d->lost = 1;
            return 0;
        }
        f->pending = 0;
        kg_frame *cpu = &d->frames[n];
        if (cpu->serial > d->completed)
            d->completed = cpu->serial;
        if (f->timestamp && f->queries) {
            uint64_t times[2] = {0};
            VkResult qr = vkGetQueryPoolResults(v->device, f->queries, 0, 2, sizeof times, times, sizeof(uint64_t), VK_QUERY_RESULT_64_BIT);
            if (qr == VK_SUCCESS && cpu->serial > d->stats.gpu_frame) {
                uint64_t mask = v->timestamp_bits >= 64 ? UINT64_MAX : ((UINT64_C(1) << v->timestamp_bits) - 1);
                int64_t ns = kg_gpu_ticks_ns((times[1] - times[0]) & mask, v->timestamp_period);
                if (ns >= 0) {
                    d->stats.gpu_frame = cpu->serial;
                    d->stats.gpu_ns = ns;
                }
            }
            f->timestamp = 0;
        }
    }
    return 1;
}

static int kv_ensure_cache(kv_device *v);
#include "vulkan_meshlets.h"

static void kv_delete(kg_device *d, unsigned kind, kg_resource *r) {
    kv_device *v = kv_devices[d->owner - 1];
    if (!v || !v->device || !v->resources[kind])
        return;
    kv_resource *a = kv_res(v, r, kind);
    /* Canceled uploads and attachment-only textures have never populated
     * the cache. Once a generation is stale, each slot will already reset
     * before reuse. Do not evict all hot descriptors again. */
    if (a->descriptor_generation == v->binding_epoch + 1)
        v->binding_epoch++;
    if (kind == KG_BUFF) {
        kv_drop_meshlets(v, a->meshlets);
        kv_free_buffer(v, &a->buffer);
        for (unsigned slot = 0; slot < d->config.frames; slot++)
            kv_free_buffer(v, &a->dynamic[slot]);
    }
    else if (kind == KG_TEX)
        kv_free_image(v, &a->image);
    else if (kind == KG_SAMP && a->sampler)
        vkDestroySampler(v->device, a->sampler, NULL);
    else if (kind == KG_TARGET && a->framebuffer)
        vkDestroyFramebuffer(v->device, a->framebuffer, NULL);
    else if (kind == KG_PIPE) {
        for (unsigned n = 0; n < KV_PIPELINES; n++)
            if (a->pipelines[n])
                vkDestroyPipeline(v->device, a->pipelines[n], NULL);
        for (unsigned n = 0; n < 2; n++)
            if (a->modules[n])
                vkDestroyShaderModule(v->device, a->modules[n], NULL);
        if (a->layout)
            vkDestroyPipelineLayout(v->device, a->layout, NULL);
        if (a->descriptors)
            vkDestroyDescriptorSetLayout(v->device, a->descriptors, NULL);
    }
    memset(a, 0, sizeof *a);
}

static void kv_drop_surface(kv_device *v) {
    for (unsigned n = 0; n < KV_IMAGES; n++) {
        if (v->framebuffers[n])
            vkDestroyFramebuffer(v->device, v->framebuffers[n], NULL);
        v->framebuffers[n] = VK_NULL_HANDLE;
        if (v->present[n])
            vkDestroySemaphore(v->device, v->present[n], NULL);
        v->present[n] = VK_NULL_HANDLE;
        kv_free_image(v, &v->depths[n]);
        kv_free_image(v, &v->images[n]);
        v->initialized[n] = v->depth_ready[n] = 0;
    }
    if (v->swapchain)
        vkDestroySwapchainKHR(v->device, v->swapchain, NULL);
    v->swapchain = VK_NULL_HANDLE;
    v->image_count = 0;
}

static int kv_make_surface(kv_device *v) {
    if (!v->window)
        return 1;
#ifdef __ANDROID__
    VkAndroidSurfaceCreateInfoKHR ci = {.sType = VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR, .window = v->window};
    return kv_ok(v, vkCreateAndroidSurfaceKHR(v->instance, &ci, NULL, &v->surface), "create Android Vulkan surface");
#else
    VkXlibSurfaceCreateInfoKHR ci = {.sType = VK_STRUCTURE_TYPE_XLIB_SURFACE_CREATE_INFO_KHR, .dpy = v->display, .window = (Window)(uintptr_t)v->window};
    return kv_ok(v, vkCreateXlibSurfaceKHR(v->instance, &ci, NULL, &v->surface), "create X11 Vulkan surface");
#endif
}

static VkExtent2D kv_surface_extent(const VkSurfaceCapabilitiesKHR *caps, VkExtent2D extent, int use_window_extent) {
    if (!use_window_extent && caps->currentExtent.width != UINT32_MAX)
        return caps->currentExtent;
    if (extent.width < caps->minImageExtent.width)
        extent.width = caps->minImageExtent.width;
    if (extent.width > caps->maxImageExtent.width)
        extent.width = caps->maxImageExtent.width;
    if (extent.height < caps->minImageExtent.height)
        extent.height = caps->minImageExtent.height;
    if (extent.height > caps->maxImageExtent.height)
        extent.height = caps->maxImageExtent.height;
    return extent;
}

static int kv_swapchain(kv_device *v) {
    uint32_t w = v->window_extent.width, h = v->window_extent.height;
    v->image_count = 1;
    if (v->surface) {
        VkSurfaceCapabilitiesKHR caps;
        if (!kv_ok(v, vkGetPhysicalDeviceSurfaceCapabilitiesKHR(v->physical, v->surface, &caps), "surface capabilities"))
            return 0;
        VkSurfaceTransformFlagBitsKHR transform = caps.currentTransform;
        if (caps.supportedTransforms & VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR)
            transform = VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR;
        v->rotated = transform != caps.currentTransform;
        int use_window_extent = 0;
#ifdef __ANDROID__
        /* With identity pre-transform Android composes a buffer in window
         * coordinates. The transform hint can be a quarter turn even when
         * currentExtent already has the layout's landscape dimensions. */
        use_window_extent = transform == VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR;
#endif
        VkExtent2D extent = kv_surface_extent(&caps, v->window_extent, use_window_extent);
        w = extent.width;
        h = extent.height;
        if (!w || !h)
            return kv_error(v, "surface is minimized", VK_NOT_READY);
        uint32_t count = v->cpu->config.frames;
        if (count < caps.minImageCount)
            count = caps.minImageCount;
        if (caps.maxImageCount && count > caps.maxImageCount)
            count = caps.maxImageCount;
        VkCompositeAlphaFlagBitsKHR alpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
        if (!(caps.supportedCompositeAlpha & alpha))
            alpha = (VkCompositeAlphaFlagBitsKHR)(caps.supportedCompositeAlpha & (~caps.supportedCompositeAlpha + 1));
        VkImageUsageFlags usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
        if (caps.supportedUsageFlags & VK_IMAGE_USAGE_TRANSFER_SRC_BIT)
            usage |= VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
        VkSwapchainCreateInfoKHR ci = {.sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR, .surface = v->surface, .minImageCount = count, .imageFormat = v->color_format, .imageColorSpace = VK_COLOR_SPACE_SRGB_NONLINEAR_KHR, .imageExtent = {w, h}, .imageArrayLayers = 1, .imageUsage = usage, .imageSharingMode = VK_SHARING_MODE_EXCLUSIVE, .preTransform = transform, .compositeAlpha = alpha, .presentMode = VK_PRESENT_MODE_FIFO_KHR, .clipped = VK_TRUE};
        if (!kv_ok(v, vkCreateSwapchainKHR(v->device, &ci, NULL, &v->swapchain), "create swapchain"))
            return 0;
        if (!kv_ok(v, vkGetSwapchainImagesKHR(v->device, v->swapchain, &count, NULL), "count swapchain images") || count > KV_IMAGES)
            return kv_error(v, "too many swapchain images", VK_ERROR_INITIALIZATION_FAILED);
        VkImage images[KV_IMAGES];
        if (!kv_ok(v, vkGetSwapchainImagesKHR(v->device, v->swapchain, &count, images), "swapchain images"))
            return 0;
        v->image_count = count;
        for (unsigned n = 0; n < count; n++) {
            kv_image *i = &v->images[n];
            i->image = images[n];
            i->format = v->color_format;
            i->width = w;
            i->height = h;
            i->levels = 1;
            i->external = 1;
            if (!kv_image_view(v, i))
                return 0;
        }
    } else if (!kv_make_image(v, &v->images[0], w, h, 1, v->color_format, VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT))
        return 0;
    v->width = w;
    v->height = h;
    VkFormat z_format = v->precise_depth ? v->precise_depth : VK_FORMAT_D16_UNORM;
    VkImageUsageFlags z_usage = VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
    VkImageFormatProperties support;
    if (vkGetPhysicalDeviceImageFormatProperties(v->physical, z_format, VK_IMAGE_TYPE_2D, VK_IMAGE_TILING_OPTIMAL,
                                                  z_usage | VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT, 0, &support) == VK_SUCCESS &&
        support.maxExtent.width >= w && support.maxExtent.height >= h)
        z_usage |= VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT;
    for (unsigned n = 0; n < v->image_count; n++) {
        if (!kv_make_image(v, &v->depths[n], w, h, 1, z_format, z_usage) ||
            !kv_framebuffer(v, &v->framebuffers[n], v->images[n].view, &v->depths[n], w, h, 3))
            return 0;
        if (v->swapchain) {
            VkSemaphoreCreateInfo si = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
            if (!kv_ok(v, vkCreateSemaphore(v->device, &si, NULL, &v->present[n]), "create present semaphore"))
                return 0;
        }
    }
    return 1;
}

/* Public Vulkan v1 cache headers are little-endian. Reject a legacy cache
 * before passing any bytes to the driver, even after an in-place update. */
#define KV_CACHE_LIMIT (16u << 20)
static uint64_t kv_cache_key(const VkPhysicalDeviceProperties *p) {
    uint64_t key = kg_hash_u32(UINT64_C(14695981039346656037), 1);
    key = kg_hash_u32(key, p->vendorID);
    key = kg_hash_u32(key, p->deviceID);
    key = kg_hash_u32(key, p->driverVersion);
    key = kg_hash_u32(key, (uint32_t)sizeof(void *));
    return kg_hash_bytes(key, p->pipelineCacheUUID, VK_UUID_SIZE);
}

static int kv_cache_valid(const VkPhysicalDeviceProperties *p, const void *data, size_t size) {
    uint32_t head[4];
    if (!data || size < sizeof head + VK_UUID_SIZE || size > KV_CACHE_LIMIT)
        return 0;
    memcpy(head, data, sizeof head);
    return head[0] == sizeof head + VK_UUID_SIZE && head[1] == VK_PIPELINE_CACHE_HEADER_VERSION_ONE &&
           head[2] == p->vendorID && head[3] == p->deviceID &&
           !memcmp((const unsigned char *)data + sizeof head, p->pipelineCacheUUID, VK_UUID_SIZE);
}

/* First pipeline creation only. Rejection of a cache is a normal cold start. */
static int kv_ensure_cache(kv_device *v) {
    if (v->cache)
        return 1;
    uint64_t key = kv_cache_key(&v->properties);
    char path[1600];
    VkPipelineCacheCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO};
    if (kg_cache_path(key, "vkbin", path, sizeof path)) {
        uint32_t format = 0, size = 0;
        void *data = kg_cache_read(path, key, KV_CACHE_LIMIT, &format, &size);
        if (format == VK_PIPELINE_CACHE_HEADER_VERSION_ONE && kv_cache_valid(&v->properties, data, size)) {
            ci.initialDataSize = size;
            ci.pInitialData = data;
            VkResult result = vkCreatePipelineCache(v->device, &ci, NULL, &v->cache);
            if (result == VK_SUCCESS) {
                v->cache_digest = kg_cache_digest(key, format, data, size);
                free(data);
                return 1;
            }
            v->cache = VK_NULL_HANDLE;
            ci.initialDataSize = 0;
            ci.pInitialData = NULL;
            if (result == VK_ERROR_DEVICE_LOST) {
                free(data);
                return kv_ok(v, result, "restore pipeline cache");
            }
        }
        free(data);
    }
    VkResult result = vkCreatePipelineCache(v->device, &ci, NULL, &v->cache);
    if (result != VK_SUCCESS)
        v->cache = VK_NULL_HANDLE;
    return kv_ok(v, result, "create pipeline cache");
}

static void kv_save_cache(kv_device *v) {
    if (!v->cache || v->lost)
        return;
    uint64_t key = kv_cache_key(&v->properties);
    char path[1600];
    size_t size = 0;
    if (!kg_cache_path(key, "vkbin", path, sizeof path) ||
        vkGetPipelineCacheData(v->device, v->cache, &size, NULL) != VK_SUCCESS || !size || size > KV_CACHE_LIMIT)
        return;
    size_t capacity = size;
    void *data = malloc(capacity);
    uint32_t version = VK_PIPELINE_CACHE_HEADER_VERSION_ONE;
    if (data && vkGetPipelineCacheData(v->device, v->cache, &size, data) == VK_SUCCESS && size <= capacity &&
        kv_cache_valid(&v->properties, data, size) && v->cache_digest != kg_cache_digest(key, version, data, (uint32_t)size))
        kg_cache_write(path, key, version, data, (uint32_t)size);
    free(data);
}

static void kv_close_gpu(kv_device *v) {
    if (v->device) {
        for (unsigned n = 0; n < KG_MAX_FRAMES; n++) {
            kv_upload *upload = &v->uploads[n];
            kv_release_upload(v, upload);
            kv_free_buffer(v, &upload->staging);
            if (upload->fence)
                vkDestroyFence(v->device, upload->fence, NULL);
            kv_frame *f = &v->frames[n];
            for (unsigned k = 0; k < 4; k++)
                kv_free_buffer(v, &f->streams[k]);
            if (f->queries)
                vkDestroyQueryPool(v->device, f->queries, NULL);
            if (f->descriptors)
                vkDestroyDescriptorPool(v->device, f->descriptors, NULL);
            if (f->pool)
                vkDestroyCommandPool(v->device, f->pool, NULL);
            if (f->fence)
                vkDestroyFence(v->device, f->fence, NULL);
            if (f->acquire)
                vkDestroySemaphore(v->device, f->acquire, NULL);
        }
        kv_drop_surface(v);
        kv_drop_visibility(v);
        kv_free_buffer(v, &v->readback);
        for (unsigned f = 0; f < KV_FORMATS; f++)
            for (unsigned z = 0; z < (v->precise_depth ? KV_DEPTH_MODES : 2); z++)
                for (unsigned p = 0; p < KV_PASSES; p++)
                    if (v->passes[f][z][p])
                        vkDestroyRenderPass(v->device, v->passes[f][z][p], NULL);
        if (v->cache)
            vkDestroyPipelineCache(v->device, v->cache, NULL);
        if (v->upload_pool)
            vkDestroyCommandPool(v->device, v->upload_pool, NULL);
        vkDestroyDevice(v->device, NULL);
    }
    if (v->surface)
        vkDestroySurfaceKHR(v->instance, v->surface, NULL);
    if (v->instance)
        vkDestroyInstance(v->instance, NULL);
    for (unsigned k = 0; k < KG_KINDS; k++)
        free(v->resources[k]);
    free(v->pixels);
    free(v);
}

static int kv_initialize(kv_device *v) {
#if defined(KG_VK_DYNAMIC)
    const char *load_error = kv_load_vulkan();
    if (load_error)
        return kv_error(v, load_error, VK_ERROR_INCOMPATIBLE_DRIVER);
#endif
    uint32_t loader = VK_API_VERSION_1_0;
    PFN_vkEnumerateInstanceVersion version = (PFN_vkEnumerateInstanceVersion)vkGetInstanceProcAddr(NULL, "vkEnumerateInstanceVersion");
    if (version)
        version(&loader);
    if (loader < VK_API_VERSION_1_1)
        return kv_error(v, "Vulkan 1.1 or newer is required (negative viewport)", VK_ERROR_INCOMPATIBLE_DRIVER);
    /* Older Android NDK headers lack the named 1.4 constant. All
     * enabled features are still selected from the device's own limits. */
    const uint32_t maximum = VK_MAKE_API_VERSION(0, 1, 4, 0);
    uint32_t api = loader > maximum ? maximum : loader;
    VkApplicationInfo app = {.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .pApplicationName = "Kontur", .applicationVersion = 1, .pEngineName = "kengine", .engineVersion = 1, .apiVersion = api};
    const char *extensions[2] = {VK_KHR_SURFACE_EXTENSION_NAME,
#ifdef __ANDROID__
                                 VK_KHR_ANDROID_SURFACE_EXTENSION_NAME
#else
                                 VK_KHR_XLIB_SURFACE_EXTENSION_NAME
#endif
    };
    VkInstanceCreateInfo ic = {.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app, .enabledExtensionCount = v->window ? 2 : 0, .ppEnabledExtensionNames = extensions};
    if (!kv_ok(v, vkCreateInstance(&ic, NULL, &v->instance), "create Vulkan instance") || !kv_make_surface(v))
        return 0;
    uint32_t count = 0;
    if (!kv_ok(v, vkEnumeratePhysicalDevices(v->instance, &count, NULL), "count GPUs") || !count)
        return kv_error(v, "no Vulkan GPU", VK_ERROR_INITIALIZATION_FAILED);
    VkPhysicalDevice *devices = calloc(count, sizeof *devices);
    if (!devices)
        return kv_error(v, "allocate GPU list", VK_ERROR_OUT_OF_HOST_MEMORY);
    VkResult result = vkEnumeratePhysicalDevices(v->instance, &count, devices);
    int best = -1;
    if (result == VK_SUCCESS)
        for (unsigned n = 0; n < count; n++) {
            VkPhysicalDeviceProperties props;
            vkGetPhysicalDeviceProperties(devices[n], &props);
            if (props.apiVersion < VK_API_VERSION_1_1)
                continue;
            uint32_t qn = 0;
            vkGetPhysicalDeviceQueueFamilyProperties(devices[n], &qn, NULL);
            VkQueueFamilyProperties *qs = calloc(qn, sizeof *qs);
            if (!qs)
                continue;
            vkGetPhysicalDeviceQueueFamilyProperties(devices[n], &qn, qs);
            for (unsigned q = 0; q < qn; q++)
                if (qs[q].queueFlags & VK_QUEUE_GRAPHICS_BIT) {
                    VkBool32 present = VK_TRUE;
                    if (v->surface && vkGetPhysicalDeviceSurfaceSupportKHR(devices[n], q, v->surface, &present) != VK_SUCCESS)
                        present = VK_FALSE;
                    int rank = props.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 3 : props.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ? 2
                                                                                                                                                         : 1;
                    if (present && rank > best) {
                        v->physical = devices[n];
                        v->family = q;
                        v->multi_draw = (qs[q].queueFlags & VK_QUEUE_COMPUTE_BIT) != 0;
                        v->timestamp_bits = qs[q].timestampValidBits;
                        v->properties = props;
                        best = rank;
                    }
                }
            free(qs);
        }
    free(devices);
    if (best < 0)
        return kv_error(v, "no graphics/present queue", VK_ERROR_INITIALIZATION_FAILED);
    vkGetPhysicalDeviceMemoryProperties(v->physical, &v->memory);
    v->timestamp_period = v->properties.limits.timestampPeriod;
    VkPhysicalDeviceFeatures features;
    vkGetPhysicalDeviceFeatures(v->physical, &features);
    VkPhysicalDeviceFeatures enabled = {0};
    enabled.textureCompressionASTC_LDR = features.textureCompressionASTC_LDR;
    enabled.textureCompressionETC2 = features.textureCompressionETC2;
    enabled.textureCompressionBC = features.textureCompressionBC;
    v->multi_draw = v->multi_draw && features.multiDrawIndirect;
    enabled.multiDrawIndirect = v->multi_draw ? VK_TRUE : VK_FALSE;
    if (v->multi_draw && features.drawIndirectFirstInstance && v->properties.limits.maxDrawIndirectCount >= 3) {
        enabled.drawIndirectFirstInstance = VK_TRUE;
        v->atlas_capacity = v->cpu->config.commands < 2048 ? v->cpu->config.commands : 2048;
    }
    float priority = 1;
    VkDeviceQueueCreateInfo qi = {.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueFamilyIndex = v->family, .queueCount = 1, .pQueuePriorities = &priority};
    const char *ext = VK_KHR_SWAPCHAIN_EXTENSION_NAME;
    VkDeviceCreateInfo dc = {.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .queueCreateInfoCount = 1, .pQueueCreateInfos = &qi, .enabledExtensionCount = v->surface ? 1 : 0, .ppEnabledExtensionNames = &ext, .pEnabledFeatures = &enabled};
    if (!kv_ok(v, vkCreateDevice(v->physical, &dc, NULL, &v->device), "create logical device"))
        return 0;
    vkGetDeviceQueue(v->device, v->family, 0, &v->queue);
    v->color_format = VK_FORMAT_R8G8B8A8_UNORM;
    if (v->surface) {
        uint32_t n = 0;
        if (!kv_ok(v, vkGetPhysicalDeviceSurfaceFormatsKHR(v->physical, v->surface, &n, NULL), "count surface formats") || !n)
            return 0;
        VkSurfaceFormatKHR *fs = calloc(n, sizeof *fs);
        if (!fs)
            return 0;
        result = vkGetPhysicalDeviceSurfaceFormatsKHR(v->physical, v->surface, &n, fs);
        int found = 0;
        if (result == VK_SUCCESS)
            for (unsigned i = 0; i < n; i++)
                if ((fs[i].format == VK_FORMAT_B8G8R8A8_UNORM || fs[i].format == VK_FORMAT_R8G8B8A8_UNORM || fs[i].format == VK_FORMAT_UNDEFINED) && fs[i].colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
                    v->color_format = fs[i].format == VK_FORMAT_UNDEFINED ? VK_FORMAT_B8G8R8A8_UNORM : fs[i].format;
                    found = 1;
                    break;
                }
        free(fs);
        if (!found)
            return kv_error(v, "no SDR surface format", VK_ERROR_FORMAT_NOT_SUPPORTED);
    }
    VkCommandPoolCreateInfo up = {.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT, .queueFamilyIndex = v->family};
    kv_select_depth(v);
    if (!kv_ok(v, vkCreateCommandPool(v->device, &up, NULL, &v->upload_pool), "create upload pool") ||
        !kv_prepare_passes(v, 3, kv_first_depth(v, 3)) || !kv_swapchain(v))
        return 0;
    kg_device *d = v->cpu;
    d->caps = (kg_caps){.render_target_y_up = 0, .timestamp_queries = v->timestamp_bits > 0, .compressed_formats = (enabled.textureCompressionASTC_LDR ? 1 : 0) | (enabled.textureCompressionETC2 ? 2 : 0) | (enabled.textureCompressionBC ? 12 : 0), .max_texture_size = v->properties.limits.maxImageDimension2D};
    d->stats.uniform_alignment = (uint32_t)v->properties.limits.minUniformBufferOffsetAlignment;
    if (d->stats.uniform_alignment < 16)
        d->stats.uniform_alignment = 16;
    for (unsigned k = 1; k < KG_KINDS; k++) {
        v->resources[k] = calloc(d->config.resources, sizeof(kv_resource));
        if (!v->resources[k])
            return kv_error(v, "allocate GPU resource pool", VK_ERROR_OUT_OF_HOST_MEMORY);
    }
    VkBufferUsageFlags usages[] = {VK_BUFFER_USAGE_VERTEX_BUFFER_BIT, VK_BUFFER_USAGE_INDEX_BUFFER_BIT, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT};
    if (v->atlas_capacity)
        usages[KG_INSTANCE] |= VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT;
    for (unsigned n = 0; n < d->config.frames; n++) {
        kv_frame *f = &v->frames[n];
        for (unsigned k = 0; k < 4; k++) {
            VkDeviceSize bytes = d->frames[n].capacity[k];
            if (k == KG_INSTANCE && v->atlas_capacity) {
                f->atlas_offset = (bytes + 3) & ~(VkDeviceSize)3;
                bytes = f->atlas_offset + v->atlas_capacity * sizeof(VkDrawIndexedIndirectCommand);
            }
            if (!kv_make_buffer(v, &f->streams[k], bytes, usages[k]))
                return 0;
            d->frames[n].staging[k] = f->streams[k].mapped;
        }
        VkCommandPoolCreateInfo pi = {.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT, .queueFamilyIndex = v->family};
        if (!kv_ok(v, vkCreateCommandPool(v->device, &pi, NULL, &f->pool), "create frame command pool"))
            return 0;
        VkCommandBufferAllocateInfo ca = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = f->pool, .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = 1};
        if (!kv_ok(v, vkAllocateCommandBuffers(v->device, &ca, &f->command), "allocate frame command"))
            return 0;
        VkDescriptorPoolSize sizes[] = {{VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, d->config.commands * 4}, {VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, d->config.commands * 8}, {VK_DESCRIPTOR_TYPE_SAMPLER, d->config.commands * 8}};
        VkDescriptorPoolCreateInfo dp = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = d->config.commands, .poolSizeCount = 3, .pPoolSizes = sizes};
        if (!kv_ok(v, vkCreateDescriptorPool(v->device, &dp, NULL, &f->descriptors), "create frame descriptor pool"))
            return 0;
        VkFenceCreateInfo fc = {.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO, .flags = VK_FENCE_CREATE_SIGNALED_BIT};
        if (!kv_ok(v, vkCreateFence(v->device, &fc, NULL, &f->fence), "create frame fence"))
            return 0;
        VkSemaphoreCreateInfo si = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        if (!kv_ok(v, vkCreateSemaphore(v->device, &si, NULL, &f->acquire), "create acquire semaphore"))
            return 0;
        if (d->caps.timestamp_queries) {
            VkQueryPoolCreateInfo qc = {.sType = VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO, .queryType = VK_QUERY_TYPE_TIMESTAMP, .queryCount = 2};
            if (!kv_ok(v, vkCreateQueryPool(v->device, &qc, NULL, &f->queries), "create timestamp pool"))
                return 0;
        }
    }
    snprintf(v->name, sizeof v->name, "Vulkan %u.%u / %s", VK_API_VERSION_MAJOR(v->properties.apiVersion), VK_API_VERSION_MINOR(v->properties.apiVersion), v->properties.deviceName);
    return 1;
}

void kg_set_gl_loader(kg_proc_loader loader) {
    (void)loader;
}

kg_handle kg_open(kg_config config) {
    kg_handle h = kg_cpu_open(config);
    if (!h)
        return 0;
    kg_device *d = kg_device_get(h);
    kv_device *v = calloc(1, sizeof *v);
    if (!v) {
        kg_cpu_close(h);
        kg_last_error = "allocate Vulkan device";
        return 0;
    }
    v->cpu = d;
    v->window = kv_surface.window;
    v->display = kv_surface.display;
    v->window_extent = (VkExtent2D){kv_surface.width ? kv_surface.width : 256,
                                  kv_surface.height ? kv_surface.height : 256};
    v->vsync = kv_surface.vsync;
    kv_devices[d->owner - 1] = v;
    if (!kv_initialize(v)) {
        static char error[1024];
        snprintf(error, sizeof error, "%s", d->error);
        unsigned owner = d->owner;
        if (v->device)
            vkDeviceWaitIdle(v->device);
        kg_cpu_close(h);
        kv_devices[owner - 1] = NULL;
        kv_close_gpu(v);
        kg_last_error = error;
        return 0;
    }
    return h;
}

void kg_close(kg_handle h) {
    kv_device *v = kv_get(h);
    if (!v)
        return;
    unsigned owner = v->cpu->owner;
    if (v->device && vkDeviceWaitIdle(v->device) == VK_SUCCESS)
        kv_save_cache(v);
    kg_cpu_close(h);
    kv_devices[owner - 1] = NULL;
    kv_close_gpu(v);
}

const char *kg_error(kg_handle h) {
    return kg_cpu_error(h);
}

kg_caps kg_get_caps(kg_handle h) {
    return kg_cpu_get_caps(h);
}

kg_stats kg_get_stats(kg_handle h) {
    kv_device *v = kv_get(h);
    if (!v)
        return kg_cpu_get_stats(h);
    kg_poll(v->cpu);
    kg_stats s = kg_cpu_get_stats(h);
    s.in_flight = 0;
    for (unsigned n = 0; n < v->cpu->config.frames; n++)
        s.in_flight += v->frames[n].pending != 0;
    return s;
}

int kg_set_profiling(kg_handle h, int enabled) {
    kv_device *v = kv_get(h);
    if (!v)
        return 0;
    int was = v->cpu->profiling;
    if (!kg_cpu_set_profiling(h, enabled))
        return 0;
    if (was != v->cpu->profiling)
        for (unsigned n = 0; n < v->cpu->config.frames; n++)
            v->frames[n].timestamp = 0;
    return 1;
}

kg_handle kg_buffer(kg_handle h, uint32_t kind, const void *data, uint32_t bytes) {
    kv_device *v = kv_resource_device(h);
    if (!v)
        return 0;
    kg_handle handle = kg_cpu_buffer(h, kind, data, bytes);
    if (!handle)
        return 0;
    kv_resource *r = kv_res(v, kg_resource_get(v->cpu, handle, KG_BUFF, 0), KG_BUFF);
    VkBufferUsageFlags usage = kind == KG_INDEX ? VK_BUFFER_USAGE_INDEX_BUFFER_BIT : kind == KG_UNIFORM ? VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT
                                                                                                        : VK_BUFFER_USAGE_VERTEX_BUFFER_BIT;
    if (!kv_make_buffer(v, &r->buffer, bytes, usage)) {
        kg_cpu_destroy(h, handle);
        return 0;
    }
    if (data)
        memcpy(r->buffer.mapped, data, bytes);
    else
        memset(r->buffer.mapped, 0, bytes);
    if (!kv_flush(v, &r->buffer, 0, bytes)) {
        kg_cpu_destroy(h, handle);
        return 0;
    }
    return handle;
}

kg_handle kg_dynamic_buffer(kg_handle h, const void *data, uint32_t bytes) {
    kv_device *v = kv_resource_device(h);
    if (!v)
        return 0;
    kg_handle handle = kg_cpu_dynamic_buffer(h, data, bytes);
    if (!handle)
        return 0;
    kv_resource *r = kv_res(v, kg_resource_get(v->cpu, handle, KG_BUFF, 0), KG_BUFF);
    for (unsigned slot = 0; slot < v->cpu->config.frames; slot++) {
        kv_buffer *b = &r->dynamic[slot];
        if (!kv_make_buffer(v, b, bytes, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT)) {
            kg_cpu_destroy(h, handle);
            return 0;
        }
        if (data) memcpy(b->mapped, data, bytes);
        else memset(b->mapped, 0, bytes);
        if (!kv_flush(v, b, 0, bytes)) {
            kg_cpu_destroy(h, handle);
            return 0;
        }
    }
    return handle;
}

int kg_write_buffer(kg_handle h, kg_handle handle, uint32_t offset, const void *data, uint32_t bytes) {
    return kg_cpu_write_buffer(h, handle, offset, data, bytes);
}

static int kv_dynamic_ready(kv_device *v) {
    unsigned slot = v->cpu->slot;
    while (v->cpu->dirty[slot]) {
        kg_dynamic *dynamic = v->cpu->dirty[slot];
        unsigned n = dynamic->index;
        kv_buffer *b = &v->resources[KG_BUFF][n].dynamic[slot];
        uint32_t first = UINT32_MAX, end = 0;
        for (unsigned r = 0; r < dynamic->count[slot]; r++) {
            kg_dirty_range range = dynamic->ranges[slot][r];
            if (first > range.begin) first = range.begin;
            if (end < range.end) end = range.end;
            memcpy((unsigned char *)b->mapped + range.begin, dynamic->data + range.begin, range.end - range.begin);
        }
        if (!kv_flush(v, b, first, end)) return 0;
        kg_dirty_remove(dynamic, slot);
    }
    return 1;
}

kg_handle kg_texture(kg_handle h, uint32_t width, uint32_t height, uint32_t format, const void *pixels, uint32_t bytes, uint32_t mipmaps) {
    kv_device *v = kv_resource_device(h);
    if (!v)
        return 0;
    if (format == KG_DEPTH24 && !v->precise_depth) {
        kg_fail(v->cpu, "no sampleable high precision depth format");
        return 0;
    }
    kg_handle handle = kg_cpu_texture(h, width, height, format, pixels, bytes, mipmaps);
    if (!handle)
        return 0;
    kv_resource *r = kv_res(v, kg_resource_get(v->cpu, handle, KG_TEX, 0), KG_TEX);
    uint32_t levels = 1;
    if (mipmaps) {
        for (uint32_t k = width > height ? width : height; k > 1; k /= 2)
            levels++;
    }
    VkFormat vf = format == KG_DEPTH24 ? v->precise_depth : kv_format(format);
    VkFormatProperties props;
    vkGetPhysicalDeviceFormatProperties(v->physical, vf, &props);
    if (mipmaps && !(props.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT)) {
        kg_fail(v->cpu, "format has no linear mipmap blit");
        kg_cpu_destroy(h, handle);
        return 0;
    }
    VkImageUsageFlags usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | (kg_is_depth_format(format) ? VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT : VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT);
    if (!kv_make_image(v, &r->image, width, height, levels, vf, usage) || !kv_upload_image(v, &r->image, pixels, bytes, 1, 0, NULL)) {
        kg_cpu_destroy(h, handle);
        return 0;
    }
    return handle;
}

kg_handle kg_texture_chunk(kg_handle h, kg_handle previous, uint32_t w, uint32_t height, uint32_t mipmaps, uint32_t offset,
                           const void *pixels, uint32_t bytes) {
    kv_device *v = kv_resource_device(h);
    if (!v)
        return 0;
    kg_upload_plan plan;
    kg_handle handle = kg_plan_upload(kg_device_get(h), previous, w, height, mipmaps, offset, pixels, bytes, &plan);
    if (!handle)
        return 0;
    kv_resource *r = kv_res(v, plan.texture, KG_TEX);
    VkImageUsageFlags usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    if ((!previous && !kv_make_image(v, &r->image, w, height, plan.levels, VK_FORMAT_R8G8B8A8_UNORM, usage)) ||
        !kv_upload_image(v, &r->image, pixels, bytes, plan.levels, 0, &plan)) {
        if (!previous)
            kg_cpu_destroy(h, handle);
        return 0;
    }
    kg_commit_upload(v->cpu, &plan, bytes);
    return handle;
}

kg_handle kg_compressed_texture(kg_handle h, uint32_t width, uint32_t height, uint32_t format, const void *pixels, uint32_t bytes, uint32_t levels) {
    kv_device *v = kv_resource_device(h);
    if (!v)
        return 0;
    kg_handle handle = kg_cpu_compressed_texture(h, width, height, format, pixels, bytes, levels);
    if (!handle)
        return 0;
    kv_resource *r = kv_res(v, kg_resource_get(v->cpu, handle, KG_TEX, 0), KG_TEX);
    uint32_t block = format == KG_ASTC6 ? 6 : format == KG_ASTC8 ? 8
                                                                 : 4;
    if (!kv_make_image(v, &r->image, width, height, levels, kv_format(format), VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT) || !kv_upload_image(v, &r->image, pixels, bytes, levels, block, NULL)) {
        kg_cpu_destroy(h, handle);
        return 0;
    }
    return handle;
}

kg_handle kg_sampler(kg_handle h, uint32_t linear, uint32_t repeat, uint32_t mipmaps) {
    kv_device *v = kv_resource_device(h);
    if (!v)
        return 0;
    kg_handle handle = kg_cpu_sampler(h, linear, repeat, mipmaps);
    if (!handle)
        return 0;
    kv_resource *r = kv_res(v, kg_resource_get(v->cpu, handle, KG_SAMP, 0), KG_SAMP);
    VkSamplerCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .magFilter = linear ? VK_FILTER_LINEAR : VK_FILTER_NEAREST, .minFilter = linear ? VK_FILTER_LINEAR : VK_FILTER_NEAREST, .mipmapMode = linear ? VK_SAMPLER_MIPMAP_MODE_LINEAR : VK_SAMPLER_MIPMAP_MODE_NEAREST, .addressModeU = repeat ? VK_SAMPLER_ADDRESS_MODE_REPEAT : VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, .addressModeV = repeat ? VK_SAMPLER_ADDRESS_MODE_REPEAT : VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, .addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, .maxLod = mipmaps ? VK_LOD_CLAMP_NONE : 0};
    if (!kv_ok(v, vkCreateSampler(v->device, &ci, NULL, &r->sampler), "create sampler")) {
        kg_cpu_destroy(h, handle);
        return 0;
    }
    return handle;
}

static VkFormat kv_attribute(const kg_attr *a) {
    static const VkFormat formats[4][4] = {{VK_FORMAT_R32_SFLOAT, VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32B32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT}, {VK_FORMAT_R16_SFLOAT, VK_FORMAT_R16G16_SFLOAT, VK_FORMAT_R16G16B16_SFLOAT, VK_FORMAT_R16G16B16A16_SFLOAT}, {VK_FORMAT_R8_UNORM, VK_FORMAT_R8G8_UNORM, VK_FORMAT_R8G8B8_UNORM, VK_FORMAT_R8G8B8A8_UNORM}, {VK_FORMAT_R32_UINT, VK_FORMAT_R32G32_UINT, VK_FORMAT_R32G32B32_UINT, VK_FORMAT_R32G32B32A32_UINT}};
    return formats[a->format][a->components - 1];
}

/* Create variants when their first compatible render target is made.
 * All work happens between frames. Retaining the two modules lets a program
 * outlive the source SPIR-V without re-reading the caller's strings. */
static int kv_pipeline_variant(kv_device *v, kv_resource *r, const kg_pipeline_desc *desc, unsigned fmt, unsigned depth) {
    VkPipeline *out = &r->pipelines[fmt * KV_DEPTH_MODES + depth];
    if (*out)
        return 1;
    if (!kv_ensure_cache(v))
        return 0;
    const VkShaderModule *modules = r->modules;
    VkPipelineShaderStageCreateInfo stages[2] = {{.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_VERTEX_BIT, .module = modules[0], .pName = "main"}, {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_FRAGMENT_BIT, .module = modules[1], .pName = "main"}};
    VkVertexInputBindingDescription vb[2] = {{0, desc->stride, VK_VERTEX_INPUT_RATE_VERTEX}, {1, desc->instance_stride, VK_VERTEX_INPUT_RATE_INSTANCE}};
    VkVertexInputAttributeDescription attrs[16];
    for (unsigned n = 0; n < desc->attr_count; n++)
        attrs[n] = (VkVertexInputAttributeDescription){desc->attrs[n].location, desc->attrs[n].instance ? 1 : 0, kv_attribute(&desc->attrs[n]), desc->attrs[n].offset};
    VkPipelineVertexInputStateCreateInfo vi = {.sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO, .vertexBindingDescriptionCount = desc->instance_stride ? 2 : 1, .pVertexBindingDescriptions = vb, .vertexAttributeDescriptionCount = desc->attr_count, .pVertexAttributeDescriptions = attrs};
    VkPipelineInputAssemblyStateCreateInfo ia = {.sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO, .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST};
    VkPipelineViewportStateCreateInfo vp = {.sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO, .viewportCount = 1, .scissorCount = 1};
    VkPipelineRasterizationStateCreateInfo rs = {.sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .polygonMode = VK_POLYGON_MODE_FILL, .cullMode = desc->cull == KG_CULL_BACK ? VK_CULL_MODE_BACK_BIT : desc->cull == KG_CULL_FRONT ? VK_CULL_MODE_FRONT_BIT
                                                                                                                                                                                                                                                        : VK_CULL_MODE_NONE,
                                                 .frontFace = VK_FRONT_FACE_COUNTER_CLOCKWISE,
                                                 .lineWidth = 1};
    VkPipelineMultisampleStateCreateInfo ms = {.sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT};
    VkPipelineDepthStencilStateCreateInfo zs = {.sType = VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO, .depthTestEnable = desc->depth_test, .depthWriteEnable = desc->depth_write, .depthCompareOp = VK_COMPARE_OP_LESS_OR_EQUAL};
    VkPipelineColorBlendAttachmentState blend = {.blendEnable = desc->blend != KG_OPAQUE, .srcColorBlendFactor = (desc->blend == KG_MULTIPLY || desc->blend == KG_LIGHT) ? VK_BLEND_FACTOR_DST_COLOR : VK_BLEND_FACTOR_SRC_ALPHA, .dstColorBlendFactor = (desc->blend == KG_ADD || desc->blend == KG_LIGHT) ? VK_BLEND_FACTOR_ONE : desc->blend == KG_MULTIPLY ? VK_BLEND_FACTOR_ZERO
                                                                                                                                                                                                                                                                                                                                                               : VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
                                                 .colorBlendOp = VK_BLEND_OP_ADD,
                                                 .srcAlphaBlendFactor = desc->blend >= KG_ADD ? VK_BLEND_FACTOR_ZERO : VK_BLEND_FACTOR_ONE,
                                                 .dstAlphaBlendFactor = desc->blend >= KG_ADD ? VK_BLEND_FACTOR_ONE : VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
                                                 .alphaBlendOp = VK_BLEND_OP_ADD,
                                                 .colorWriteMask = 15};
    VkPipelineColorBlendStateCreateInfo bs = {.sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, .attachmentCount = 1, .pAttachments = &blend};
    VkDynamicState dynamics[] = {VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR};
    VkPipelineDynamicStateCreateInfo dy = {.sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO, .dynamicStateCount = 2, .pDynamicStates = dynamics};
    VkGraphicsPipelineCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, .stageCount = 2, .pStages = stages, .pVertexInputState = &vi, .pInputAssemblyState = &ia, .pViewportState = &vp, .pRasterizationState = &rs, .pMultisampleState = &ms, .pDepthStencilState = &zs, .pColorBlendState = &bs, .pDynamicState = &dy, .layout = r->layout, .renderPass = v->passes[fmt][depth][0]};
    return kv_ok(v, vkCreateGraphicsPipelines(v->device, v->cache, 1, &ci, NULL, out), "create graphics pipeline");
}

static int kv_register_target(kv_device *v, unsigned fmt, unsigned depth) {
    unsigned bit = 1u << (fmt * KV_DEPTH_MODES + depth);
    if (v->target_formats & bit)
        return 1;
    if (!kv_prepare_passes(v, fmt, depth))
        return 0;
    for (unsigned n = 0; n < v->cpu->config.resources; n++) {
        kg_resource *cpu = &v->cpu->resources[KG_PIPE][n];
        if (cpu->live && !kv_pipeline_variant(v, &v->resources[KG_PIPE][n], &cpu->pipeline, fmt, depth))
            return 0;
    }
    v->target_formats |= bit;
    return 1;
}

kg_handle kg_pipeline(kg_handle h, const kg_pipeline_desc *desc) {
    kv_device *v = kv_resource_device(h);
    if (!v)
        return 0;
    kg_handle handle = kg_cpu_pipeline(h, desc);
    if (!handle)
        return 0;
    kg_resource *cpu = kg_resource_get(v->cpu, handle, KG_PIPE, 0);
    kv_resource *r = kv_res(v, cpu, KG_PIPE);
    const char *code[] = {desc->vertex, desc->fragment};
    uint32_t sizes[] = {desc->vertex_len, desc->fragment_len};
    int ok = 0;
    for (unsigned n = 0; n < 2; n++) {
        uint32_t magic = 0;
        if (sizes[n] >= 4)
            memcpy(&magic, code[n], 4);
        if (sizes[n] < 20 || sizes[n] % 4 || magic != 0x07230203) {
            kg_fail(v->cpu, "Vulkan pipeline requires precompiled SPIR-V");
            goto done;
        }
        /* embed strings are not guaranteed aligned to uint32_t. */
        uint32_t *aligned = malloc(sizes[n]);
        if (!aligned) {
            kg_fail(v->cpu, "allocate SPIR-V alignment copy");
            goto done;
        }
        memcpy(aligned, code[n], sizes[n]);
        VkShaderModuleCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = sizes[n], .pCode = aligned};
        VkResult result = vkCreateShaderModule(v->device, &ci, NULL, &r->modules[n]);
        free(aligned);
        if (!kv_ok(v, result, "create SPIR-V shader"))
            goto done;
    }
    VkDescriptorSetLayoutBinding bindings[20];
    unsigned bn = 0;
    for (unsigned i = 0; i < desc->block_count; i++) {
        bindings[bn++] = (VkDescriptorSetLayoutBinding){.binding = desc->blocks[i].slot, .descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, .descriptorCount = 1, .stageFlags = VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT};
        cpu->uniform_min[desc->blocks[i].slot] = 16;
    }
    for (unsigned i = 0; i < desc->binding_count; i++) {
        unsigned slots[] = {desc->bindings[i].texture_slot, desc->bindings[i].sampler_slot};
        VkDescriptorType types[] = {VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, VK_DESCRIPTOR_TYPE_SAMPLER};
        for (unsigned k = 0; k < 2; k++) {
            int found = 0;
            for (unsigned j = 0; j < bn; j++)
                if (bindings[j].binding == slots[k]) {
                    if (bindings[j].descriptorType != types[k]) {
                        kg_fail(v->cpu, "Vulkan descriptor bindings overlap");
                        goto done;
                    }
                    found = 1;
                }
            if (!found)
                bindings[bn++] = (VkDescriptorSetLayoutBinding){.binding = slots[k], .descriptorType = types[k], .descriptorCount = 1, .stageFlags = VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT};
        }
    }
    VkDescriptorSetLayoutCreateInfo di = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = bn, .pBindings = bindings};
    if (!kv_ok(v, vkCreateDescriptorSetLayout(v->device, &di, NULL, &r->descriptors), "create descriptor layout"))
        goto done;
    VkPipelineLayoutCreateInfo li = {.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &r->descriptors};
    if (!kv_ok(v, vkCreatePipelineLayout(v->device, &li, NULL, &r->layout), "create pipeline layout"))
        goto done;
    /* The default framebuffer exists before the first user target. */
    v->target_formats |= 1u << (3 * KV_DEPTH_MODES + kv_first_depth(v, 3));
    for (unsigned n = 0; n < KV_PIPELINES; n++)
        if ((v->target_formats & (1u << n)) && !kv_pipeline_variant(v, r, desc, n / KV_DEPTH_MODES, n % KV_DEPTH_MODES))
            goto done;
    ok = 1;
done:
    if (!ok) {
        kg_cpu_destroy(h, handle);
        return 0;
    }
    return handle;
}

kg_handle kg_target(kg_handle h, kg_handle color, kg_handle depth) {
    kv_device *v = kv_resource_device(h);
    if (!v)
        return 0;
    kg_handle handle = kg_cpu_target(h, color, depth);
    if (!handle)
        return 0;
    kv_resource *r = kv_res(v, kg_resource_get(v->cpu, handle, KG_TARGET, 0), KG_TARGET), *c = kv_res(v, kg_resource_get(v->cpu, color, KG_TEX, 0), KG_TEX), *z = depth ? kv_res(v, kg_resource_get(v->cpu, depth, KG_TEX, 0), KG_TEX) : NULL;
    VkImageView attachment = kv_attachment_view(v, &c->image);
    unsigned fmt = kv_format_index(c->image.format);
    if (!attachment || !kv_register_target(v, fmt, kv_depth_index(z ? &z->image : NULL)) ||
        !kv_framebuffer(v, &r->framebuffer, attachment, z ? &z->image : NULL, c->image.width, c->image.height, fmt)) {
        kg_cpu_destroy(h, handle);
        return 0;
    }
    return handle;
}

int kg_destroy(kg_handle h, kg_handle resource) {
    return kg_cpu_destroy(h, resource);
}

uint32_t kg_upload(kg_handle h, uint32_t kind, const void *data, uint32_t bytes) {
    return kg_cpu_upload(h, kind, data, bytes);
}

int kg_begin_pass(kg_handle h, const kg_pass *pass) {
    kv_device *v = kv_get(h);
    // Rotation: the app may size a frame for the new orientation one frame
    // before the swapchain is recreated. That transient frame is clipped to
    // the current surface instead of failing the whole renderer.
    if (v && pass && !pass->target && (pass->width > v->width || pass->height > v->height)) {
        if (!v->width || !v->height)
            return kg_fail(v->cpu, "pass dimensions exceed Vulkan surface");
        kg_pass clipped = *pass;
        if (clipped.width > v->width)
            clipped.width = v->width;
        if (clipped.height > v->height)
            clipped.height = v->height;
        return kg_cpu_begin_pass(h, &clipped);
    }
    return kg_cpu_begin_pass(h, pass);
}

int kg_draw_command(kg_handle h, const kg_draw *draw) {
    return kg_cpu_draw_command(h, draw);
}

int kg_end_pass(kg_handle h) {
    return kg_cpu_end_pass(h);
}

int kg_begin_frame(kg_handle h) {
    kv_device *v = kv_get(h);
    if (!v)
        return -1;
    kg_device *d = v->cpu;
    /* Validate before acquiring: a second begin must never signal a frame's
     * still-owned acquire semaphore or consume another swapchain image. */
    if (d->recording || d->lost)
        return kg_cpu_begin_frame(h);
    if (!kg_poll(d))
        return -1;
    kv_frame *f = &v->frames[d->slot];
    if (f->pending) {
        d->stats.busy_frames++;
        return 0;
    }
    if (v->recreate && !kg_vk_resize(v->window, v->window_extent.width, v->window_extent.height))
        return -1;
    if (!v->image_count) {
        d->stats.busy_frames++;
        return 0;
    }
    if (v->swapchain) {
        VkResult r = vkAcquireNextImageKHR(v->device, v->swapchain, 0, f->acquire, VK_NULL_HANDLE, &f->image);
        if (r == VK_NOT_READY || r == VK_TIMEOUT) {
            d->stats.busy_frames++;
            return 0;
        }
        if (r == VK_ERROR_OUT_OF_DATE_KHR) {
            v->recreate = 1;
            if (!kg_vk_resize(v->window, v->window_extent.width, v->window_extent.height))
                return -1;
            d->stats.busy_frames++;
            return 0;
        }
        if (r != VK_SUCCESS && r != VK_SUBOPTIMAL_KHR) {
            kv_error(v, "acquire image", r);
            return -1;
        }
        f->acquired = 1;
        if (r == VK_SUBOPTIMAL_KHR && !v->rotated)
            v->recreate = 1;
    } else
        f->image = 0;
    v->visibility_work = NULL;
    v->visibility_epoch++;
    return kg_record_frame(d);
}

static VkBuffer kv_vertex_buffer(kv_device *v, kv_frame *f, kg_handle handle, unsigned kind) {
    if (!handle) return f->streams[kind].buffer;
    kg_resource *cpu = kg_resource_get(v->cpu, handle, KG_BUFF, 1);
    kv_resource *r = kv_res(v, cpu, KG_BUFF);
    return cpu->dynamic ? r->dynamic[v->cpu->slot].buffer : r->buffer.buffer;
}

typedef struct kv_draw_state {
    VkBuffer vertices[2], index;
    VkDeviceSize offsets[2], index_offset;
    unsigned vertex_count;
    VkIndexType index_type;
    VkDescriptorSet descriptors;
    VkPipelineLayout layout;
    uint32_t dynamic[4], dynamic_count;
    VkRect2D scissor;
    uint32_t viewport_width, viewport_height;
    int scissor_valid;
} kv_draw_state;

static void kv_bind_descriptors(kv_device *v, kv_frame *f, kv_resource *pipeline, kv_draw_state *state,
                                VkDescriptorSet set, unsigned count, const uint32_t *offsets) {
    if (state->descriptors == set && state->layout == pipeline->layout && state->dynamic_count == count &&
        !memcmp(state->dynamic, offsets, count * sizeof *offsets))
        return;
    vkCmdBindDescriptorSets(f->command, VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline->layout, 0, 1, &set, count, offsets);
    state->descriptors = set;
    state->layout = pipeline->layout;
    state->dynamic_count = count;
    memcpy(state->dynamic, offsets, count * sizeof *offsets);
    v->cpu->stats.state_changes++;
}

static int kv_descriptors(kv_device *v, kv_frame *f, const kg_pipeline_desc *p, kv_resource *pipeline,
                          const kg_draw *draw, kv_draw_state *state) {
    kg_handle textures[8] = {0}, samplers[8] = {0};
    uint32_t sizes[4] = {0}, dynamic[4];
    unsigned dn = 0;
    uint32_t hash = (uint32_t)draw->pipeline ^ (uint32_t)(draw->pipeline >> 32);
    for (unsigned slot = 0; slot < 4; slot++)
        for (unsigned n = 0; n < p->block_count; n++)
            if (p->blocks[n].slot == slot) {
                sizes[slot] = draw->uniform_sizes[slot];
                dynamic[dn++] = draw->uniform_offsets[slot];
                hash = (hash ^ sizes[slot]) * 16777619u;
            }
    for (unsigned n = 0; n < p->binding_count; n++) {
        unsigned ts = p->bindings[n].texture_slot, ss = p->bindings[n].sampler_slot;
        textures[ts] = draw->textures[ts];
        samplers[ss] = draw->samplers[ss];
        hash = (hash ^ (uint32_t)textures[ts]) * 16777619u;
        hash = (hash ^ (uint32_t)(textures[ts] >> 32)) * 16777619u;
        hash = (hash ^ (uint32_t)samplers[ss]) * 16777619u;
        hash = (hash ^ (uint32_t)(samplers[ss] >> 32)) * 16777619u;
    }
    hash ^= hash >> 16;
    hash *= 0x7feb352du;
    hash ^= hash >> 15;
    unsigned primary = hash & 63, group = primary >> 2, empty = 64;
    for (unsigned probe = 0; probe < 4; probe++) {
        unsigned slot = (primary & ~3u) | ((primary + probe) & 3u);
        if (f->bindings[slot].pipeline == draw->pipeline &&
            !memcmp(f->bindings[slot].sizes, sizes, sizeof sizes) &&
            !memcmp(f->bindings[slot].textures, textures, sizeof textures) &&
            !memcmp(f->bindings[slot].samplers, samplers, sizeof samplers)) {
            kv_bind_descriptors(v, f, pipeline, state, f->bindings[slot].set, dn, dynamic);
            return 1;
        }
        if (!f->bindings[slot].pipeline && empty == 64)
            empty = slot;
    }
    /* Keep the old primary position as the first probe on ordinary hits. Four
     * colliding keys can coexist without growing the 64-entry lookup. Eviction
     * changes CPU metadata only; the pool retains referenced immutable sets. */
    unsigned cached = empty < 64 ? empty : ((primary & ~3u) | f->binding_next[group]);
    VkDescriptorSet set;
    VkDescriptorSetAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
                                      .descriptorPool = f->descriptors,
                                      .descriptorSetCount = 1,
                                      .pSetLayouts = &pipeline->descriptors};
    if (!kv_ok(v, vkAllocateDescriptorSets(v->device, &ai, &set), "allocate frame descriptor set"))
        return 0;
    f->descriptor_count++;
    pipeline->descriptor_generation = v->binding_epoch + 1;
    f->binding_next[group] = ((cached & 3) + 1) & 3;
    VkWriteDescriptorSet writes[20];
    VkDescriptorBufferInfo buffers[4];
    VkDescriptorImageInfo images[16];
    unsigned wn = 0, in = 0;
    dn = 0;
    uint32_t seen = 0;
    /* Dynamic offsets are ordered by binding number, independent of caller order. */
    for (unsigned slot = 0; slot < 4; slot++)
        for (unsigned n = 0; n < p->block_count; n++)
            if (p->blocks[n].slot == slot) {
                buffers[dn] = (VkDescriptorBufferInfo){f->streams[KG_UNIFORM].buffer, 0, draw->uniform_sizes[slot]};
                dynamic[dn] = draw->uniform_offsets[slot];
                writes[wn++] = (VkWriteDescriptorSet){.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
                                                      .dstSet = set,
                                                      .dstBinding = slot,
                                                      .descriptorCount = 1,
                                                      .descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC,
                                                      .pBufferInfo = &buffers[dn++]};
            }
    for (unsigned n = 0; n < p->binding_count; n++) {
        unsigned ts = p->bindings[n].texture_slot, ss = p->bindings[n].sampler_slot;
        if (!(seen & (1u << ts))) {
            kv_resource *t = kv_res(v, kg_resource_get(v->cpu, draw->textures[ts], KG_TEX, 1), KG_TEX);
            t->descriptor_generation = pipeline->descriptor_generation;
            images[in] = (VkDescriptorImageInfo){.imageView = t->image.view,
                                                 .imageLayout = kv_aspect(t->image.format) == VK_IMAGE_ASPECT_DEPTH_BIT
                                                                    ? VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL
                                                                    : VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
            writes[wn++] = (VkWriteDescriptorSet){.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
                                                  .dstSet = set,
                                                  .dstBinding = ts,
                                                  .descriptorCount = 1,
                                                  .descriptorType = VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE,
                                                  .pImageInfo = &images[in++]};
            seen |= 1u << ts;
        }
        if (!(seen & (1u << (ss + 8)))) {
            kv_resource *s = kv_res(v, kg_resource_get(v->cpu, draw->samplers[ss], KG_SAMP, 1), KG_SAMP);
            s->descriptor_generation = pipeline->descriptor_generation;
            images[in] = (VkDescriptorImageInfo){.sampler = s->sampler};
            writes[wn++] = (VkWriteDescriptorSet){.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
                                                  .dstSet = set,
                                                  .dstBinding = ss,
                                                  .descriptorCount = 1,
                                                  .descriptorType = VK_DESCRIPTOR_TYPE_SAMPLER,
                                                  .pImageInfo = &images[in++]};
            seen |= 1u << (ss + 8);
        }
    }
    if (wn)
        vkUpdateDescriptorSets(v->device, wn, writes, 0, NULL);
    f->bindings[cached].pipeline = draw->pipeline;
    memcpy(f->bindings[cached].textures, textures, sizeof textures);
    memcpy(f->bindings[cached].samplers, samplers, sizeof samplers);
    memcpy(f->bindings[cached].sizes, sizes, sizeof sizes);
    f->bindings[cached].set = set;
    kv_bind_descriptors(v, f, pipeline, state, set, dn, dynamic);
    return 1;
}

/* Initialize only at the first surface pass after creation or resize.
 * Most passes already clear depth. LOAD previously saw a depth image
 * prefilled with 1 by a separate queue submission for each back buffer.
 * A partial first pass must leave that same value outside its viewport. */
static void kv_first_surface_depth(kv_device *v, VkCommandBuffer cmd, uint32_t image, kg_pass *pass) {
    kv_barrier(cmd, v->depths[image].image, VK_IMAGE_ASPECT_DEPTH_BIT, 0, 1, VK_IMAGE_LAYOUT_UNDEFINED,
               VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL, 0,
               VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT | VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT);
    if (pass->width == v->width && pass->height == v->height) {
        if (pass->depth_load == KG_LOAD) {
            pass->depth_load = KG_CLEAR;
            pass->depth = 1;
        }
        return;
    }
    kg_pass seed = {.color_load = KG_LOAD, .color_store = KG_STORE, .depth_load = KG_CLEAR, .depth_store = KG_STORE};
    VkClearValue clear[2] = {0};
    clear[1].depthStencil.depth = 1.f;
    unsigned depth = kv_depth_index(&v->depths[image]);
    VkRenderPassBeginInfo ri = {.sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
                                .renderPass = v->passes[3][depth][kv_pass_index(&seed, depth)],
                                .framebuffer = v->framebuffers[image], .renderArea = {{0, 0}, {v->width, v->height}},
                                .clearValueCount = 2, .pClearValues = clear};
    vkCmdBeginRenderPass(cmd, &ri, VK_SUBPASS_CONTENTS_INLINE);
    vkCmdEndRenderPass(cmd);
}

/* Turn adjacent ranges in one vertex/index atlas into a native indirect
 * draw. The producer must opt in. VertexIndex, InstanceIndex, base offsets
 * and DrawIndex would otherwise be observable by a custom shader.
 * Input order is already final. Never cross a pass, blend, meshlet
 * dispatch, descriptor, dynamic uniform or scissor change. */
static int kv_atlas_draw(const kg_command *c, const kg_pipeline_desc *p) {
    const kg_draw *d = &c->draw;
    if (c->kind != 2 || c->indirect || !d->reorderable || !d->independent_ids ||
        !d->vertices || !d->indices || !d->index_size || !p->stride || !p->instance_stride ||
        d->vertex_offset % p->stride || d->index_offset % d->index_size)
        return 0;
    return (uint64_t)(d->vertex_offset / p->stride) + d->vertex_count <= INT32_MAX &&
           (uint64_t)(d->index_offset / d->index_size) + d->count <= UINT32_MAX &&
           (uint64_t)(d->instance_offset / p->instance_stride) + d->instance_count <= UINT32_MAX;
}

static int kv_same_atlas(const kg_draw *a, const kg_draw *b, uint32_t stride) {
    return a->pipeline == b->pipeline && a->vertices == b->vertices && a->indices == b->indices &&
           a->index_size == b->index_size && a->instances == b->instances &&
           a->instance_offset % stride == b->instance_offset % stride &&
           !memcmp(a->textures, b->textures, sizeof a->textures) &&
           !memcmp(a->samplers, b->samplers, sizeof a->samplers) &&
           !memcmp(a->uniform_offsets, b->uniform_offsets, sizeof a->uniform_offsets) &&
           !memcmp(a->uniform_sizes, b->uniform_sizes, sizeof a->uniform_sizes) &&
           !memcmp(a->scissor, b->scissor, sizeof a->scissor);
}

/* The end of the existing mapped stream is private to this flight slot.
 * It shares its fence and host visibility with the instance data. Keep the
 * public upload capacity unchanged. Runs shorter than three use direct
 * draws and cost no indirect bytes. */
static uint32_t kv_atlas_run(kv_device *v, kv_frame *f, const kg_frame *cpu, unsigned n,
                             const kg_pipeline_desc *p) {
    uint32_t room = v->atlas_capacity - f->atlas_used;
    if (room > v->properties.limits.maxDrawIndirectCount)
        room = v->properties.limits.maxDrawIndirectCount;
    if (room > cpu->count - n)
        room = cpu->count - n;
    const kg_command *first = &cpu->commands[cpu->order[n]];
    if (room < 3 || !kv_atlas_draw(first, p))
        return 0;
    uint32_t run = 1;
    while (run < room) {
        const kg_command *next = &cpu->commands[cpu->order[n + run]];
        if (!kv_atlas_draw(next, p) || !kv_same_atlas(&first->draw, &next->draw, p->instance_stride))
            break;
        ++run;
    }
    if (run < 3)
        return 0;
    unsigned char *dst = (unsigned char *)f->streams[KG_INSTANCE].mapped + f->atlas_offset;
    for (uint32_t j = 0; j < run; ++j) {
        const kg_draw *d = &cpu->commands[cpu->order[n + j]].draw;
        VkDrawIndexedIndirectCommand cmd = {
            .indexCount = d->count, .instanceCount = d->instance_count ? d->instance_count : 1,
            .firstIndex = d->index_offset / d->index_size,
            .vertexOffset = (int32_t)(d->vertex_offset / p->stride),
            .firstInstance = d->instance_offset / p->instance_stride};
        memcpy(dst + (f->atlas_used + j) * sizeof cmd, &cmd, sizeof cmd);
    }
    return run;
}

static int kv_record(kv_device *v, kv_frame *f, kg_frame *cpu, int cancelled, int *depth_ready) {
    if (!kv_ok(v, vkResetCommandPool(v->device, f->pool, 0), "reset command pool"))
        return 0;
    /* Reserve the worst-case number of new sets before recording. Never reset
     * a pool midway through a command buffer that already references its sets. */
    if (f->binding_epoch != v->binding_epoch || cpu->count > v->cpu->config.commands - f->descriptor_count) {
        if (!kv_ok(v, vkResetDescriptorPool(v->device, f->descriptors, 0), "reset descriptor pool"))
            return 0;
        memset(f->bindings, 0, sizeof f->bindings);
        memset(f->binding_next, 0, sizeof f->binding_next);
        f->descriptor_count = 0;
        f->binding_epoch = v->binding_epoch;
    }
    VkCommandBufferBeginInfo bi = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    if (!kv_ok(v, vkBeginCommandBuffer(f->command, &bi), "begin frame command"))
        return 0;
    f->timestamp = !cancelled && v->cpu->profiling && f->queries;
    if (f->timestamp) {
        vkCmdResetQueryPool(f->command, f->queries, 0, 2);
        vkCmdWriteTimestamp(f->command, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, f->queries, 0);
    }
    if (!cancelled && v->visibility_work)
        kv_dispatch_visibility(v, f->command);
    uint32_t image = f->image;
    kv_barrier(f->command, v->images[image].image, VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, v->initialized[image] ? (v->swapchain ? VK_IMAGE_LAYOUT_PRESENT_SRC_KHR : VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL) : VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, v->initialized[image] ? VK_ACCESS_MEMORY_READ_BIT : 0, VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT);
    unsigned fmt = 3, depth = 1;
    f->atlas_used = f->atlas_saved = 0;
    kg_pass pass = {0};
    kg_handle bound_pipeline = 0;
    unsigned bound_variant = UINT32_MAX;
    kv_draw_state state = {0};
    if (!cancelled)
        for (unsigned n = 0; n < cpu->count; n++) {
            kg_command *c = &cpu->commands[cpu->order[n]];
            if (c->kind == 1) {
                pass = c->pass;
                VkFramebuffer fb = v->framebuffers[image];
                fmt = 3;
                depth = kv_depth_index(&v->depths[image]);
                if (pass.target) {
                    kg_resource *target = kg_resource_get(v->cpu, pass.target, KG_TARGET, 1);
                    kv_resource *t = kv_res(v, target, KG_TARGET);
                    kv_resource *color = kv_res(v, kg_resource_get(v->cpu, target->color, KG_TEX, 1), KG_TEX);
                    fb = t->framebuffer;
                    fmt = kv_format_index(color->image.format);
                    depth = target->depth ? kv_depth_index(&kv_res(v, kg_resource_get(v->cpu, target->depth, KG_TEX, 1), KG_TEX)->image) : 0;
                } else if (!*depth_ready) {
                    kv_first_surface_depth(v, f->command, image, &pass);
                    *depth_ready = 1;
                }
                VkClearValue clear[2];
                memset(clear, 0, sizeof clear);
                memcpy(clear[0].color.float32, pass.color, sizeof pass.color);
                clear[1].depthStencil.depth = pass.depth;
                VkRenderPassBeginInfo ri = {.sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO, .renderPass = v->passes[fmt][depth][kv_pass_index(&pass, depth)], .framebuffer = fb, .renderArea = {{0, 0}, {pass.width, pass.height}}, .clearValueCount = depth ? 2 : 1, .pClearValues = clear};
                vkCmdBeginRenderPass(f->command, &ri, VK_SUBPASS_CONTENTS_INLINE);
                /* Begin/end render pass preserve graphics bindings and dynamic
             * state. The command buffer starts fresh; target compatibility is
             * checked by fmt/depth below, independently of its framebuffer. */
                v->cpu->stats.state_changes++;
                if (state.viewport_width != pass.width || state.viewport_height != pass.height) {
                    VkViewport viewport = {0, (float)pass.height, (float)pass.width, -(float)pass.height, 0, 1};
                    vkCmdSetViewport(f->command, 0, 1, &viewport);
                    state.viewport_width = pass.width;
                    state.viewport_height = pass.height;
                    v->cpu->stats.state_changes++;
                }
            } else if (c->kind == 3)
                vkCmdEndRenderPass(f->command);
            else if (c->kind == 2) {
                kg_draw *draw = &c->draw;
                kg_resource *p = kg_resource_get(v->cpu, draw->pipeline, KG_PIPE, 1);
                kv_resource *pipeline = kv_res(v, p, KG_PIPE);
                unsigned variant = fmt * KV_DEPTH_MODES + depth;
                if (bound_pipeline != draw->pipeline || bound_variant != variant) {
                    vkCmdBindPipeline(f->command, VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline->pipelines[variant]);
                    bound_pipeline = draw->pipeline;
                    bound_variant = variant;
                    v->cpu->stats.state_changes++;
                }
                VkBuffer buffers[] = {kv_vertex_buffer(v, f, draw->vertices, KG_VERTEX), kv_vertex_buffer(v, f, draw->instances, KG_INSTANCE)};
                VkDeviceSize offsets[] = {draw->vertex_offset, draw->instance_offset};
                uint32_t run = v->atlas_capacity ? kv_atlas_run(v, f, cpu, n, &p->pipeline) : 0;
                if (run) {
                    offsets[0] = 0;
                    offsets[1] %= p->pipeline.instance_stride;
                }
                unsigned vertex_count = p->pipeline.instance_stride ? 2 : 1;
                if (state.vertex_count != vertex_count || memcmp(state.vertices, buffers, vertex_count * sizeof *buffers) || memcmp(state.offsets, offsets, vertex_count * sizeof *offsets)) {
                    vkCmdBindVertexBuffers(f->command, 0, vertex_count, buffers, offsets);
                    memcpy(state.vertices, buffers, sizeof buffers);
                    memcpy(state.offsets, offsets, sizeof offsets);
                    state.vertex_count = vertex_count;
                    v->cpu->stats.state_changes++;
                }
                if (!kv_descriptors(v, f, &p->pipeline, pipeline, draw, &state))
                    return 0;
                int64_t x = 0, y = 0, w = pass.width, h = pass.height;
                if (draw->scissor[2] >= 0 && draw->scissor[3] >= 0) {
                    x = draw->scissor[0];
                    y = (int64_t)pass.height - draw->scissor[1] - draw->scissor[3];
                    w = draw->scissor[2];
                    h = draw->scissor[3];
                    if (x < 0) {
                        w += x;
                        x = 0;
                    }
                    if (y < 0) {
                        h += y;
                        y = 0;
                    }
                    if (x > pass.width)
                        x = pass.width;
                    if (y > pass.height)
                        y = pass.height;
                    if (w > (int64_t)pass.width - x)
                        w = pass.width - x;
                    if (h > (int64_t)pass.height - y)
                        h = pass.height - y;
                    if (w < 0)
                        w = 0;
                    if (h < 0)
                        h = 0;
                }
                VkRect2D scissor = {{(int32_t)x, (int32_t)y}, {(uint32_t)w, (uint32_t)h}};
                if (!state.scissor_valid || memcmp(&state.scissor, &scissor, sizeof scissor)) {
                    vkCmdSetScissor(f->command, 0, 1, &scissor);
                    state.scissor = scissor;
                    state.scissor_valid = 1;
                    v->cpu->stats.state_changes++;
                }
                uint32_t instances = draw->instance_count ? draw->instance_count : 1;
                if (draw->index_size) {
                    VkBuffer index = kv_vertex_buffer(v, f, draw->indices, KG_INDEX);
                    VkIndexType type = draw->index_size == 2 ? VK_INDEX_TYPE_UINT16 : VK_INDEX_TYPE_UINT32;
                    VkDeviceSize index_offset = run ? 0 : draw->index_offset;
                    if (state.index != index || state.index_offset != index_offset || state.index_type != type) {
                        vkCmdBindIndexBuffer(f->command, index, index_offset, type);
                        state.index = index;
                        state.index_offset = index_offset;
                        state.index_type = type;
                        v->cpu->stats.state_changes++;
                    }
                    if (c->indirect) {
                        kg_resource *resource = kg_resource_get(v->cpu, draw->indices, KG_BUFF, 1);
                        kv_meshlets *m = kv_res(v, resource, KG_BUFF)->meshlets;
                        vkCmdDrawIndexedIndirect(f->command, m->storage[v->cpu->slot].buffer,
                                                 m->offset + KV_COMMAND_OFFSET, m->regions, KV_REGION_BYTES);
                    } else if (run) {
                        VkDeviceSize offset = f->atlas_offset + f->atlas_used * sizeof(VkDrawIndexedIndirectCommand);
                        vkCmdDrawIndexedIndirect(f->command, f->streams[KG_INSTANCE].buffer, offset,
                                                 run, sizeof(VkDrawIndexedIndirectCommand));
                        f->atlas_used += run;
                        f->atlas_saved += run - 1;
                        n += run - 1;
                    } else
                        vkCmdDrawIndexed(f->command, draw->count, instances, 0, 0, 0);
                } else
                    vkCmdDraw(f->command, draw->count, instances, 0, 0);
            }
        }
    if (f->atlas_used && !kv_flush(v, &f->streams[KG_INSTANCE], f->atlas_offset,
                                    f->atlas_offset + f->atlas_used * sizeof(VkDrawIndexedIndirectCommand)))
        return 0;
    if (v->capture && v->readback.buffer && !cancelled) {
        kv_barrier(f->command, v->images[image].image, VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, VK_ACCESS_TRANSFER_READ_BIT);
        VkBufferImageCopy copy = {.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}, .imageExtent = {v->width, v->height, 1}};
        vkCmdCopyImageToBuffer(f->command, v->images[image].image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, v->readback.buffer, 1, &copy);
        VkBufferMemoryBarrier b = {.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER, .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT, .dstAccessMask = VK_ACCESS_HOST_READ_BIT, .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .buffer = v->readback.buffer, .size = VK_WHOLE_SIZE};
        vkCmdPipelineBarrier(f->command, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0, 0, NULL, 1, &b, 0, NULL);
        kv_barrier(f->command, v->images[image].image, VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, v->swapchain ? VK_IMAGE_LAYOUT_PRESENT_SRC_KHR : VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_ACCESS_TRANSFER_READ_BIT, 0);
    } else if (v->swapchain)
        kv_barrier(f->command, v->images[image].image, VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, 0);
    if (f->timestamp)
        vkCmdWriteTimestamp(f->command, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, f->queries, 1);
    return kv_ok(v, vkEndCommandBuffer(f->command), "end frame command");
}

static int kv_submit_frame(kv_device *v, kv_frame *f, int cancelled) {
    kg_device *d = v->cpu;
    kg_frame *cpu = &d->frames[d->slot];
    if (!cancelled)
        for (unsigned k = 0; k < 4; k++)
            if (cpu->used[k]) {
                if (!kv_flush(v, &f->streams[k], 0, cpu->used[k]))
                    return 0;
            }
    kg_sort(cpu);
    int depth_ready = v->depth_ready[f->image];
    if (!kv_record(v, f, cpu, cancelled, &depth_ready))
        return 0;
    if (!kv_ok(v, vkResetFences(v->device, 1, &f->fence), "reset frame fence"))
        return 0;
    VkPipelineStageFlags wait = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    VkSemaphore signal = v->present[f->image];
    VkSubmitInfo si = {.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .waitSemaphoreCount = f->acquired ? 1 : 0, .pWaitSemaphores = &f->acquire, .pWaitDstStageMask = &wait, .commandBufferCount = 1, .pCommandBuffers = &f->command, .signalSemaphoreCount = v->swapchain ? 1 : 0, .pSignalSemaphores = &signal};
    if (!kv_ok(v, vkQueueSubmit(v->queue, 1, &si, f->fence), "submit frame")) {
        d->lost = 1;
        return 0;
    }
    f->pending = 1;
    f->acquired = 0;
    v->initialized[f->image] = 1;
    v->depth_ready[f->image] = (unsigned char)depth_ready;
    if (v->swapchain) {
        VkPresentInfoKHR pi = {.sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR, .waitSemaphoreCount = 1, .pWaitSemaphores = &signal, .swapchainCount = 1, .pSwapchains = &v->swapchain, .pImageIndices = &f->image};
        VkResult p = vkQueuePresentKHR(v->queue, &pi);
        if ((p == VK_SUBOPTIMAL_KHR && !v->rotated) || p == VK_ERROR_OUT_OF_DATE_KHR)
            v->recreate = 1;
        if (p != VK_SUCCESS && p != VK_SUBOPTIMAL_KHR && p != VK_ERROR_OUT_OF_DATE_KHR) {
            d->lost = 1;
            return kv_error(v, "present frame", p);
        }
    }
    if (v->capture && !cancelled) {
        /* Deliberate readback wait is only used by explicit screenshot checks. */
        if (!kv_ok(v, vkWaitForFences(v->device, 1, &f->fence, VK_TRUE, UINT64_MAX), "wait screenshot"))
            return 0;
        if (!v->readback.coherent) {
            VkMappedMemoryRange range = {.sType = VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE, .memory = v->readback.memory, .size = VK_WHOLE_SIZE};
            if (!kv_ok(v, vkInvalidateMappedMemoryRanges(v->device, 1, &range), "read screenshot"))
                return 0;
        }
        size_t bytes = (size_t)v->width * v->height * 4;
        memcpy(v->pixels, v->readback.mapped, bytes);
        if (v->color_format == VK_FORMAT_B8G8R8A8_UNORM || v->color_format == VK_FORMAT_B8G8R8A8_SRGB)
            for (size_t n = 0; n < bytes; n += 4) {
                unsigned char t = v->pixels[n];
                v->pixels[n] = v->pixels[n + 2];
                v->pixels[n + 2] = t;
            }
        v->captured_width = v->width;
        v->captured_height = v->height;
        v->capture = 0;
    }
    return 1;
}

void kg_cancel_frame(kg_handle h) {
    kv_device *v = kv_get(h);
    if (!v || !v->cpu->recording)
        return;
    kg_device *d = v->cpu;
    unsigned slot = d->slot;
    kv_frame *f = &v->frames[slot];
    if (f->acquired) {
        if (kv_submit_frame(v, f, 1)) {
            d->frames[slot].serial = ++d->submitted;
            d->stats.frame = d->submitted;
            d->slot = (slot + 1) % d->config.frames;
        } else
            d->lost = 1;
    }
    /* cancelled resource references are rolled back before collection */
    unsigned next = d->slot;
    d->slot = slot;
    kg_cpu_cancel_frame(h);
    d->slot = next;
}

int kg_submit(kg_handle h) {
    kv_device *v = kv_get(h);
    if (!v || !v->cpu->recording)
        return 0;
    kg_device *d = v->cpu;
    if (d->in_pass)
        kg_fail(d, "pass must end before submit");
    if (d->failed) {
        kg_cancel_frame(h);
        return 0;
    }
    kv_frame *f = &v->frames[d->slot];
    if (!kv_dynamic_ready(v) || !kv_submit_frame(v, f, 0)) {
        kg_cancel_frame(h);
        return 0;
    }
    if (!kg_cpu_submit(h))
        return 0;
    /* The CPU recorder has charged logical commands. Report the native
     * submissions and include the indirect bytes in transfer statistics. */
    d->stats.draw_calls -= f->atlas_saved;
    d->stats.upload_bytes += f->atlas_used * sizeof(VkDrawIndexedIndirectCommand);
    return 1;
}

void kg_vk_surface(void *window, void *display, uint32_t width, uint32_t height, int vsync) {
    kv_surface.window = window;
    kv_surface.display = display;
    kv_surface.width = width;
    kv_surface.height = height;
    kv_surface.vsync = vsync;
}

int kg_vk_resize(void *window, uint32_t width, uint32_t height) {
    kv_device *v = kv_current();
    if (!v || !width || !height || width > INT_MAX || height > INT_MAX)
        return 0;
    if (window == v->window && width == v->window_extent.width && height == v->window_extent.height && v->image_count && !v->recreate)
        return 1;
    if (v->cpu->recording)
        return kg_fail(v->cpu, "resize outside a frame");
    if (!kv_ok(v, vkDeviceWaitIdle(v->device), "finish resized surface"))
        return 0;
    for (unsigned n = 0; n < v->cpu->config.frames; n++) {
        v->frames[n].pending = 0;
        v->frames[n].acquired = 0;
    }
    v->cpu->completed = v->cpu->submitted;
    kv_drop_surface(v);
    if (window != v->window) {
        if (v->surface)
            vkDestroySurfaceKHR(v->instance, v->surface, NULL);
        v->surface = VK_NULL_HANDLE;
        v->window = window;
        if (!kv_make_surface(v))
            return 0;
    }
    v->window_extent = (VkExtent2D){width, height};
    v->captured_width = v->captured_height = 0;
    v->capture = 0;
    kv_free_buffer(v, &v->readback);
    free(v->pixels);
    v->pixels = NULL;
    v->recreate = 0;
    return kv_swapchain(v);
}

void kg_vk_detach(void) {
    kv_device *v = kv_current();
    if (!v || !v->device)
        return;
    vkDeviceWaitIdle(v->device);
    kv_drop_surface(v);
    if (v->surface)
        vkDestroySurfaceKHR(v->instance, v->surface, NULL);
    v->surface = VK_NULL_HANDLE;
    v->window = NULL;
}

void kg_vk_capture(void) {
    kv_device *v = kv_current();
    if (!v)
        return;
    VkDeviceSize bytes = (VkDeviceSize)v->width * v->height * 4;
    if (bytes > SIZE_MAX || bytes > INT_MAX)
        return;
    if (!v->readback.buffer && !kv_make_buffer(v, &v->readback, bytes, VK_BUFFER_USAGE_TRANSFER_DST_BIT))
        return;
    if (!v->pixels) {
        v->pixels = malloc((size_t)bytes);
        if (!v->pixels) {
            kg_fail(v->cpu, "allocate screenshot");
            return;
        }
    }
    v->capture = 1;
}

int kg_vk_pixel(int x, int y, uint8_t *rgba) {
    kv_device *v = kv_current();
    if (!v || !rgba || x < 0 || y < 0 || (uint32_t)x >= v->captured_width || (uint32_t)y >= v->captured_height)
        return 0;
    memcpy(rgba, v->pixels + ((size_t)y * v->captured_width + x) * 4, 4);
    return 1;
}

int kg_vk_capture_write(const char *path) {
    kv_device *v = kv_current();
    if (!v || !path || !v->captured_width)
        return 0;
    FILE *file = fopen(path, "wb");
    if (!file)
        return 0;
    int ok = fprintf(file, "P6\n%u %u\n255\n", v->captured_width, v->captured_height) > 0;
    for (size_t n = 0; n < (size_t)v->captured_width * v->captured_height && ok; n++)
        ok = fwrite(v->pixels + n * 4, 1, 3, file) == 3;
    return fclose(file) == 0 && ok;
}

const char *kg_vk_name(void) {
    kv_device *v = kv_current();
    return v ? v->name : "Vulkan (not initialized)";
}
