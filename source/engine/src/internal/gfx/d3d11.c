/* D3D11.1 offscreen executor. Constant-buffer ranges require Context1;
 * all resource/state creation is outside frame recording. Link d3d11, dxguid.
 * Offline DXBC needs no compiler. HLSL fallback lazily loads the system compiler
 * during pipeline creation and caches DXBC; recording never compiles shaders. */
#define COBJMACROS
#include <d3d11_1.h>
#include <d3d11sdklayers.h>
#include <dxgi1_3.h>
#include <d3dcompiler.h>
#define KG_PORTABLE_SURFACE 1
#define KG_PORTABLE_GENERATION_SEED 0x50000000u
#include "portable_cpu.h"
#ifdef KG_D3D11_DISPATCH
#include "dispatch_d3d11.h"
#endif
#include "gpu_time.h"

typedef struct kp_resource {
    ID3D11Buffer *buffer;
    ID3D11Texture2D *texture;
    ID3D11ShaderResourceView *view;
    ID3D11RenderTargetView *color;
    ID3D11DepthStencilView *depth;
    ID3D11SamplerState *sampler;
    ID3D11VertexShader *vertex;
    ID3D11PixelShader *fragment;
    ID3D11InputLayout *layout;
    ID3D11BlendState *blend;
    ID3D11DepthStencilState *depth_state;
    ID3D11RasterizerState *rasterizer;
} kp_resource;

typedef struct kp_frame {
    ID3D11Buffer *streams[4];
    ID3D11Query *fence, *disjoint, *timestamps[2];
    int timed;
    ID3D11Texture2D *depth_texture;
    ID3D11DepthStencilView *depth;
    int pending;
} kp_frame;

typedef struct kp_device {
    kg_device *cpu;
    unsigned owner, frame_count, uniform_limit;
    kp_resource *resources[KG_KINDS];
    kp_frame frames[KG_MAX_FRAMES];
    HMODULE shader_compiler;
    pD3DCompile compile_shader;
    ID3D11Device *device;
    ID3D11InfoQueue *debug;
    D3D_FEATURE_LEVEL feature_level;
    UINT vendor_id, device_id;
    char adapter[384];
    ID3D11DeviceContext1 *context;
    void *window;
    uint32_t width, height;
    int vsync;
    IDXGISwapChain2 *swapchain;
    ID3D11Texture2D *backbuffer, *readback;
    ID3D11RenderTargetView *surface_color;
    ID3D11Query *readback_fence;
    HANDLE latency;
    int latency_acquired, present_pending, occluded, capture_requested, capture_pending;
    uint8_t *pixels;
    uint32_t captured_width, captured_height;
} kp_device;

#include "portable_state.h"
#define KP_RELEASE(p)                          \
    do {                                       \
        if (p) {                               \
            IUnknown_Release((IUnknown *)(p)); \
            (p) = NULL;                        \
        }                                      \
    } while (0)
static void kp_drop_surface(kp_device *v);
static int kp_capture_poll(kp_device *v);

#include "d3d11_diagnostics.h"

static DXGI_FORMAT kp_format(unsigned f) {
    static const DXGI_FORMAT formats[] = {DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM_SRGB, DXGI_FORMAT_R16_TYPELESS,
                                          DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_BC3_UNORM, DXGI_FORMAT_BC7_UNORM};
    return formats[f];
}

static int kp_gpu_buffer(kp_device *v, ID3D11Buffer **out, unsigned kind, const void *data, unsigned bytes, int dynamic) {
    D3D11_BUFFER_DESC desc = {0};
    desc.ByteWidth = kind == KG_UNIFORM ? (bytes + 255u) & ~255u : (bytes + 3u) & ~3u;
    desc.BindFlags = kind == KG_INDEX ? D3D11_BIND_INDEX_BUFFER : kind == KG_UNIFORM ? D3D11_BIND_CONSTANT_BUFFER
                                                                                     : D3D11_BIND_VERTEX_BUFFER;
    desc.Usage = dynamic ? D3D11_USAGE_DYNAMIC : D3D11_USAGE_DEFAULT;
    desc.CPUAccessFlags = dynamic ? D3D11_CPU_ACCESS_WRITE : 0;
    /* Padding is zeroed at resource creation, never copied past caller data. */
    void *initial = NULL;
    if (!dynamic) {
        initial = calloc(1, desc.ByteWidth);
        if (!initial)
            return kg_fail(v->cpu, "allocate initial D3D11 buffer");
        if (data)
            memcpy(initial, data, bytes);
    }
    D3D11_SUBRESOURCE_DATA content = {initial, 0, 0};
    HRESULT result = ID3D11Device_CreateBuffer(v->device, &desc, dynamic ? NULL : &content, out);
    free(initial);
    return kp_result(v, result, "create buffer");
}

static int kp_initialize(kp_device *v) {
    ID3D11DeviceContext *context = NULL;
    D3D_FEATURE_LEVEL level;
    D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0};
    const char *debug = getenv("KONTUR_D3D11_DEBUG");
    UINT flags = debug && !strcmp(debug, "1") ? D3D11_CREATE_DEVICE_DEBUG : 0;
    HRESULT result = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, flags, levels, 2, D3D11_SDK_VERSION, &v->device, &level, &context);
    if (result == DXGI_ERROR_SDK_COMPONENT_MISSING && flags) {
        fprintf(stderr, "D3D11 debug layer is not installed; retrying without it\n");
        flags = 0;
        result = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, flags, levels, 2, D3D11_SDK_VERSION, &v->device, &level, &context);
    }
    /* WARP is explicit test-only opt-in; never silently select software on a phone. */
    const char *warp = getenv("KONTUR_D3D11_WARP");
    if (FAILED(result) && warp && !strcmp(warp, "1"))
        result = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_WARP, NULL, flags, levels, 2, D3D11_SDK_VERSION, &v->device, &level, &context);
    if (!kp_result(v, result, "create D3D11 device"))
        return 0;
    v->feature_level = level;
    kp_adapter_info(v);
    if (flags && SUCCEEDED(ID3D11Device_QueryInterface(v->device, &IID_ID3D11InfoQueue, (void **)&v->debug)))
        ID3D11InfoQueue_SetMessageCountLimit(v->debug, 64);
    if (debug && !strcmp(debug, "1"))
        fprintf(stderr, "D3D11 GPU=%s vendor=0x%04x device=0x%04x FL=0x%04x debug=%s\n", v->adapter, v->vendor_id, v->device_id, (unsigned)level, v->debug ? "on" : "off");
    result = ID3D11DeviceContext_QueryInterface(context, &IID_ID3D11DeviceContext1, (void **)&v->context);
    KP_RELEASE(context);
    if (!kp_result(v, result, "D3D11.1 context required"))
        return 0;
    D3D11_FEATURE_DATA_D3D11_OPTIONS options = {0};
    if (!kp_result(v, ID3D11Device_CheckFeatureSupport(v->device, D3D11_FEATURE_D3D11_OPTIONS, &options, sizeof options), "query constant buffer offset support") || !options.ConstantBufferOffsetting)
        return kg_fail(v->cpu, "D3D11 constant-buffer offsetting required");
    v->cpu->stats.uniform_alignment = 256;
    v->uniform_limit = 65536;
    v->cpu->caps.max_texture_size = D3D11_REQ_TEXTURE2D_U_OR_V_DIMENSION;
    for (unsigned f = KG_BC3; f <= KG_BC7; f++) {
        UINT support = 0;
        if (SUCCEEDED(ID3D11Device_CheckFormatSupport(v->device, kp_format(f), &support)) && (support & D3D11_FORMAT_SUPPORT_SHADER_SAMPLE))
            v->cpu->caps.compressed_formats |= f == KG_BC3 ? 4 : 8;
    }
    for (unsigned n = 0; n < v->cpu->config.frames; n++) {
        for (unsigned k = 0; k < 4; k++)
            if (!kp_gpu_buffer(v, &v->frames[n].streams[k], k, NULL, v->cpu->frames[n].capacity[k], 1))
                return 0;
        D3D11_QUERY_DESC desc = {D3D11_QUERY_EVENT, 0};
        if (!kp_result(v, ID3D11Device_CreateQuery(v->device, &desc, &v->frames[n].fence), "create frame completion query"))
            return 0;
    }
    /* Query objects are prepared once, even when profiling starts disabled.
     * A driver without timestamp queries still renders normally. */
    int timers = 1;
    for (unsigned n = 0; n < v->frame_count && timers; n++) {
        kp_frame *f = &v->frames[n];
        D3D11_QUERY_DESC disjoint = {D3D11_QUERY_TIMESTAMP_DISJOINT, 0}, timestamp = {D3D11_QUERY_TIMESTAMP, 0};
        timers = SUCCEEDED(ID3D11Device_CreateQuery(v->device, &disjoint, &f->disjoint)) &&
                 SUCCEEDED(ID3D11Device_CreateQuery(v->device, &timestamp, &f->timestamps[0])) &&
                 SUCCEEDED(ID3D11Device_CreateQuery(v->device, &timestamp, &f->timestamps[1]));
    }
    if (!timers)
        for (unsigned n = 0; n < v->frame_count; n++) {
            KP_RELEASE(v->frames[n].disjoint);
            KP_RELEASE(v->frames[n].timestamps[0]);
            KP_RELEASE(v->frames[n].timestamps[1]);
        }
    v->cpu->caps.timestamp_queries = timers;
    return 1;
}

static void kp_timer_result(kp_device *v, unsigned slot) {
    kp_frame *f = &v->frames[slot];
    if (!f->timed)
        return;
    f->timed = 0;
    D3D11_QUERY_DATA_TIMESTAMP_DISJOINT clock = {0};
    UINT64 first = 0, last = 0;
    /* Called only after the completion event. Never flush, wait or spin. */
    if (ID3D11DeviceContext1_GetData(v->context, (ID3D11Asynchronous *)f->disjoint, &clock, sizeof clock, D3D11_ASYNC_GETDATA_DONOTFLUSH) != S_OK ||
        ID3D11DeviceContext1_GetData(v->context, (ID3D11Asynchronous *)f->timestamps[0], &first, sizeof first, D3D11_ASYNC_GETDATA_DONOTFLUSH) != S_OK ||
        ID3D11DeviceContext1_GetData(v->context, (ID3D11Asynchronous *)f->timestamps[1], &last, sizeof last, D3D11_ASYNC_GETDATA_DONOTFLUSH) != S_OK)
        return;
    uint64_t serial = v->cpu->frames[slot].serial;
    if (serial <= v->cpu->stats.gpu_frame)
        return;
    v->cpu->stats.gpu_frame = serial;
    v->cpu->stats.gpu_ns = -1;
    if (clock.Disjoint || !clock.Frequency || last < first)
        return;
    v->cpu->stats.gpu_ns = kg_gpu_ticks_ns(last - first, 1000000000.0 / (double)clock.Frequency);
}

static void kp_profiling_changed(kp_device *v) {
    for (unsigned n = 0; n < v->frame_count; n++)
        v->frames[n].timed = 0;
}

#define KP_PROFILING_CHANGED kp_profiling_changed

static int kp_poll(kg_device *d) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v || !v->context)
        return 1;
    if (FAILED(ID3D11Device_GetDeviceRemovedReason(v->device))) {
        d->lost = 1;
        return kp_result(v, ID3D11Device_GetDeviceRemovedReason(v->device), "device lost");
    }
    for (unsigned n = 0; n < d->config.frames; n++)
        if (v->frames[n].pending) {
            HRESULT ready = ID3D11DeviceContext1_GetData(v->context, (ID3D11Asynchronous *)v->frames[n].fence, NULL, 0, D3D11_ASYNC_GETDATA_DONOTFLUSH);
            if (FAILED(ready)) {
                d->lost = 1;
                return kp_result(v, ready, "poll frame completion");
            }
            if (ready == S_OK) {
                kp_timer_result(v, n);
                v->frames[n].pending = 0;
                if (d->frames[n].serial > d->completed)
                    d->completed = d->frames[n].serial;
            }
        }
    return kp_capture_poll(v);
}

static void kp_wait_idle(kp_device *v) {
    if (!v->context)
        return;
    ID3D11DeviceContext1_Flush(v->context);
    for (unsigned n = 0; n < v->cpu->config.frames; n++)
        if (v->frames[n].pending)
            while (ID3D11DeviceContext1_GetData(v->context, (ID3D11Asynchronous *)v->frames[n].fence, NULL, 0, 0) == S_FALSE)
                Sleep(1);
}

static void kp_shutdown(kp_device *v) {
    kp_drop_surface(v);
    if (v->context)
        ID3D11DeviceContext1_ClearState(v->context);
    for (unsigned n = 0; n < v->frame_count; n++) {
        for (unsigned k = 0; k < 4; k++)
            KP_RELEASE(v->frames[n].streams[k]);
        KP_RELEASE(v->frames[n].fence);
        KP_RELEASE(v->frames[n].disjoint);
        KP_RELEASE(v->frames[n].timestamps[0]);
        KP_RELEASE(v->frames[n].timestamps[1]);
    }
    KP_RELEASE(v->context);
    KP_RELEASE(v->debug);
    KP_RELEASE(v->device);
    if (v->shader_compiler)
        FreeLibrary(v->shader_compiler);
    v->shader_compiler = NULL;
    v->compile_shader = NULL;
}

static void kp_delete(kg_device *d, unsigned kind, kg_resource *r) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v || !v->resources[kind])
        return;
    kp_resource *p = kp_res(v, r, kind);
    KP_RELEASE(p->buffer);
    KP_RELEASE(p->view);
    KP_RELEASE(p->color);
    KP_RELEASE(p->depth);
    KP_RELEASE(p->texture);
    KP_RELEASE(p->sampler);
    KP_RELEASE(p->vertex);
    KP_RELEASE(p->fragment);
    KP_RELEASE(p->layout);
    KP_RELEASE(p->blend);
    KP_RELEASE(p->depth_state);
    KP_RELEASE(p->rasterizer);
}

static int kp_make_buffer(kp_device *v, kp_resource *r, unsigned kind, const void *data, unsigned bytes) {
    return kp_gpu_buffer(v, &r->buffer, kind, data, bytes, 0);
}

static int kp_make_dynamic_buffer(kp_device *v, kp_resource *r, const void *data, unsigned bytes) {
    return kp_make_buffer(v, r, KG_VERTEX, data, bytes);
}

static int kp_write_buffer(kp_device *v, kp_resource *r, unsigned offset, const void *data, unsigned bytes) {
    D3D11_BOX box = {offset, 0, 0, offset + bytes, 1, 1};
    /* UpdateSubresource snapshots data and orders the copy with preceding draws. */
    ID3D11DeviceContext1_UpdateSubresource(v->context, (ID3D11Resource *)r->buffer, 0, &box, data, 0, 0);
    return 1;
}

static int kp_write_chunk(kp_device *v, kp_resource *r, const kg_upload_plan *plan, const uint8_t *pixels) {
    for (unsigned i = 0; i < plan->count; ++i) {
        const kg_upload_rect *a = &plan->rects[i];
        D3D11_BOX box = {a->x, a->y, 0, a->x + a->width, a->y + a->height, 1};
        ID3D11DeviceContext1_UpdateSubresource(v->context, (ID3D11Resource *)r->texture, a->level, &box,
                                             pixels + a->offset, a->width * 4, 0);
    }
    return 1;
}

static int kp_make_texture(kp_device *v, kp_resource *r, unsigned w, unsigned h, unsigned format, const void *data, unsigned bytes, unsigned levels) {
    (void)bytes;
    D3D11_TEXTURE2D_DESC desc = {0};
    desc.Width = w;
    desc.Height = h;
    desc.MipLevels = levels;
    desc.ArraySize = 1;
    desc.Format = kp_format(format);
    desc.SampleDesc.Count = 1;
    desc.Usage = D3D11_USAGE_DEFAULT;
    desc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    if (format <= KG_DEPTH16)
        desc.BindFlags |= format == KG_DEPTH16 ? D3D11_BIND_DEPTH_STENCIL : D3D11_BIND_RENDER_TARGET;
    if (!levels)
        desc.MiscFlags = D3D11_RESOURCE_MISC_GENERATE_MIPS;
    /* UpdateSubresource is forbidden for depth-stencil resources. Depth textures
     * have one mip, so supply their optional initial pixels at creation. */
    D3D11_SUBRESOURCE_DATA initial = {data, w * 2u, 0};
    const D3D11_SUBRESOURCE_DATA *depth_initial = format == KG_DEPTH16 && data ? &initial : NULL;
    if (!kp_result(v, ID3D11Device_CreateTexture2D(v->device, &desc, depth_initial, &r->texture), "create texture"))
        return 0;
    D3D11_SHADER_RESOURCE_VIEW_DESC view = {0};
    view.Format = format == KG_DEPTH16 ? DXGI_FORMAT_R16_UNORM : desc.Format;
    view.ViewDimension = D3D11_SRV_DIMENSION_TEXTURE2D;
    view.Texture2D.MipLevels = levels ? levels : (UINT)-1;
    if (!kp_result(v, ID3D11Device_CreateShaderResourceView(v->device, (ID3D11Resource *)r->texture, &view, &r->view), "create sampled texture view"))
        return 0;
    if (format == KG_DEPTH16) {
        D3D11_DEPTH_STENCIL_VIEW_DESC depth = {0};
        depth.Format = DXGI_FORMAT_D16_UNORM;
        depth.ViewDimension = D3D11_DSV_DIMENSION_TEXTURE2D;
        if (!kp_result(v, ID3D11Device_CreateDepthStencilView(v->device, (ID3D11Resource *)r->texture, &depth, &r->depth), "create depth view"))
            return 0;
    } else if (format < KG_DEPTH16 && !kp_result(v, ID3D11Device_CreateRenderTargetView(v->device, (ID3D11Resource *)r->texture, NULL, &r->color), "create render target view"))
        return 0;
    if (data && format != KG_DEPTH16) {
        const unsigned char *src = data;
        for (unsigned n = 0; n < (levels ? levels : 1); n++) {
            unsigned row = format >= KG_BC3 ? ((w + 3) / 4) * 16 : w * (format == KG_R8 ? 1 : format == KG_DEPTH16 ? 2
                                                                                                                   : 4);
            ID3D11DeviceContext1_UpdateSubresource(v->context, (ID3D11Resource *)r->texture, n, NULL, src, row, 0);
            src += row * (format >= KG_BC3 ? (h + 3) / 4 : h);
            w = w > 1 ? w / 2 : 1;
            h = h > 1 ? h / 2 : 1;
        }
    }
    if (!levels)
        ID3D11DeviceContext1_GenerateMips(v->context, r->view);
    return 1;
}

static int kp_make_sampler(kp_device *v, kp_resource *r, unsigned linear, unsigned repeat, unsigned mipmaps) {
    D3D11_SAMPLER_DESC desc = {0};
    desc.Filter = linear ? D3D11_FILTER_MIN_MAG_MIP_LINEAR : D3D11_FILTER_MIN_MAG_MIP_POINT;
    desc.AddressU = desc.AddressV = desc.AddressW = repeat ? D3D11_TEXTURE_ADDRESS_WRAP : D3D11_TEXTURE_ADDRESS_CLAMP;
    desc.MaxLOD = mipmaps ? D3D11_FLOAT32_MAX : 0;
    desc.ComparisonFunc = D3D11_COMPARISON_NEVER;
    desc.MaxAnisotropy = 1;
    return kp_result(v, ID3D11Device_CreateSamplerState(v->device, &desc, &r->sampler), "create sampler");
}

static DXGI_FORMAT kp_attribute(const kg_attr *a) {
    static const DXGI_FORMAT formats[4][4] = {
        {DXGI_FORMAT_R32_FLOAT, DXGI_FORMAT_R32G32_FLOAT, DXGI_FORMAT_R32G32B32_FLOAT, DXGI_FORMAT_R32G32B32A32_FLOAT},
        {DXGI_FORMAT_R16_FLOAT, DXGI_FORMAT_R16G16_FLOAT, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_R16G16B16A16_FLOAT},
        {DXGI_FORMAT_R8_UNORM, DXGI_FORMAT_R8G8_UNORM, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_R8G8B8A8_UNORM},
        {DXGI_FORMAT_R32_UINT, DXGI_FORMAT_R32G32_UINT, DXGI_FORMAT_R32G32B32_UINT, DXGI_FORMAT_R32G32B32A32_UINT}};
    return formats[a->format][a->components - 1];
}

#include "d3d11_shader.h"

static int kp_make_pipeline(kp_device *v, kp_resource *r, const kg_pipeline_desc *p) {
    kp_shader vertex = {0}, fragment = {0};
    if (!kp_shader_prepare(v, p->vertex, p->vertex_len, "vs_5_0", &vertex) ||
        !kp_shader_prepare(v, p->fragment, p->fragment_len, "ps_5_0", &fragment))
        goto shader_failure;
    if (!kp_result(v, ID3D11Device_CreateVertexShader(v->device, vertex.data, vertex.length, NULL, &r->vertex), "create vertex shader") ||
        !kp_result(v, ID3D11Device_CreatePixelShader(v->device, fragment.data, fragment.length, NULL, &r->fragment), "create pixel shader"))
        goto shader_failure;
    D3D11_INPUT_ELEMENT_DESC attrs[16] = {0};
    for (unsigned n = 0; n < p->attr_count; n++) {
        const kg_attr *a = &p->attrs[n];
        DXGI_FORMAT format = kp_attribute(a);
        if (format == DXGI_FORMAT_UNKNOWN) {
            kg_fail(v->cpu, "D3D11 requires 1/2/4 components for packed half/UNorm attributes");
            goto shader_failure;
        }
        attrs[n] = (D3D11_INPUT_ELEMENT_DESC){"TEXCOORD", a->location, format, a->instance ? 1 : 0, a->offset, a->instance ? D3D11_INPUT_PER_INSTANCE_DATA : D3D11_INPUT_PER_VERTEX_DATA, a->instance ? 1 : 0};
    }
    if (!kp_result(v, ID3D11Device_CreateInputLayout(v->device, attrs, p->attr_count, vertex.data, vertex.length, &r->layout), "create vertex layout"))
        goto shader_failure;
    int cache_hit = vertex.cache_hit && fragment.cache_hit;
    kp_shader_drop(&vertex);
    kp_shader_drop(&fragment);
    D3D11_BLEND_DESC blend = {0};
    D3D11_RENDER_TARGET_BLEND_DESC *b = &blend.RenderTarget[0];
    b->BlendEnable = p->blend != KG_OPAQUE;
    b->RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_ALL;
    b->BlendOp = b->BlendOpAlpha = D3D11_BLEND_OP_ADD;
    b->SrcBlendAlpha = p->blend >= KG_ADD ? D3D11_BLEND_ZERO : D3D11_BLEND_ONE;
    b->SrcBlend = (p->blend == KG_MULTIPLY || p->blend == KG_LIGHT) ? D3D11_BLEND_DEST_COLOR : D3D11_BLEND_SRC_ALPHA;
    b->DestBlend = (p->blend == KG_ADD || p->blend == KG_LIGHT) ? D3D11_BLEND_ONE : p->blend == KG_MULTIPLY ? D3D11_BLEND_ZERO
                                                                                                            : D3D11_BLEND_INV_SRC_ALPHA;
    b->DestBlendAlpha = p->blend >= KG_ADD ? D3D11_BLEND_ONE : D3D11_BLEND_INV_SRC_ALPHA;
    if (!kp_result(v, ID3D11Device_CreateBlendState(v->device, &blend, &r->blend), "create blend state"))
        return 0;
    D3D11_RASTERIZER_DESC raster = {0};
    raster.FillMode = D3D11_FILL_SOLID;
    raster.CullMode = p->cull == KG_CULL_BACK ? D3D11_CULL_BACK : p->cull == KG_CULL_FRONT ? D3D11_CULL_FRONT
                                                                                           : D3D11_CULL_NONE;
    raster.FrontCounterClockwise = TRUE;
    raster.DepthClipEnable = TRUE;
    raster.ScissorEnable = TRUE;
    if (!kp_result(v, ID3D11Device_CreateRasterizerState(v->device, &raster, &r->rasterizer), "create rasterizer"))
        return 0;
    D3D11_DEPTH_STENCIL_DESC depth = {0};
    depth.DepthEnable = p->depth_test || p->depth_write;
    depth.DepthWriteMask = p->depth_write ? D3D11_DEPTH_WRITE_MASK_ALL : D3D11_DEPTH_WRITE_MASK_ZERO;
    depth.DepthFunc = p->depth_test ? D3D11_COMPARISON_LESS_EQUAL : D3D11_COMPARISON_ALWAYS;
    if (!kp_result(v, ID3D11Device_CreateDepthStencilState(v->device, &depth, &r->depth_state), "create depth state"))
        return 0;
    if (cache_hit)
        ++v->cpu->stats.pipeline_cache_hits;
    return 1;
shader_failure:
    kp_shader_drop(&vertex);
    kp_shader_drop(&fragment);
    return 0;
}

static ID3D11Buffer *kp_draw_buffer(kp_device *v, kp_frame *f, kg_handle h, unsigned kind) {
    return h ? kp_handle_resource(v, h, KG_BUFF)->buffer : f->streams[kind];
}

static int kp_execute(kp_device *v, kg_frame *cpu) {
    kp_frame *f = &v->frames[v->cpu->slot];
    ID3D11DeviceContext1 *ctx = v->context;
    f->timed = v->cpu->profiling && v->cpu->caps.timestamp_queries;
    if (f->timed) {
        ID3D11DeviceContext1_Begin(ctx, (ID3D11Asynchronous *)f->disjoint);
        ID3D11DeviceContext1_End(ctx, (ID3D11Asynchronous *)f->timestamps[0]);
    }
    for (unsigned k = 0; k < 4; k++)
        if (cpu->used[k]) {
            D3D11_MAPPED_SUBRESOURCE mapped;
            if (!kp_result(v, ID3D11DeviceContext1_Map(ctx, (ID3D11Resource *)f->streams[k], 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped), "map frame stream"))
                return 0;
            memcpy(mapped.pData, cpu->staging[k], cpu->used[k]);
            if (k == KG_UNIFORM)
                memset((unsigned char *)mapped.pData + cpu->used[k], 0, ((cpu->used[k] + 255u) & ~255u) - cpu->used[k]);
            ID3D11DeviceContext1_Unmap(ctx, (ID3D11Resource *)f->streams[k], 0);
        }
    kg_pass pass = {0};
    ID3D11RenderTargetView *color = NULL;
    ID3D11DepthStencilView *depth = NULL;
    int surface_used = 0;
    kg_handle bound_pipeline = 0, bound_textures[8] = {0}, bound_samplers[8] = {0};
    uint64_t bound_uniforms[4] = {UINT64_MAX, UINT64_MAX, UINT64_MAX, UINT64_MAX};
    ID3D11DeviceContext1_IASetPrimitiveTopology(ctx, D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    for (unsigned n = 0; n < cpu->count; n++) {
        kg_command *c = &cpu->commands[cpu->order[n]];
        if (c->kind == 1) {
            pass = c->pass;
            kg_resource *target = kg_resource_get(v->cpu, pass.target, KG_TARGET, 1);
            /* Unbind sampled attachments from the preceding pass before OM bind. */
            ID3D11ShaderResourceView *empty[8] = {0};
            ID3D11DeviceContext1_VSSetShaderResources(ctx, 0, 8, empty);
            ID3D11DeviceContext1_PSSetShaderResources(ctx, 0, 8, empty);
            memset(bound_textures, 0, sizeof bound_textures);
            color = target ? kp_handle_resource(v, target->color, KG_TEX)->color : v->surface_color;
            depth = target ? (target->depth ? kp_handle_resource(v, target->depth, KG_TEX)->depth : NULL) : f->depth;
            if (!target)
                surface_used = 1;
            ID3D11DeviceContext1_OMSetRenderTargets(ctx, 1, &color, depth);
            D3D11_VIEWPORT view = {0, 0, (float)pass.width, (float)pass.height, 0, 1};
            ID3D11DeviceContext1_RSSetViewports(ctx, 1, &view);
            if (pass.color_load == KG_CLEAR)
                ID3D11DeviceContext1_ClearRenderTargetView(ctx, color, pass.color);
            else if (pass.color_load == KG_DONT_CARE)
                ID3D11DeviceContext1_DiscardView(ctx, (ID3D11View *)color);
            if (depth && pass.depth_load == KG_CLEAR)
                ID3D11DeviceContext1_ClearDepthStencilView(ctx, depth, D3D11_CLEAR_DEPTH, pass.depth, 0);
            else if (depth && pass.depth_load == KG_DONT_CARE)
                ID3D11DeviceContext1_DiscardView(ctx, (ID3D11View *)depth);
        } else if (c->kind == 3) {
            if (pass.color_store == KG_DISCARD)
                ID3D11DeviceContext1_DiscardView(ctx, (ID3D11View *)color);
            if (depth && pass.depth_store == KG_DISCARD)
                ID3D11DeviceContext1_DiscardView(ctx, (ID3D11View *)depth);
            ID3D11DeviceContext1_OMSetRenderTargets(ctx, 0, NULL, NULL);
        } else {
            kg_draw *draw = &c->draw;
            uint32_t box[4];
            if (!kp_scissor(draw, &pass, box))
                continue;
            D3D11_RECT scissor = {(LONG)box[0], (LONG)box[1], (LONG)(box[0] + box[2]), (LONG)(box[1] + box[3])};
            ID3D11DeviceContext1_RSSetScissorRects(ctx, 1, &scissor);
            kg_resource *p = kg_resource_get(v->cpu, draw->pipeline, KG_PIPE, 1);
            kp_resource *r = kp_res(v, p, KG_PIPE);
            if (bound_pipeline != draw->pipeline) {
                ID3D11DeviceContext1_RSSetState(ctx, r->rasterizer);
                ID3D11DeviceContext1_IASetInputLayout(ctx, r->layout);
                ID3D11DeviceContext1_VSSetShader(ctx, r->vertex, NULL, 0);
                ID3D11DeviceContext1_PSSetShader(ctx, r->fragment, NULL, 0);
                ID3D11DeviceContext1_OMSetBlendState(ctx, r->blend, NULL, UINT_MAX);
                ID3D11DeviceContext1_OMSetDepthStencilState(ctx, r->depth_state, 0);
                bound_pipeline = draw->pipeline;
                ++v->cpu->stats.state_changes;
            }
            ID3D11Buffer *buffers[] = {kp_draw_buffer(v, f, draw->vertices, KG_VERTEX), kp_draw_buffer(v, f, draw->instances, KG_INSTANCE)};
            UINT strides[] = {p->pipeline.stride, p->pipeline.instance_stride}, offsets[] = {draw->vertex_offset, draw->instance_offset};
            ID3D11DeviceContext1_IASetVertexBuffers(ctx, 0, p->pipeline.instance_stride ? 2 : 1, buffers, strides, offsets);
            for (unsigned b = 0; b < p->pipeline.block_count; b++) {
                unsigned slot = p->pipeline.blocks[b].slot;
                UINT first = draw->uniform_offsets[slot] / 16, count = ((draw->uniform_sizes[slot] + 255u) & ~255u) / 16;
                uint64_t key = ((uint64_t)first << 32) | count;
                if (bound_uniforms[slot] == key)
                    continue;
                ID3D11DeviceContext1_VSSetConstantBuffers1(ctx, slot, 1, &f->streams[KG_UNIFORM], &first, &count);
                ID3D11DeviceContext1_PSSetConstantBuffers1(ctx, slot, 1, &f->streams[KG_UNIFORM], &first, &count);
                bound_uniforms[slot] = key;
                ++v->cpu->stats.state_changes;
            }
            for (unsigned b = 0; b < p->pipeline.binding_count; b++) {
                kg_binding *binding = &p->pipeline.bindings[b];
                ID3D11ShaderResourceView *view = kp_handle_resource(v, draw->textures[binding->texture_slot], KG_TEX)->view;
                ID3D11SamplerState *sampler = kp_handle_resource(v, draw->samplers[binding->sampler_slot], KG_SAMP)->sampler;
                if (bound_textures[binding->texture_slot] != draw->textures[binding->texture_slot]) {
                    ID3D11DeviceContext1_VSSetShaderResources(ctx, binding->texture_slot, 1, &view);
                    ID3D11DeviceContext1_PSSetShaderResources(ctx, binding->texture_slot, 1, &view);
                    bound_textures[binding->texture_slot] = draw->textures[binding->texture_slot];
                    ++v->cpu->stats.state_changes;
                }
                if (bound_samplers[binding->sampler_slot] != draw->samplers[binding->sampler_slot]) {
                    ID3D11DeviceContext1_VSSetSamplers(ctx, binding->sampler_slot, 1, &sampler);
                    ID3D11DeviceContext1_PSSetSamplers(ctx, binding->sampler_slot, 1, &sampler);
                    bound_samplers[binding->sampler_slot] = draw->samplers[binding->sampler_slot];
                    ++v->cpu->stats.state_changes;
                }
            }
            UINT instances = draw->instance_count ? draw->instance_count : 1;
            if (draw->index_size) {
                ID3D11DeviceContext1_IASetIndexBuffer(ctx, kp_draw_buffer(v, f, draw->indices, KG_INDEX), draw->index_size == 2 ? DXGI_FORMAT_R16_UINT : DXGI_FORMAT_R32_UINT, draw->index_offset);
                ID3D11DeviceContext1_DrawIndexedInstanced(ctx, draw->count, instances, 0, 0, 0);
            } else
                ID3D11DeviceContext1_DrawInstanced(ctx, draw->count, instances, 0, 0);
            ++v->cpu->stats.state_changes;
        }
    }
    if (surface_used && v->capture_requested) {
        ID3D11DeviceContext1_CopyResource(ctx, (ID3D11Resource *)v->readback, (ID3D11Resource *)v->backbuffer);
        ID3D11DeviceContext1_End(ctx, (ID3D11Asynchronous *)v->readback_fence);
        v->capture_requested = 0;
        v->capture_pending = 1;
    }
    if (f->timed) {
        ID3D11DeviceContext1_End(ctx, (ID3D11Asynchronous *)f->timestamps[1]);
        ID3D11DeviceContext1_End(ctx, (ID3D11Asynchronous *)f->disjoint);
    }
    ID3D11DeviceContext1_End(ctx, (ID3D11Asynchronous *)f->fence);
    ID3D11DeviceContext1_Flush(ctx);
    if (surface_used) {
        HRESULT result = IDXGISwapChain2_Present(v->swapchain, v->vsync ? 1 : 0, DXGI_PRESENT_DO_NOT_WAIT);
        v->present_pending = result == DXGI_ERROR_WAS_STILL_DRAWING;
        v->occluded = result == DXGI_STATUS_OCCLUDED;
        if (!v->present_pending)
            v->latency_acquired = 0;
        if (FAILED(result) && !v->present_pending)
            return kp_result(v, result, "present swapchain");
    }
    return kp_result(v, ID3D11Device_GetDeviceRemovedReason(v->device), "submit frame");
}

static int kp_frame_ready(kp_device *v) {
    if (!v->window)
        return 1;
    if (v->occluded) {
        HRESULT result = IDXGISwapChain2_Present(v->swapchain, 0, DXGI_PRESENT_TEST);
        if (result == DXGI_STATUS_OCCLUDED)
            return 0;
        if (!kp_result(v, result, "test occluded surface"))
            return -1;
        v->occluded = 0;
    }
    if (v->present_pending) {
        HRESULT result = IDXGISwapChain2_Present(v->swapchain, v->vsync ? 1 : 0, DXGI_PRESENT_DO_NOT_WAIT);
        if (result == DXGI_ERROR_WAS_STILL_DRAWING)
            return 0;
        if (!kp_result(v, result, "retry present"))
            return -1;
        v->present_pending = 0;
        v->latency_acquired = 0;
        v->occluded = result == DXGI_STATUS_OCCLUDED;
        if (v->occluded)
            return 0;
    }
    if (!v->latency || v->latency_acquired)
        return 1;
    DWORD ready = WaitForSingleObject(v->latency, 0);
    if (ready == WAIT_TIMEOUT)
        return 0;
    if (ready != WAIT_OBJECT_0) {
        kg_fail(v->cpu, "DXGI frame latency event failed");
        return -1;
    }
    v->latency_acquired = 1;
    return 1;
}

static void kp_drop_surface(kp_device *v) {
    KP_RELEASE(v->surface_color);
    KP_RELEASE(v->backbuffer);
    KP_RELEASE(v->readback);
    KP_RELEASE(v->readback_fence);
    for (unsigned n = 0; n < v->frame_count; n++) {
        KP_RELEASE(v->frames[n].depth);
        KP_RELEASE(v->frames[n].depth_texture);
    }
    if (v->latency)
        CloseHandle(v->latency);
    v->latency = NULL;
    KP_RELEASE(v->swapchain);
    free(v->pixels);
    v->pixels = NULL;
    v->window = NULL;
    v->width = v->height = v->captured_width = v->captured_height = 0;
    v->present_pending = v->latency_acquired = v->capture_requested = v->capture_pending = 0;
}

static void kp_detach(kp_device *v) {
    kp_wait_idle(v);
    if (v->context)
        ID3D11DeviceContext1_ClearState(v->context);
    kp_drop_surface(v);
    if (v->context)
        ID3D11DeviceContext1_Flush(v->context);
}

static int kp_configure(kp_device *v, void *window, uint32_t width, uint32_t height, int vsync) {
    kp_detach(v);
    IDXGIDevice *device = NULL;
    IDXGIAdapter *adapter = NULL;
    IDXGIFactory2 *factory = NULL;
    IDXGISwapChain1 *swapchain = NULL;
    int ok = 0;
    if (!kp_result(v, ID3D11Device_QueryInterface(v->device, &IID_IDXGIDevice, (void **)&device), "query DXGI device") ||
        !kp_result(v, IDXGIDevice_GetAdapter(device, &adapter), "get DXGI adapter") ||
        !kp_result(v, IDXGIAdapter_GetParent(adapter, &IID_IDXGIFactory2, (void **)&factory), "get DXGI factory"))
        goto done;
    DXGI_SWAP_CHAIN_DESC1 desc = {0};
    desc.Width = width;
    desc.Height = height;
    desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.SampleDesc.Count = 1;
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    desc.BufferCount = v->frame_count;
    desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    desc.Flags = DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT;
    if (!kp_result(v, IDXGIFactory2_CreateSwapChainForHwnd(factory, (IUnknown *)v->device, window, &desc, NULL, NULL, &swapchain), "create flip-model swapchain") ||
        !kp_result(v, IDXGISwapChain1_QueryInterface(swapchain, &IID_IDXGISwapChain2, (void **)&v->swapchain), "query swapchain2"))
        goto done;
    HRESULT latency = IDXGISwapChain2_SetMaximumFrameLatency(v->swapchain, v->frame_count - 1);
    if (FAILED(latency) && latency != E_NOTIMPL && latency != E_NOINTERFACE) {
        kp_result(v, latency, "set maximum frame latency");
        goto done;
    }
    IDXGIFactory2_MakeWindowAssociation(factory, window, DXGI_MWA_NO_ALT_ENTER);
    if (SUCCEEDED(latency))
        v->latency = IDXGISwapChain2_GetFrameLatencyWaitableObject(v->swapchain);
    if (!kp_result(v, IDXGISwapChain2_GetBuffer(v->swapchain, 0, &IID_ID3D11Texture2D, (void **)&v->backbuffer), "get backbuffer") ||
        !kp_result(v, ID3D11Device_CreateRenderTargetView(v->device, (ID3D11Resource *)v->backbuffer, NULL, &v->surface_color), "create backbuffer view"))
        goto done;
    D3D11_TEXTURE2D_DESC depth = {0};
    depth.Width = width;
    depth.Height = height;
    depth.MipLevels = depth.ArraySize = depth.SampleDesc.Count = 1;
    depth.Format = DXGI_FORMAT_D16_UNORM;
    depth.BindFlags = D3D11_BIND_DEPTH_STENCIL;
    for (unsigned n = 0; n < v->frame_count; n++)
        if (
            !kp_result(v, ID3D11Device_CreateTexture2D(v->device, &depth, NULL, &v->frames[n].depth_texture), "create surface depth") ||
            !kp_result(v, ID3D11Device_CreateDepthStencilView(v->device, (ID3D11Resource *)v->frames[n].depth_texture, NULL, &v->frames[n].depth), "create surface depth view"))
            goto done;
    v->window = window;
    v->width = width;
    v->height = height;
    v->vsync = vsync;
    v->occluded = 0;
    ok = 1;
done:
    KP_RELEASE(swapchain);
    KP_RELEASE(factory);
    KP_RELEASE(adapter);
    KP_RELEASE(device);
    if (!ok)
        kp_drop_surface(v);
    return ok;
}

static void kp_capture(kp_device *v) {
    if (v->capture_pending)
        return;
    if (!v->readback) {
        D3D11_TEXTURE2D_DESC desc;
        ID3D11Texture2D_GetDesc(v->backbuffer, &desc);
        desc.Usage = D3D11_USAGE_STAGING;
        desc.BindFlags = 0;
        desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
        desc.MiscFlags = 0;
        D3D11_QUERY_DESC query = {D3D11_QUERY_EVENT, 0};
        if (!kp_result(v, ID3D11Device_CreateTexture2D(v->device, &desc, NULL, &v->readback), "allocate readback") ||
            !kp_result(v, ID3D11Device_CreateQuery(v->device, &query, &v->readback_fence), "allocate readback query")) {
            KP_RELEASE(v->readback);
            KP_RELEASE(v->readback_fence);
            return;
        }
        v->pixels = malloc((size_t)v->width * v->height * 4);
        if (!v->pixels) {
            KP_RELEASE(v->readback);
            KP_RELEASE(v->readback_fence);
            kg_fail(v->cpu, "allocate screenshot pixels");
            return;
        }
    }
    v->captured_width = v->captured_height = 0;
    v->capture_requested = 1;
}

static int kp_capture_poll(kp_device *v) {
    if (!v->capture_pending)
        return 1;
    HRESULT ready = ID3D11DeviceContext1_GetData(v->context, (ID3D11Asynchronous *)v->readback_fence, NULL, 0, D3D11_ASYNC_GETDATA_DONOTFLUSH);
    if (ready == S_FALSE)
        return 1;
    if (!kp_result(v, ready, "poll readback"))
        return 0;
    D3D11_MAPPED_SUBRESOURCE mapped;
    ready = ID3D11DeviceContext1_Map(v->context, (ID3D11Resource *)v->readback, 0, D3D11_MAP_READ, D3D11_MAP_FLAG_DO_NOT_WAIT, &mapped);
    if (ready == DXGI_ERROR_WAS_STILL_DRAWING)
        return 1;
    if (!kp_result(v, ready, "map completed readback"))
        return 0;
    for (unsigned y = 0; y < v->height; y++)
        for (unsigned x = 0; x < v->width; x++) {
            const uint8_t *src = (const uint8_t *)mapped.pData + y * mapped.RowPitch + x * 4;
            uint8_t *dst = v->pixels + ((size_t)y * v->width + x) * 4;
            dst[0] = src[2];
            dst[1] = src[1];
            dst[2] = src[0];
            dst[3] = src[3];
        }
    ID3D11DeviceContext1_Unmap(v->context, (ID3D11Resource *)v->readback, 0);
    v->captured_width = v->width;
    v->captured_height = v->height;
    v->capture_pending = 0;
    return 1;
}

#define KP_FRAME_READY kp_frame_ready
#include "portable_api.h"
#include "native_surface_api.h"
