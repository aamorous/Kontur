/* Metal render-to-texture executor. Compile without ARC; ownership stays explicit.
 * Shared/managed streaming buffers are fixed at open, pipeline variants at load. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <TargetConditionals.h>
#define KG_PORTABLE_GENERATION_SEED 0x40000000u
#define KG_PORTABLE_SURFACE 1
#define KG_EXTERNAL_STAGING 1
#define KG_DYNAMIC_SLOTS 1
#include "portable_cpu.h"
#include "gpu_time.h"

typedef struct kp_resource {
    id<MTLBuffer> buffer, dynamic[KG_MAX_FRAMES];
    id<MTLTexture> texture;
    id<MTLSamplerState> sampler;
    id<MTLRenderPipelineState> pipelines[4][2];
    id<MTLDepthStencilState> depth;
} kp_resource;

typedef struct kp_frame {
    id<MTLBuffer> streams[4];
    id<MTLCommandBuffer> command;
    id<MTLTexture> depth;
    int pending, timed;
} kp_frame;

typedef struct kp_device {
    kg_device *cpu;
    unsigned owner, frame_count, uniform_limit;
    kp_resource *resources[KG_KINDS];
    kp_frame frames[KG_MAX_FRAMES];
    id<MTLDevice> device;
    id<MTLCommandQueue> queue;
    MTLResourceOptions memory;
    void *window;
    uint32_t width, height;
    int vsync;
    CAMetalLayer *layer;
    id<CAMetalDrawable> drawable, ready_drawable;
    dispatch_queue_t acquisition;
    pthread_mutex_t acquire_lock;
    int lock_ready, acquiring;
    uint64_t surface_epoch;
    id<MTLBuffer> readback;
    size_t readback_row;
    uint64_t readback_serial;
    int capture_requested;
    uint8_t *pixels;
    uint32_t captured_width, captured_height;
} kp_device;

#include "portable_state.h"
static void kp_drop_surface(kp_device *v);
static void kp_request_drawable(kp_device *v);

static int kp_diagnostic(kp_device *v, NSError *error, const char *fallback) {
    return kg_fail(v->cpu, error ? [[error localizedDescription] UTF8String] : fallback);
}

static MTLPixelFormat kp_format(unsigned format) {
    static const MTLPixelFormat formats[] = {
        MTLPixelFormatRGBA8Unorm, MTLPixelFormatR8Unorm, MTLPixelFormatRGBA8Unorm_sRGB,
        MTLPixelFormatDepth16Unorm, MTLPixelFormatASTC_4x4_LDR, MTLPixelFormatASTC_6x6_LDR,
        MTLPixelFormatASTC_8x8_LDR, MTLPixelFormatEAC_RGBA8, MTLPixelFormatBC3_RGBA, MTLPixelFormatBC7_RGBAUnorm};
    return formats[format];
}

static int kp_initialize(kp_device *v) {
    @autoreleasepool {
        if (pthread_mutex_init(&v->acquire_lock, NULL))
            return kg_fail(v->cpu, "initialize drawable mutex");
        v->lock_ready = 1;
        v->acquisition = dispatch_queue_create("kontur.metal.drawable", DISPATCH_QUEUE_SERIAL);
        if (!v->acquisition)
            return kg_fail(v->cpu, "initialize drawable queue");
        v->device = MTLCreateSystemDefaultDevice();
        if (!v->device)
            return kg_fail(v->cpu, "Metal device unavailable");
        v->queue = [v->device newCommandQueue];
        if (!v->queue)
            return kg_fail(v->cpu, "Metal command queue unavailable");
        v->memory = MTLResourceStorageModeShared;
#if TARGET_OS_OSX
        if (![v->device hasUnifiedMemory])
            v->memory = MTLResourceStorageModeManaged;
#endif
        kg_device *d = v->cpu;
        d->stats.uniform_alignment = 256;
        d->caps.max_texture_size = 16384;
        d->caps.timestamp_queries = 1;
        if ([v->device supportsFamily:MTLGPUFamilyApple1]) {
            d->caps.compressed_formats = 3;
            d->caps.max_texture_size = [v->device supportsFamily:MTLGPUFamilyApple3] ? 16384 : 8192;
        }
#if TARGET_OS_OSX
        if ([v->device supportsBCTextureCompression])
            d->caps.compressed_formats |= 12;
#endif
        for (unsigned n = 0; n < d->config.frames; n++)
            for (unsigned k = 0; k < 4; k++) {
                v->frames[n].streams[k] = [v->device newBufferWithLength:d->frames[n].capacity[k] options:v->memory];
                if (!v->frames[n].streams[k])
                    return kg_fail(d, "allocate Metal frame ring");
                d->frames[n].staging[k] = [v->frames[n].streams[k] contents];
                if (!d->frames[n].staging[k])
                    return kg_fail(d, "map Metal frame ring");
            }
        return 1;
    }
}

static void kp_timer_result(kp_device *v, unsigned slot) {
    kp_frame *f = &v->frames[slot];
    if (!f->timed)
        return;
    f->timed = 0;
    uint64_t serial = v->cpu->frames[slot].serial;
    if (serial <= v->cpu->stats.gpu_frame)
        return;
    double first = [f->command GPUStartTime], last = [f->command GPUEndTime];
    v->cpu->stats.gpu_frame = serial;
    /* Zero means the driver did not provide timing, not a zero-cost frame. */
    v->cpu->stats.gpu_ns = first > 0 ? kg_gpu_seconds_ns(first, last) : -1;
}

static void kp_profiling_changed(kp_device *v) {
    for (unsigned n = 0; n < v->frame_count; n++)
        v->frames[n].timed = 0;
}

#define KP_PROFILING_CHANGED kp_profiling_changed

static void kp_wait_idle(kp_device *v) {
    for (unsigned n = 0; n < v->frame_count; n++)
        if (v->frames[n].command) {
            [v->frames[n].command waitUntilCompleted];
            if ([v->frames[n].command status] == MTLCommandBufferStatusCompleted)
                kp_timer_result(v, n);
            [v->frames[n].command release];
            v->frames[n].command = nil;
            v->frames[n].pending = 0;
        }
    if (v->acquisition)
        dispatch_sync(v->acquisition, ^{
                      });
}

static void kp_shutdown(kp_device *v) {
    kp_drop_surface(v);
    for (unsigned n = 0; n < v->frame_count; n++) {
        [v->frames[n].command release];
        for (unsigned k = 0; k < 4; k++)
            [v->frames[n].streams[k] release];
    }
    [v->queue release];
    [v->device release];
    if (v->acquisition)
        dispatch_release(v->acquisition);
    if (v->lock_ready)
        pthread_mutex_destroy(&v->acquire_lock);
}

static int kp_poll(kg_device *d) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v)
        return 1;
    for (unsigned n = 0; n < d->config.frames; n++) {
        kp_frame *f = &v->frames[n];
        if (!f->pending)
            continue;
        MTLCommandBufferStatus status = [f->command status];
        if (status == MTLCommandBufferStatusError) {
            d->lost = 1;
            return kp_diagnostic(v, [f->command error], "Metal command failed");
        }
        if (status == MTLCommandBufferStatusCompleted) {
            kp_timer_result(v, n);
            f->pending = 0;
            if (d->frames[n].serial > d->completed)
                d->completed = d->frames[n].serial;
            [f->command release];
            f->command = nil;
        }
    }
    if (v->readback_serial && v->readback_serial <= d->completed) {
        const uint8_t *src = [v->readback contents];
        for (unsigned y = 0; y < v->height; y++)
            for (unsigned x = 0; x < v->width; x++) {
                const uint8_t *p = src + y * v->readback_row + x * 4;
                uint8_t *dst = v->pixels + ((size_t)y * v->width + x) * 4;
                dst[0] = p[2];
                dst[1] = p[1];
                dst[2] = p[0];
                dst[3] = p[3];
            }
        v->captured_width = v->width;
        v->captured_height = v->height;
        v->readback_serial = 0;
    }
    return 1;
}

static void kp_delete(kg_device *d, unsigned kind, kg_resource *r) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v || !v->resources[kind])
        return;
    kp_resource *p = kp_res(v, r, kind);
    [p->buffer release];
    for (unsigned slot = 0; slot < d->config.frames; slot++)
        [p->dynamic[slot] release];
    [p->texture release];
    [p->sampler release];
    [p->depth release];
    for (unsigned c = 0; c < 4; c++)
        for (unsigned z = 0; z < 2; z++)
            [p->pipelines[c][z] release];
    memset(p, 0, sizeof *p);
}

static int kp_make_buffer(kp_device *v, kp_resource *r, unsigned kind, const void *data, unsigned bytes) {
    (void)kind;
    r->buffer = [v->device newBufferWithLength:bytes options:v->memory];
    if (!r->buffer)
        return kg_fail(v->cpu, "allocate Metal buffer");
    if (data)
        memcpy([r->buffer contents], data, bytes);
    else
        memset([r->buffer contents], 0, bytes);
#if TARGET_OS_OSX
    if (v->memory == MTLResourceStorageModeManaged)
        [r->buffer didModifyRange:NSMakeRange(0, bytes)];
#endif
    return 1;
}

static int kp_make_dynamic_buffer(kp_device *v, kp_resource *r, const void *data, unsigned bytes) {
    for (unsigned slot = 0; slot < v->frame_count; slot++) {
        kp_resource piece = {0};
        int ok = kp_make_buffer(v, &piece, KG_VERTEX, data, bytes);
        r->dynamic[slot] = piece.buffer;
        if (!ok) return 0;
    }
    return 1;
}

static int kp_write_buffer(kp_device *v, kp_resource *r, unsigned offset, const void *data, unsigned bytes) {
    (void)v; (void)r; (void)offset; (void)data; (void)bytes;
    /* The shared shadow is copied only after this flight slot's fence. */
    return 1;
}

static id<MTLBuffer> kp_vertex_buffer(kp_device *v, kg_handle handle) {
    kg_resource *cpu = kg_resource_get(v->cpu, handle, KG_BUFF, 1);
    kp_resource *r = kp_res(v, cpu, KG_BUFF);
    return cpu->dynamic ? r->dynamic[v->cpu->slot] : r->buffer;
}

static void kp_dynamic_ready(kp_device *v) {
    unsigned slot = v->cpu->slot;
    while (v->cpu->dirty[slot]) {
        kg_dynamic *dynamic = v->cpu->dirty[slot];
        unsigned n = dynamic->index;
        id<MTLBuffer> buffer = v->resources[KG_BUFF][n].dynamic[slot];
        for (unsigned r = 0; r < dynamic->count[slot]; r++) {
            kg_dirty_range range = dynamic->ranges[slot][r];
            memcpy((unsigned char *)[buffer contents] + range.begin, dynamic->data + range.begin, range.end - range.begin);
#if TARGET_OS_OSX
            if (v->memory == MTLResourceStorageModeManaged)
                [buffer didModifyRange:NSMakeRange(range.begin, range.end - range.begin)];
#endif
        }
        kg_dirty_remove(dynamic, slot);
    }
}

static int kp_write_chunk(kp_device *v, kp_resource *r, const kg_upload_plan *plan, const uint8_t *pixels) {
    (void)v;
    for (unsigned i = 0; i < plan->count; ++i) {
        const kg_upload_rect *a = &plan->rects[i];
        [r->texture replaceRegion:MTLRegionMake2D(a->x, a->y, a->width, a->height)
                      mipmapLevel:a->level withBytes:pixels + a->offset bytesPerRow:a->width * 4];
    }
    return 1;
}

static int kp_make_texture(kp_device *v, kp_resource *r, unsigned w, unsigned h, unsigned format, const void *data, unsigned bytes, unsigned levels) {
    @autoreleasepool {
        if (format == KG_DEPTH16 && data)
            return kg_fail(v->cpu, "Metal depth upload is not supported");
        MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:kp_format(format) width:w height:h mipmapped:levels != 1];
        if (levels)
            desc.mipmapLevelCount = levels;
        desc.storageMode = bytes ? MTLStorageModeShared : MTLStorageModePrivate;
#if TARGET_OS_OSX
        if (bytes && v->memory == MTLResourceStorageModeManaged)
            desc.storageMode = MTLStorageModeManaged;
#endif
        desc.usage = MTLTextureUsageShaderRead | (format <= KG_DEPTH16 ? MTLTextureUsageRenderTarget : 0);
        r->texture = [v->device newTextureWithDescriptor:desc];
        if (!r->texture)
            return kg_fail(v->cpu, "allocate Metal texture");
        if (data) {
            const unsigned char *src = data;
            unsigned block = format == KG_ASTC6 ? 6 : format == KG_ASTC8 ? 8
                                                                         : 4;
            for (unsigned n = 0; n < (levels ? levels : 1); n++) {
                size_t row = format >= KG_ASTC4 ? ((w + block - 1) / block) * 16 : w * (format == KG_R8 ? 1 : 4);
                [r->texture replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:n withBytes:src bytesPerRow:row];
                src += row * (format >= KG_ASTC4 ? (h + block - 1) / block : h);
                w = w > 1 ? w / 2 : 1;
                h = h > 1 ? h / 2 : 1;
            }
        }
        if (!levels) {
            id<MTLCommandBuffer> cmd = [v->queue commandBuffer];
            id<MTLBlitCommandEncoder> blit = [cmd blitCommandEncoder];
            if (!cmd || !blit)
                return kg_fail(v->cpu, "Metal mipmap encoder unavailable");
            [blit generateMipmapsForTexture:r->texture];
            [blit endEncoding];
            [cmd commit];
            [cmd waitUntilCompleted];
            if ([cmd status] == MTLCommandBufferStatusError)
                return kp_diagnostic(v, [cmd error], "Metal mipmaps failed");
        }
        return 1;
    }
}

static int kp_make_sampler(kp_device *v, kp_resource *r, unsigned linear, unsigned repeat, unsigned mipmaps) {
    @autoreleasepool {
        MTLSamplerDescriptor *desc = [[MTLSamplerDescriptor alloc] init];
        desc.minFilter = desc.magFilter = linear ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
        desc.mipFilter = !mipmaps ? MTLSamplerMipFilterNotMipmapped : linear ? MTLSamplerMipFilterLinear
                                                                             : MTLSamplerMipFilterNearest;
        desc.sAddressMode = desc.tAddressMode = repeat ? MTLSamplerAddressModeRepeat : MTLSamplerAddressModeClampToEdge;
        r->sampler = [v->device newSamplerStateWithDescriptor:desc];
        [desc release];
        return r->sampler ? 1 : kg_fail(v->cpu, "create Metal sampler");
    }
}

static id<MTLLibrary> kp_library(kp_device *v, const char *source, unsigned length) {
    if (!source || !length) {
        kg_fail(v->cpu, "empty Metal shader");
        return nil;
    }
    NSError *error = nil;
    id<MTLLibrary> library;
    if (length >= 4 && !memcmp(source, "MTLB", 4)) {
        dispatch_data_t data = dispatch_data_create(source, length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
        library = [v->device newLibraryWithData:data error:&error];
        dispatch_release(data);
    } else {
        NSString *text = [[NSString alloc] initWithBytes:source length:length encoding:NSUTF8StringEncoding];
        library = text ? [v->device newLibraryWithSource:text options:nil error:&error] : nil;
        [text release];
    }
    if (!library)
        kp_diagnostic(v, error, "invalid Metal shader library");
    return library;
}

static MTLVertexFormat kp_attribute(const kg_attr *a) {
    static const MTLVertexFormat formats[4][4] = {
        {MTLVertexFormatFloat, MTLVertexFormatFloat2, MTLVertexFormatFloat3, MTLVertexFormatFloat4},
        {MTLVertexFormatHalf, MTLVertexFormatHalf2, MTLVertexFormatHalf3, MTLVertexFormatHalf4},
        {MTLVertexFormatUCharNormalized, MTLVertexFormatUChar2Normalized, MTLVertexFormatUChar3Normalized, MTLVertexFormatUChar4Normalized},
        {MTLVertexFormatUInt, MTLVertexFormatUInt2, MTLVertexFormatUInt3, MTLVertexFormatUInt4}};
    return formats[a->format][a->components - 1];
}

static int kp_make_pipeline(kp_device *v, kp_resource *r, const kg_pipeline_desc *p) {
    @autoreleasepool {
        id<MTLLibrary> vs = kp_library(v, p->vertex, p->vertex_len), fs = kp_library(v, p->fragment, p->fragment_len);
        id<MTLFunction> vert = [vs newFunctionWithName:@"main0"], frag = [fs newFunctionWithName:@"main0"];
        [vs release];
        [fs release];
        if (!vert || !frag) {
            [vert release];
            [frag release];
            return kg_fail(v->cpu, "Metal shaders require main0 entry points");
        }
        MTLRenderPipelineDescriptor *desc = [[MTLRenderPipelineDescriptor alloc] init];
        desc.vertexFunction = vert;
        desc.fragmentFunction = frag;
        [vert release];
        [frag release];
        MTLVertexDescriptor *layout = [MTLVertexDescriptor vertexDescriptor];
        layout.layouts[16].stride = p->stride;
        layout.layouts[16].stepFunction = MTLVertexStepFunctionPerVertex;
        if (p->instance_stride) {
            layout.layouts[17].stride = p->instance_stride;
            layout.layouts[17].stepFunction = MTLVertexStepFunctionPerInstance;
            layout.layouts[17].stepRate = 1;
        }
        for (unsigned n = 0; n < p->attr_count; n++) {
            const kg_attr *a = &p->attrs[n];
            layout.attributes[a->location].format = kp_attribute(a);
            layout.attributes[a->location].offset = a->offset;
            layout.attributes[a->location].bufferIndex = a->instance ? 17 : 16;
        }
        desc.vertexDescriptor = layout;
        MTLRenderPipelineColorAttachmentDescriptor *blend = desc.colorAttachments[0];
        blend.blendingEnabled = p->blend != KG_OPAQUE;
        blend.sourceRGBBlendFactor = (p->blend == KG_MULTIPLY || p->blend == KG_LIGHT) ? MTLBlendFactorDestinationColor : MTLBlendFactorSourceAlpha;
        blend.destinationRGBBlendFactor = (p->blend == KG_ADD || p->blend == KG_LIGHT) ? MTLBlendFactorOne : p->blend == KG_MULTIPLY ? MTLBlendFactorZero
                                                                                                                                     : MTLBlendFactorOneMinusSourceAlpha;
        blend.sourceAlphaBlendFactor = p->blend >= KG_ADD ? MTLBlendFactorZero : MTLBlendFactorOne;
        blend.destinationAlphaBlendFactor = p->blend >= KG_ADD ? MTLBlendFactorOne : MTLBlendFactorOneMinusSourceAlpha;
        int ok = 1;
        for (unsigned c = 0; c < 4 && ok; c++)
            for (unsigned z = 0; z < 2; z++) {
                desc.colorAttachments[0].pixelFormat = c == 3 ? MTLPixelFormatBGRA8Unorm : kp_format(c);
                desc.depthAttachmentPixelFormat = z ? MTLPixelFormatDepth16Unorm : MTLPixelFormatInvalid;
                NSError *error = nil;
                r->pipelines[c][z] = [v->device newRenderPipelineStateWithDescriptor:desc error:&error];
                if (!r->pipelines[c][z]) {
                    kp_diagnostic(v, error, "create Metal pipeline");
                    ok = 0;
                    break;
                }
            }
        [desc release];
        MTLDepthStencilDescriptor *depth = [[MTLDepthStencilDescriptor alloc] init];
        depth.depthCompareFunction = p->depth_test ? MTLCompareFunctionLessEqual : MTLCompareFunctionAlways;
        depth.depthWriteEnabled = p->depth_write;
        r->depth = [v->device newDepthStencilStateWithDescriptor:depth];
        [depth release];
        return ok && (r->depth ? 1 : kg_fail(v->cpu, "create Metal depth state"));
    }
}

static int kp_execute(kp_device *v, kg_frame *cpu) {
    @autoreleasepool {
        kp_frame *f = &v->frames[v->cpu->slot];
        kp_dynamic_ready(v);
        f->timed = v->cpu->profiling;
        for (unsigned k = 0; k < 4; k++)
            if (cpu->used[k]) {
#if TARGET_OS_OSX
                if (v->memory == MTLResourceStorageModeManaged)
                    [f->streams[k] didModifyRange:NSMakeRange(0, cpu->used[k])];
#endif
            }
        id<MTLCommandBuffer> command = [v->queue commandBuffer];
        if (!command)
            return kg_fail(v->cpu, "Metal command buffer unavailable");
        id<MTLRenderCommandEncoder> encoder = nil;
        kg_pass pass = {0};
        unsigned color_format = 0, has_depth = 0;
        int surface_used = 0;
        kg_handle bound_pipeline = 0, bound_textures[8] = {0}, bound_samplers[8] = {0};
        uint32_t bound_uniforms[4] = {UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX};
        for (unsigned n = 0; n < cpu->count; n++) {
            kg_command *c = &cpu->commands[cpu->order[n]];
            if (c->kind == 1) {
                pass = c->pass;
                kg_resource *target = kg_resource_get(v->cpu, pass.target, KG_TARGET, 1);
                kg_resource *color = target ? kg_resource_get(v->cpu, target->color, KG_TEX, 1) : NULL;
                color_format = color ? color->format : 3;
                has_depth = target ? target->depth != 0 : 1;
                if (!target)
                    surface_used = 1;
                MTLRenderPassDescriptor *desc = [MTLRenderPassDescriptor renderPassDescriptor];
                desc.colorAttachments[0].texture = target ? kp_handle_resource(v, target->color, KG_TEX)->texture : [v->drawable texture];
                desc.colorAttachments[0].loadAction = pass.color_load == KG_CLEAR ? MTLLoadActionClear : pass.color_load == KG_LOAD ? MTLLoadActionLoad
                                                                                                                                    : MTLLoadActionDontCare;
                desc.colorAttachments[0].storeAction = pass.color_store == KG_STORE ? MTLStoreActionStore : MTLStoreActionDontCare;
                desc.colorAttachments[0].clearColor = MTLClearColorMake(pass.color[0], pass.color[1], pass.color[2], pass.color[3]);
                if (has_depth) {
                    desc.depthAttachment.texture = target ? kp_handle_resource(v, target->depth, KG_TEX)->texture : f->depth;
                    desc.depthAttachment.loadAction = pass.depth_load == KG_CLEAR ? MTLLoadActionClear : pass.depth_load == KG_LOAD ? MTLLoadActionLoad
                                                                                                                                    : MTLLoadActionDontCare;
                    desc.depthAttachment.storeAction = pass.depth_store == KG_STORE ? MTLStoreActionStore : MTLStoreActionDontCare;
                    desc.depthAttachment.clearDepth = pass.depth;
                }
                encoder = [command renderCommandEncoderWithDescriptor:desc];
                bound_pipeline = 0;
                memset(bound_textures, 0, sizeof bound_textures);
                memset(bound_samplers, 0, sizeof bound_samplers);
                for (unsigned b = 0; b < 4; b++)
                    bound_uniforms[b] = UINT32_MAX;
                if (!encoder)
                    return kg_fail(v->cpu, "Metal render encoder unavailable");
                [encoder setViewport:(MTLViewport){0, 0, pass.width, pass.height, 0, 1}];
                [encoder setFrontFacingWinding:MTLWindingCounterClockwise];
            } else if (c->kind == 3) {
                [encoder endEncoding];
                encoder = nil;
            } else {
                kg_draw *draw = &c->draw;
                uint32_t scissor[4];
                if (!kp_scissor(draw, &pass, scissor))
                    continue;
                [encoder setScissorRect:(MTLScissorRect){scissor[0], scissor[1], scissor[2], scissor[3]}];
                kg_resource *pipeline = kg_resource_get(v->cpu, draw->pipeline, KG_PIPE, 1);
                kp_resource *r = kp_res(v, pipeline, KG_PIPE);
                if (bound_pipeline != draw->pipeline) {
                    [encoder setCullMode:pipeline->pipeline.cull == KG_CULL_BACK ? MTLCullModeBack : pipeline->pipeline.cull == KG_CULL_FRONT ? MTLCullModeFront
                                                                                                                                              : MTLCullModeNone];
                    [encoder setRenderPipelineState:r->pipelines[color_format][has_depth]];
                    [encoder setDepthStencilState:r->depth];
                    bound_pipeline = draw->pipeline;
                    ++v->cpu->stats.state_changes;
                }
                id<MTLBuffer> vertex = draw->vertices ? kp_vertex_buffer(v, draw->vertices) : f->streams[KG_VERTEX];
                [encoder setVertexBuffer:vertex offset:draw->vertex_offset atIndex:16];
                if (pipeline->pipeline.instance_stride) {
                    id<MTLBuffer> instances = draw->instances ? kp_handle_resource(v, draw->instances, KG_BUFF)->buffer : f->streams[KG_INSTANCE];
                    [encoder setVertexBuffer:instances offset:draw->instance_offset atIndex:17];
                }
                for (unsigned b = 0; b < pipeline->pipeline.block_count; b++) {
                    unsigned slot = pipeline->pipeline.blocks[b].slot;
                    if (bound_uniforms[slot] == draw->uniform_offsets[slot])
                        continue;
                    [encoder setVertexBuffer:f->streams[KG_UNIFORM] offset:draw->uniform_offsets[slot] atIndex:slot];
                    [encoder setFragmentBuffer:f->streams[KG_UNIFORM] offset:draw->uniform_offsets[slot] atIndex:slot];
                    bound_uniforms[slot] = draw->uniform_offsets[slot];
                    ++v->cpu->stats.state_changes;
                }
                for (unsigned b = 0; b < pipeline->pipeline.binding_count; b++) {
                    kg_binding *binding = &pipeline->pipeline.bindings[b];
                    id<MTLTexture> texture = kp_handle_resource(v, draw->textures[binding->texture_slot], KG_TEX)->texture;
                    id<MTLSamplerState> sampler = kp_handle_resource(v, draw->samplers[binding->sampler_slot], KG_SAMP)->sampler;
                    if (bound_textures[binding->texture_slot] != draw->textures[binding->texture_slot]) {
                        [encoder setVertexTexture:texture atIndex:binding->texture_slot];
                        [encoder setFragmentTexture:texture atIndex:binding->texture_slot];
                        bound_textures[binding->texture_slot] = draw->textures[binding->texture_slot];
                        ++v->cpu->stats.state_changes;
                    }
                    if (bound_samplers[binding->sampler_slot] != draw->samplers[binding->sampler_slot]) {
                        [encoder setVertexSamplerState:sampler atIndex:binding->sampler_slot];
                        [encoder setFragmentSamplerState:sampler atIndex:binding->sampler_slot];
                        bound_samplers[binding->sampler_slot] = draw->samplers[binding->sampler_slot];
                        ++v->cpu->stats.state_changes;
                    }
                }
                unsigned instances = draw->instance_count ? draw->instance_count : 1;
                if (draw->index_size) {
                    id<MTLBuffer> indices = draw->indices ? kp_handle_resource(v, draw->indices, KG_BUFF)->buffer : f->streams[KG_INDEX];
                    [encoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:draw->count indexType:draw->index_size == 2 ? MTLIndexTypeUInt16 : MTLIndexTypeUInt32 indexBuffer:indices indexBufferOffset:draw->index_offset instanceCount:instances];
                } else
                    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:draw->count instanceCount:instances];
                ++v->cpu->stats.state_changes;
            }
        }
        if (surface_used && v->capture_requested) {
            id<MTLBlitCommandEncoder> blit = [command blitCommandEncoder];
            if (!blit)
                return kg_fail(v->cpu, "create screenshot blit encoder");
            [blit copyFromTexture:[v->drawable texture]
                             sourceSlice:0
                             sourceLevel:0
                            sourceOrigin:MTLOriginMake(0, 0, 0)
                              sourceSize:MTLSizeMake(v->width, v->height, 1)
                                toBuffer:v->readback
                       destinationOffset:0
                  destinationBytesPerRow:v->readback_row
                destinationBytesPerImage:v->readback_row * v->height];
#if TARGET_OS_OSX
            if (v->memory == MTLResourceStorageModeManaged)
                [blit synchronizeResource:v->readback];
#endif
            [blit endEncoding];
            v->readback_serial = v->cpu->submitted + 1;
            v->capture_requested = 0;
        }
        if (surface_used)
            [command presentDrawable:v->drawable];
        f->command = [command retain];
        [command commit];
        [v->drawable release];
        v->drawable = nil;
        kp_request_drawable(v);
        return 1;
    }
}

/* nextDrawable may wait for the compositor. Keep that wait off the application
 * thread and publish at most one retained drawable under a small mutex. */
static void kp_request_drawable(kp_device *v) {
    if (!v->lock_ready)
        return;
    pthread_mutex_lock(&v->acquire_lock);
    int request = v->layer && !v->acquiring && !v->ready_drawable;
    if (request)
        v->acquiring = 1;
    pthread_mutex_unlock(&v->acquire_lock);
    if (!request)
        return;
    dispatch_async(v->acquisition, ^{
      @autoreleasepool {
          pthread_mutex_lock(&v->acquire_lock);
          CAMetalLayer *layer = [v->layer retain];
          uint64_t epoch = v->surface_epoch;
          pthread_mutex_unlock(&v->acquire_lock);
          id<CAMetalDrawable> drawable = [[layer nextDrawable] retain];
          [layer release];
          pthread_mutex_lock(&v->acquire_lock);
          if (v->window && epoch == v->surface_epoch && !v->ready_drawable)
              v->ready_drawable = drawable;
          else
              [drawable release];
          v->acquiring = 0;
          pthread_mutex_unlock(&v->acquire_lock);
      }
    });
}

static int kp_frame_ready(kp_device *v) {
    if (!v->window || v->drawable)
        return 1;
    pthread_mutex_lock(&v->acquire_lock);
    v->drawable = v->ready_drawable;
    v->ready_drawable = nil;
    pthread_mutex_unlock(&v->acquire_lock);
    if (!v->drawable) {
        kp_request_drawable(v);
        return 0;
    }
    return 1;
}

static void kp_cancel_drawable(kp_device *v) {
    [v->drawable release];
    v->drawable = nil;
    kp_request_drawable(v);
}

static void kp_drop_surface(kp_device *v) {
    if (v->lock_ready) {
        pthread_mutex_lock(&v->acquire_lock);
        v->surface_epoch++;
        v->window = NULL;
        [v->ready_drawable release];
        v->ready_drawable = nil;
        [v->layer release];
        v->layer = nil;
        pthread_mutex_unlock(&v->acquire_lock);
    }
    [v->drawable release];
    v->drawable = nil;
    for (unsigned n = 0; n < v->frame_count; n++) {
        [v->frames[n].depth release];
        v->frames[n].depth = nil;
    }
    [v->readback release];
    v->readback = nil;
    free(v->pixels);
    v->pixels = NULL;
    v->width = v->height = v->captured_width = v->captured_height = 0;
    v->capture_requested = 0;
    v->readback_serial = 0;
}

static void kp_detach(kp_device *v) {
    kp_drop_surface(v);
}

static int kp_configure(kp_device *v, void *window, uint32_t width, uint32_t height, int vsync) {
    @autoreleasepool {
        kp_drop_surface(v);
        CAMetalLayer *layer = (CAMetalLayer *)window;
        if (![layer isKindOfClass:[CAMetalLayer class]])
            return kg_fail(v->cpu, "Metal surface requires CAMetalLayer");
        layer.device = v->device;
        layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
        layer.maximumDrawableCount = v->frame_count;
        layer.allowsNextDrawableTimeout = YES;
        layer.framebufferOnly = NO;
        layer.drawableSize = CGSizeMake(width, height);
#if TARGET_OS_OSX
        layer.displaySyncEnabled = vsync;
#endif
        MTLTextureDescriptor *depth = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth16Unorm width:width height:height mipmapped:NO];
        depth.storageMode = MTLStorageModePrivate;
        depth.usage = MTLTextureUsageRenderTarget;
        for (unsigned n = 0; n < v->frame_count; n++) {
            v->frames[n].depth = [v->device newTextureWithDescriptor:depth];
            if (!v->frames[n].depth) {
                kp_drop_surface(v);
                return kg_fail(v->cpu, "allocate Metal surface depth");
            }
        }
        pthread_mutex_lock(&v->acquire_lock);
        v->layer = [layer retain];
        v->window = window;
        v->width = width;
        v->height = height;
        v->vsync = vsync;
        pthread_mutex_unlock(&v->acquire_lock);
        kp_request_drawable(v);
        return 1;
    }
}

static void kp_capture(kp_device *v) {
    if (v->readback_serial)
        return;
    if (!v->readback) {
        v->readback_row = ((size_t)v->width * 4 + 255) & ~(size_t)255;
        v->readback = [v->device newBufferWithLength:v->readback_row * v->height options:v->memory];
        v->pixels = malloc((size_t)v->width * v->height * 4);
        if (!v->readback || !v->pixels) {
            [v->readback release];
            v->readback = nil;
            free(v->pixels);
            v->pixels = NULL;
            kg_fail(v->cpu, "allocate Metal screenshot");
            return;
        }
    }
    v->captured_width = v->captured_height = 0;
    v->capture_requested = 1;
}

#define KP_FRAME_READY kp_frame_ready
#define KP_CANCEL_FRAME kp_cancel_drawable
#include "portable_api.h"
#include "native_surface_api.h"
