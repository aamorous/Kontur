/* Native D3D12 executor. DXIL/DXBC is compiled offline. Fixed flight slots,
 * explicit barriers and reused immutable descriptor snapshots; no frame malloc. */
#define COBJMACROS
#define WIDL_C_INLINE_WRAPPERS
#include <d3d12.h>
#include <dxgi1_4.h>
#include <math.h>
#define KG_PORTABLE_SURFACE 1
#define KG_PORTABLE_GENERATION_SEED 0x30000000u
#define KG_EXTERNAL_STAGING 1
#define KG_DYNAMIC_SLOTS 1
#include "portable_cpu.h"
#ifdef KG_D3D12_DISPATCH
#include "dispatch_d3d12.h"
#endif
#include "gpu_time.h"

typedef struct kp_resource {
    ID3D12Resource *resource, *dynamic[KG_MAX_FRAMES];
    unsigned char *dynamic_mapped[KG_MAX_FRAMES];
    D3D12_RESOURCE_STATES state;
    ID3D12PipelineState *pipelines[4][2];
} kp_resource;

typedef struct kp_sampler_entry {
    kg_handle handles[8];
    unsigned live, index;
} kp_sampler_entry;

typedef struct kp_frame {
    ID3D12Resource *streams[4];
    unsigned char *mapped[4];
    ID3D12CommandAllocator *allocator;
    ID3D12GraphicsCommandList *list;
    ID3D12DescriptorHeap *views, *samplers;
    kp_sampler_entry sampler_cache[512];
    kp_sampler_entry view_cache[64];
    unsigned bound_views, bound_samplers;
    unsigned sampler_count;
    ID3D12Resource *depth;
    ID3D12QueryHeap *timers;
    ID3D12Resource *timer_readback;
    volatile UINT64 *timer_ticks;
    int timed;
    uint64_t serial;
    int pending;
} kp_frame;

typedef struct kp_device {
    kg_device *cpu;
    unsigned owner, frame_count, uniform_limit;
    kp_resource *resources[KG_KINDS];
    kp_frame frames[KG_MAX_FRAMES];
    HMODULE runtime;
    PFN_D3D12_CREATE_DEVICE create_device;
    PFN_D3D12_SERIALIZE_ROOT_SIGNATURE serialize_root;
    ID3D12Device *device;
    ID3D12CommandQueue *queue;
    ID3D12Fence *fence;
    HANDLE event;
    ID3D12CommandAllocator *upload_allocator;
    ID3D12GraphicsCommandList *upload_list;
    ID3D12DescriptorHeap *views, *samplers, *rtvs, *dsvs;
    ID3D12RootSignature *root;
    unsigned view_step, sampler_step, rtv_step, dsv_step, resource_count;
    uint64_t serial;
    UINT64 timestamp_frequency;
    void *window;
    uint32_t width, height;
    int vsync;
    IDXGISwapChain3 *swapchain;
    ID3D12Resource *backbuffers[KG_MAX_FRAMES];
    HANDLE latency;
    int latency_acquired, present_pending, occluded;
    ID3D12Resource *readback;
    D3D12_PLACED_SUBRESOURCE_FOOTPRINT footprint;
    uint64_t capture_serial;
    int capture_requested;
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

static int kp_result(kp_device *v, HRESULT hr, const char *operation) {
    if (SUCCEEDED(hr))
        return 1;
    char text[256];
    snprintf(text, sizeof text, "%s (D3D12 0x%08lx)", operation, (unsigned long)hr);
    return kg_fail(v->cpu, text);
}

static D3D12_CPU_DESCRIPTOR_HANDLE kp_cpu(ID3D12DescriptorHeap *heap, unsigned step, unsigned index) {
    D3D12_CPU_DESCRIPTOR_HANDLE h = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(heap);
    h.ptr += (SIZE_T)step * index;
    return h;
}

static D3D12_GPU_DESCRIPTOR_HANDLE kp_gpu(ID3D12DescriptorHeap *heap, unsigned step, unsigned index) {
    D3D12_GPU_DESCRIPTOR_HANDLE h = ID3D12DescriptorHeap_GetGPUDescriptorHandleForHeapStart(heap);
    h.ptr += (UINT64)step * index;
    return h;
}

static DXGI_FORMAT kp_format(unsigned f) {
    static const DXGI_FORMAT formats[] = {
        DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM_SRGB,
        DXGI_FORMAT_R16_TYPELESS, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_UNKNOWN,
        DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_BC3_UNORM,
        DXGI_FORMAT_BC7_UNORM};
    return formats[f];
}

static int kp_heap(kp_device *v, ID3D12DescriptorHeap **out, D3D12_DESCRIPTOR_HEAP_TYPE type, unsigned count,
                   int visible) {
    D3D12_DESCRIPTOR_HEAP_DESC d = {0};
    d.Type = type;
    d.NumDescriptors = count;
    d.Flags = visible ? D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE : 0;
    return kp_result(v, ID3D12Device_CreateDescriptorHeap(v->device, &d, &IID_ID3D12DescriptorHeap, (void **)out),
                     "create descriptor heap");
}

static int kp_buffer_resource(kp_device *v, ID3D12Resource **out, unsigned bytes, D3D12_HEAP_TYPE heap,
                              D3D12_RESOURCE_STATES state) {
    D3D12_HEAP_PROPERTIES h = {0};
    h.Type = heap;
    h.CreationNodeMask = h.VisibleNodeMask = 1;
    D3D12_RESOURCE_DESC d = {0};
    d.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER;
    d.Width = bytes;
    d.Height = d.DepthOrArraySize = d.MipLevels = d.SampleDesc.Count = 1;
    d.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
    return kp_result(v,
                     ID3D12Device_CreateCommittedResource(v->device, &h, D3D12_HEAP_FLAG_NONE, &d, state, NULL,
                                                          &IID_ID3D12Resource, (void **)out),
                     "create buffer");
}

static void kp_barrier(ID3D12GraphicsCommandList *list, ID3D12Resource *resource, D3D12_RESOURCE_STATES before,
                       D3D12_RESOURCE_STATES after) {
    if (before == after)
        return;
    D3D12_RESOURCE_BARRIER b = {0};
    b.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
    b.Transition.pResource = resource;
    b.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
    b.Transition.StateBefore = before;
    b.Transition.StateAfter = after;
    ID3D12GraphicsCommandList_ResourceBarrier(list, 1, &b);
}

static void kp_transition(ID3D12GraphicsCommandList *list, kp_resource *r, D3D12_RESOURCE_STATES state) {
    kp_barrier(list, r->resource, r->state, state);
    r->state = state;
}

static int kp_wait_serial(kp_device *v, uint64_t serial) {
    if (ID3D12Fence_GetCompletedValue(v->fence) >= serial)
        return 1;
    if (!kp_result(v, ID3D12Fence_SetEventOnCompletion(v->fence, serial, v->event), "wait fence"))
        return 0;
    return WaitForSingleObject(v->event, INFINITE) == WAIT_OBJECT_0;
}

static void kp_wait_idle(kp_device *v) {
    if (v->queue && v->fence) {
        uint64_t s = ++v->serial;
        if (SUCCEEDED(ID3D12CommandQueue_Signal(v->queue, v->fence, s)))
            kp_wait_serial(v, s);
    }
}

static int kp_upload_begin(kp_device *v) {
    return kp_result(v, ID3D12CommandAllocator_Reset(v->upload_allocator), "reset upload allocator") &&
           kp_result(v, ID3D12GraphicsCommandList_Reset(v->upload_list, v->upload_allocator, NULL),
                     "reset upload list");
}

static int kp_upload_end(kp_device *v) {
    if (!kp_result(v, ID3D12GraphicsCommandList_Close(v->upload_list), "close upload list"))
        return 0;
    ID3D12CommandList *lists[] = {(ID3D12CommandList *)v->upload_list};
    ID3D12CommandQueue_ExecuteCommandLists(v->queue, 1, lists);
    uint64_t s = ++v->serial;
    return kp_result(v, ID3D12CommandQueue_Signal(v->queue, v->fence, s), "signal upload") && kp_wait_serial(v, s);
}

static int kp_initialize(kp_device *v) {
    /* Keep D3D12 optional at process startup: older Windows must be able to
     * load the executable and continue to D3D11/WGL when this DLL is absent. */
    v->runtime = LoadLibraryW(L"d3d12.dll");
    if (!v->runtime)
        return kg_fail(v->cpu, "D3D12 runtime unavailable");

    union {
        FARPROC address;
        PFN_D3D12_CREATE_DEVICE create;
        PFN_D3D12_SERIALIZE_ROOT_SIGNATURE serialize;
    } entry;

    entry.address = GetProcAddress(v->runtime, "D3D12CreateDevice");
    v->create_device = entry.create;
    entry.address = GetProcAddress(v->runtime, "D3D12SerializeRootSignature");
    v->serialize_root = entry.serialize;
    if (!v->create_device || !v->serialize_root)
        return kg_fail(v->cpu, "D3D12 runtime entry points unavailable");
    IDXGIFactory4 *factory = NULL;
    IDXGIAdapter *adapter = NULL;
    HRESULT hr;
    const char *warp = getenv("KONTUR_D3D12_WARP");
    if (warp && !strcmp(warp, "1")) {
        if (!kp_result(v, CreateDXGIFactory1(&IID_IDXGIFactory4, (void **)&factory), "create WARP factory"))
            return 0;
        hr = IDXGIFactory4_EnumWarpAdapter(factory, &IID_IDXGIAdapter, (void **)&adapter);
        KP_RELEASE(factory);
        if (!kp_result(v, hr, "get WARP adapter"))
            return 0;
    }
    hr = v->create_device((IUnknown *)adapter, D3D_FEATURE_LEVEL_11_0, &IID_ID3D12Device, (void **)&v->device);
    KP_RELEASE(adapter);
    if (!kp_result(v, hr, "create D3D12 device"))
        return 0;
    v->resource_count = v->cpu->config.resources;
    v->uniform_limit = 65536;
    v->cpu->stats.uniform_alignment = 256;
    v->cpu->caps.max_texture_size = D3D12_REQ_TEXTURE2D_U_OR_V_DIMENSION;
    for (unsigned f = KG_BC3; f <= KG_BC7; f++) {
        D3D12_FEATURE_DATA_FORMAT_SUPPORT s = {0};
        s.Format = kp_format(f);
        if (SUCCEEDED(ID3D12Device_CheckFeatureSupport(v->device, D3D12_FEATURE_FORMAT_SUPPORT, &s, sizeof s)) &&
            (s.Support1 & D3D12_FORMAT_SUPPORT1_SHADER_SAMPLE))
            v->cpu->caps.compressed_formats |= f == KG_BC3 ? 4 : 8;
    }
    D3D12_COMMAND_QUEUE_DESC q = {0};
    q.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
    if (!kp_result(v, ID3D12Device_CreateCommandQueue(v->device, &q, &IID_ID3D12CommandQueue, (void **)&v->queue),
                   "create queue") ||
        !kp_result(v, ID3D12Device_CreateFence(v->device, 0, 0, &IID_ID3D12Fence, (void **)&v->fence), "create fence"))
        return 0;
    v->cpu->caps.timestamp_queries = SUCCEEDED(ID3D12CommandQueue_GetTimestampFrequency(v->queue, &v->timestamp_frequency)) && v->timestamp_frequency != 0;
    v->event = CreateEventW(NULL, FALSE, FALSE, NULL);
    if (!v->event)
        return kg_fail(v->cpu, "create fence event");
    v->view_step = ID3D12Device_GetDescriptorHandleIncrementSize(v->device, D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
    v->sampler_step = ID3D12Device_GetDescriptorHandleIncrementSize(v->device, D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER);
    v->rtv_step = ID3D12Device_GetDescriptorHandleIncrementSize(v->device, D3D12_DESCRIPTOR_HEAP_TYPE_RTV);
    v->dsv_step = ID3D12Device_GetDescriptorHandleIncrementSize(v->device, D3D12_DESCRIPTOR_HEAP_TYPE_DSV);
    if (!kp_heap(v, &v->views, D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, v->resource_count + 1, 0) ||
        !kp_heap(v, &v->samplers, D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER, v->resource_count + 1, 0) ||
        !kp_heap(v, &v->rtvs, D3D12_DESCRIPTOR_HEAP_TYPE_RTV, v->resource_count + KG_MAX_FRAMES, 0) ||
        !kp_heap(v, &v->dsvs, D3D12_DESCRIPTOR_HEAP_TYPE_DSV, v->resource_count + KG_MAX_FRAMES, 0))
        return 0;
    D3D12_SHADER_RESOURCE_VIEW_DESC null_view = {0};
    null_view.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    null_view.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
    null_view.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
    null_view.Texture2D.MipLevels = 1;
    ID3D12Device_CreateShaderResourceView(v->device, NULL, &null_view,
                                          kp_cpu(v->views, v->view_step, v->resource_count));
    D3D12_SAMPLER_DESC null_sampler = {0};
    null_sampler.Filter = D3D12_FILTER_MIN_MAG_MIP_POINT;
    null_sampler.AddressU = null_sampler.AddressV = null_sampler.AddressW = D3D12_TEXTURE_ADDRESS_MODE_CLAMP;
    null_sampler.MaxLOD = D3D12_FLOAT32_MAX;
    null_sampler.MaxAnisotropy = 1;
    null_sampler.ComparisonFunc = D3D12_COMPARISON_FUNC_ALWAYS;
    ID3D12Device_CreateSampler(v->device, &null_sampler, kp_cpu(v->samplers, v->sampler_step, v->resource_count));
    D3D12_ROOT_PARAMETER params[6] = {0};
    for (unsigned n = 0; n < 4; n++) {
        params[n].ParameterType = D3D12_ROOT_PARAMETER_TYPE_CBV;
        params[n].Descriptor.ShaderRegister = n;
        params[n].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    }
    D3D12_DESCRIPTOR_RANGE ranges[2] = {0};
    ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SAMPLER;
    for (unsigned n = 0; n < 2; n++) {
        ranges[n].NumDescriptors = 8;
        params[n + 4].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
        params[n + 4].DescriptorTable.NumDescriptorRanges = 1;
        params[n + 4].DescriptorTable.pDescriptorRanges = &ranges[n];
        params[n + 4].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    }
    D3D12_ROOT_SIGNATURE_DESC root = {0};
    root.NumParameters = 6;
    root.pParameters = params;
    root.Flags = D3D12_ROOT_SIGNATURE_FLAG_ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT;
    ID3DBlob *blob = NULL, *error = NULL;
    hr = v->serialize_root(&root, D3D_ROOT_SIGNATURE_VERSION_1, &blob, &error);
    KP_RELEASE(error);
    if (!kp_result(v, hr, "serialize root signature"))
        return 0;
    hr = ID3D12Device_CreateRootSignature(v->device, 0, ID3D10Blob_GetBufferPointer(blob),
                                          ID3D10Blob_GetBufferSize(blob), &IID_ID3D12RootSignature, (void **)&v->root);
    KP_RELEASE(blob);
    if (!kp_result(v, hr, "create root signature"))
        return 0;
    if (!kp_result(v,
                   ID3D12Device_CreateCommandAllocator(v->device, D3D12_COMMAND_LIST_TYPE_DIRECT,
                                                       &IID_ID3D12CommandAllocator, (void **)&v->upload_allocator),
                   "create upload allocator") ||
        !kp_result(v,
                   ID3D12Device_CreateCommandList(v->device, 0, D3D12_COMMAND_LIST_TYPE_DIRECT, v->upload_allocator,
                                                  NULL, &IID_ID3D12GraphicsCommandList, (void **)&v->upload_list),
                   "create upload list") ||
        !kp_result(v, ID3D12GraphicsCommandList_Close(v->upload_list), "close upload list"))
        return 0;
    if (v->cpu->config.commands > 125000)
        return kg_fail(v->cpu, "D3D12 descriptor budget exceeds heap capacity");
    for (unsigned n = 0; n < v->frame_count; n++) {
        kp_frame *f = &v->frames[n];
        if (!kp_result(v,
                       ID3D12Device_CreateCommandAllocator(v->device, D3D12_COMMAND_LIST_TYPE_DIRECT,
                                                           &IID_ID3D12CommandAllocator, (void **)&f->allocator),
                       "create frame allocator") ||
            !kp_result(v,
                       ID3D12Device_CreateCommandList(v->device, 0, D3D12_COMMAND_LIST_TYPE_DIRECT, f->allocator, NULL,
                                                      &IID_ID3D12GraphicsCommandList, (void **)&f->list),
                       "create frame list") ||
            !kp_result(v, ID3D12GraphicsCommandList_Close(f->list), "close frame list") ||
            !kp_heap(v, &f->views, D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, v->cpu->config.commands * 8, 1) ||
            !kp_heap(v, &f->samplers, D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER, 2048, 1))
            return 0;
        if (v->cpu->caps.timestamp_queries) {
            D3D12_QUERY_HEAP_DESC desc = {0};
            desc.Type = D3D12_QUERY_HEAP_TYPE_TIMESTAMP;
            desc.Count = 2;
            if (!kp_result(v, ID3D12Device_CreateQueryHeap(v->device, &desc, &IID_ID3D12QueryHeap, (void **)&f->timers), "create timestamp heap") ||
                !kp_buffer_resource(v, &f->timer_readback, 16, D3D12_HEAP_TYPE_READBACK, D3D12_RESOURCE_STATE_COPY_DEST))
                return 0;
            D3D12_RANGE read = {0, 16};
            if (!kp_result(v, ID3D12Resource_Map(f->timer_readback, 0, &read, (void **)&f->timer_ticks), "map timestamp readback"))
                return 0;
        }
        for (unsigned k = 0; k < 4; k++) {
            if (!kp_buffer_resource(v, &f->streams[k], v->cpu->frames[n].capacity[k], D3D12_HEAP_TYPE_UPLOAD,
                                    D3D12_RESOURCE_STATE_GENERIC_READ))
                return 0;
            D3D12_RANGE range = {0, 0};
            if (!kp_result(v, ID3D12Resource_Map(f->streams[k], 0, &range, (void **)&f->mapped[k]),
                           "map upload stream"))
                return 0;
            v->cpu->frames[n].staging[k] = f->mapped[k];
        }
    }
    return 1;
}

static void kp_drop_surface(kp_device *v) {
    for (unsigned n = 0; n < v->frame_count; n++) {
        KP_RELEASE(v->backbuffers[n]);
        KP_RELEASE(v->frames[n].depth);
    }
    KP_RELEASE(v->readback);
    free(v->pixels);
    v->pixels = NULL;
    if (v->latency)
        CloseHandle(v->latency);
    v->latency = NULL;
    KP_RELEASE(v->swapchain);
    v->window = NULL;
    v->width = v->height = v->captured_width = v->captured_height = 0;
    v->capture_serial = 0;
    v->capture_requested = v->latency_acquired = v->present_pending = v->occluded = 0;
}

static void kp_shutdown(kp_device *v) {
    kp_drop_surface(v);
    for (unsigned n = 0; n < v->frame_count; n++) {
        kp_frame *f = &v->frames[n];
        KP_RELEASE(f->list);
        KP_RELEASE(f->allocator);
        KP_RELEASE(f->views);
        KP_RELEASE(f->samplers);
        if (f->timer_ticks) {
            D3D12_RANGE written = {0, 0};
            ID3D12Resource_Unmap(f->timer_readback, 0, &written);
        }
        KP_RELEASE(f->timer_readback);
        KP_RELEASE(f->timers);
        for (unsigned k = 0; k < 4; k++) {
            if (f->mapped[k])
                ID3D12Resource_Unmap(f->streams[k], 0, NULL);
            KP_RELEASE(f->streams[k]);
        }
    }
    KP_RELEASE(v->upload_list);
    KP_RELEASE(v->upload_allocator);
    KP_RELEASE(v->root);
    KP_RELEASE(v->views);
    KP_RELEASE(v->samplers);
    KP_RELEASE(v->rtvs);
    KP_RELEASE(v->dsvs);
    KP_RELEASE(v->fence);
    KP_RELEASE(v->queue);
    KP_RELEASE(v->device);
    if (v->event)
        CloseHandle(v->event);
    if (v->runtime)
        FreeLibrary(v->runtime);
    v->runtime = NULL;
    v->create_device = NULL;
    v->serialize_root = NULL;
}

static void kp_timer_result(kp_device *v, unsigned slot) {
    kp_frame *f = &v->frames[slot];
    if (!f->timed)
        return;
    f->timed = 0;
    uint64_t serial = v->cpu->frames[slot].serial;
    if (serial <= v->cpu->stats.gpu_frame)
        return;
    UINT64 first = f->timer_ticks[0], last = f->timer_ticks[1];
    v->cpu->stats.gpu_frame = serial;
    v->cpu->stats.gpu_ns = -1;
    if (!v->timestamp_frequency || last < first)
        return;
    v->cpu->stats.gpu_ns = kg_gpu_ticks_ns(last - first, 1000000000.0 / (double)v->timestamp_frequency);
}

static void kp_profiling_changed(kp_device *v) {
    for (unsigned n = 0; n < v->frame_count; n++)
        v->frames[n].timed = 0;
}

#define KP_PROFILING_CHANGED kp_profiling_changed

static int kp_poll(kg_device *d) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v || !v->fence)
        return 1;
    uint64_t done = ID3D12Fence_GetCompletedValue(v->fence);
    if (done == UINT64_MAX) {
        d->lost = 1;
        return kp_result(v, ID3D12Device_GetDeviceRemovedReason(v->device), "device lost");
    }
    for (unsigned n = 0; n < v->frame_count; n++)
        if (v->frames[n].pending && v->frames[n].serial <= done) {
            kp_timer_result(v, n);
            v->frames[n].pending = 0;
            if (d->frames[n].serial > d->completed)
                d->completed = d->frames[n].serial;
        }
    if (v->capture_serial && v->capture_serial <= done) {
        unsigned char *src = NULL;
        D3D12_RANGE range = {0, (SIZE_T)v->footprint.Footprint.RowPitch * v->height};
        if (!kp_result(v, ID3D12Resource_Map(v->readback, 0, &range, (void **)&src), "map screenshot"))
            return 0;
        for (unsigned y = 0; y < v->height; y++)
            for (unsigned x = 0; x < v->width; x++) {
                unsigned char *p = src + y * v->footprint.Footprint.RowPitch + x * 4,
                              *out = v->pixels + ((size_t)y * v->width + x) * 4;
                out[0] = p[2];
                out[1] = p[1];
                out[2] = p[0];
                out[3] = p[3];
            }
        D3D12_RANGE empty = {0, 0};
        ID3D12Resource_Unmap(v->readback, 0, &empty);
        v->captured_width = v->width;
        v->captured_height = v->height;
        v->capture_serial = 0;
    }
    return 1;
}

static void kp_delete(kg_device *d, unsigned kind, kg_resource *cpu) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v || !v->resources[kind])
        return;
    kp_resource *r = kp_res(v, cpu, kind);
    KP_RELEASE(r->resource);
    for (unsigned slot = 0; slot < d->config.frames; slot++) {
        if (r->dynamic_mapped[slot])
            ID3D12Resource_Unmap(r->dynamic[slot], 0, NULL);
        KP_RELEASE(r->dynamic[slot]);
    }
    for (unsigned c = 0; c < 4; c++)
        for (unsigned z = 0; z < 2; z++)
            KP_RELEASE(r->pipelines[c][z]);
    memset(r, 0, sizeof *r);
}

static int kp_make_buffer(kp_device *v, kp_resource *r, unsigned kind, const void *data, unsigned bytes) {
    (void)kind;
    ID3D12Resource *upload = NULL;
    if (!kp_buffer_resource(v, &r->resource, bytes, D3D12_HEAP_TYPE_DEFAULT, D3D12_RESOURCE_STATE_COPY_DEST) ||
        !kp_buffer_resource(v, &upload, bytes, D3D12_HEAP_TYPE_UPLOAD, D3D12_RESOURCE_STATE_GENERIC_READ)) {
        KP_RELEASE(upload);
        return 0;
    }
    void *p = NULL;
    D3D12_RANGE empty = {0, 0};
    int ok = kp_result(v, ID3D12Resource_Map(upload, 0, &empty, &p), "map static upload");
    if (ok) {
        if (data)
            memcpy(p, data, bytes);
        else
            memset(p, 0, bytes);
        ID3D12Resource_Unmap(upload, 0, NULL);
        ok = kp_upload_begin(v);
        if (ok) {
            ID3D12GraphicsCommandList_CopyBufferRegion(v->upload_list, r->resource, 0, upload, 0, bytes);
            kp_barrier(v->upload_list, r->resource, D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_GENERIC_READ);
            ok = kp_upload_end(v);
        }
    }
    KP_RELEASE(upload);
    r->state = D3D12_RESOURCE_STATE_GENERIC_READ;
    return ok;
}

static int kp_make_dynamic_buffer(kp_device *v, kp_resource *r, const void *data, unsigned bytes) {
    for (unsigned slot = 0; slot < v->frame_count; slot++) {
        if (!kp_buffer_resource(v, &r->dynamic[slot], bytes, D3D12_HEAP_TYPE_UPLOAD, D3D12_RESOURCE_STATE_GENERIC_READ))
            return 0;
        D3D12_RANGE empty = {0, 0};
        if (!kp_result(v, ID3D12Resource_Map(r->dynamic[slot], 0, &empty, (void **)&r->dynamic_mapped[slot]), "map dynamic vertex buffer"))
            return 0;
        if (data) memcpy(r->dynamic_mapped[slot], data, bytes);
        else memset(r->dynamic_mapped[slot], 0, bytes);
    }
    return 1;
}

static int kp_write_buffer(kp_device *v, kp_resource *r, unsigned offset, const void *data, unsigned bytes) {
    (void)v; (void)r; (void)offset; (void)data; (void)bytes;
    return 1;
}

static ID3D12Resource *kp_vertex_buffer(kp_device *v, kg_handle handle) {
    kg_resource *cpu = kg_resource_get(v->cpu, handle, KG_BUFF, 1);
    kp_resource *r = kp_res(v, cpu, KG_BUFF);
    return cpu->dynamic ? r->dynamic[v->cpu->slot] : r->resource;
}

static void kp_dynamic_ready(kp_device *v) {
    unsigned slot = v->cpu->slot;
    while (v->cpu->dirty[slot]) {
        kg_dynamic *dynamic = v->cpu->dirty[slot];
        unsigned n = dynamic->index;
        unsigned char *mapped = v->resources[KG_BUFF][n].dynamic_mapped[slot];
        for (unsigned r = 0; r < dynamic->count[slot]; r++) {
            kg_dirty_range range = dynamic->ranges[slot][r];
            memcpy(mapped + range.begin, dynamic->data + range.begin, range.end - range.begin);
        }
        kg_dirty_remove(dynamic, slot);
    }
}

static int kp_texture_resource(kp_device *v, ID3D12Resource **out, unsigned w, unsigned h, unsigned format,
                               unsigned levels) {
    D3D12_HEAP_PROPERTIES heap = {0};
    heap.Type = D3D12_HEAP_TYPE_DEFAULT;
    heap.CreationNodeMask = heap.VisibleNodeMask = 1;
    D3D12_RESOURCE_DESC d = {0};
    d.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
    d.Width = w;
    d.Height = h;
    d.DepthOrArraySize = 1;
    d.MipLevels = (UINT16)levels;
    d.SampleDesc.Count = 1;
    d.Format = kp_format(format);
    d.Flags = format == KG_DEPTH16  ? D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL
              : format <= KG_SRGBA8 ? D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET
                                    : 0;
    D3D12_CLEAR_VALUE clear = {0};
    clear.Format = format == KG_DEPTH16 ? DXGI_FORMAT_D16_UNORM : d.Format;
    if (format == KG_DEPTH16)
        clear.DepthStencil.Depth = 1;
    return kp_result(v,
                     ID3D12Device_CreateCommittedResource(v->device, &heap, 0, &d, D3D12_RESOURCE_STATE_COMMON,
                                                          d.Flags ? &clear : NULL, &IID_ID3D12Resource, (void **)out),
                     "create texture");
}

static unsigned char *kp_mips(unsigned w, unsigned h, unsigned format, const unsigned char *src) {
    unsigned channels = format == KG_R8 ? 1 : 4;
    size_t total = 0;
    for (unsigned x = w, y = h;; x = x > 1 ? x / 2 : 1, y = y > 1 ? y / 2 : 1) {
        total += (size_t)x * y * channels;
        if (x == 1 && y == 1)
            break;
    }
    unsigned char *all = malloc(total);
    if (!all)
        return NULL;
    memcpy(all, src, (size_t)w * h * channels);
    unsigned char *from = all, *to = all + (size_t)w * h * channels;
    while (w > 1 || h > 1) {
        unsigned nw = w > 1 ? w / 2 : 1, nh = h > 1 ? h / 2 : 1;
        for (unsigned y = 0; y < nh; y++)
            for (unsigned x = 0; x < nw; x++)
                for (unsigned c = 0; c < channels; c++) {
                    float sum = 0;
                    float left = (float)x * w / nw, right = (float)(x + 1) * w / nw;
                    float top = (float)y * h / nh, bottom = (float)(y + 1) * h / nh;
                    for (unsigned sy = (unsigned)top; sy < h && (float)sy < bottom; sy++)
                        for (unsigned sx = (unsigned)left; sx < w && (float)sx < right; sx++) {
                            float weight = (fminf(right, (float)sx + 1) - fmaxf(left, (float)sx)) *
                                           (fminf(bottom, (float)sy + 1) - fmaxf(top, (float)sy));
                            float a = from[((size_t)sy * w + sx) * channels + c] / 255.f;
                            if (format == KG_SRGBA8 && c < 3)
                                a = a <= .04045f ? a / 12.92f : powf((a + .055f) / 1.055f, 2.4f);
                            sum += a * weight;
                        }
                    sum /= (right - left) * (bottom - top);
                    if (format == KG_SRGBA8 && c < 3)
                        sum = sum <= .0031308f ? 12.92f * sum : 1.055f * powf(sum, 1 / 2.4f) - .055f;
                    to[((size_t)y * nw + x) * channels + c] = (unsigned char)(sum * 255 + .5f);
                }
        from = to;
        to += (size_t)nw * nh * channels;
        w = nw;
        h = nh;
    }
    return all;
}

static int kp_make_texture(kp_device *v, kp_resource *r, unsigned w, unsigned h, unsigned format, const void *data,
                           unsigned bytes, unsigned levels) {
    (void)bytes;
    unsigned char *generated = NULL;
    if (!levels) {
        if (format > KG_SRGBA8 || !data)
            return kg_fail(v->cpu, "D3D12 automatic mips require color pixels");
        generated = kp_mips(w, h, format, data);
        if (!generated)
            return kg_fail(v->cpu, "allocate texture mips");
        data = generated;
        levels = 1;
        for (unsigned n = w > h ? w : h; n > 1; n /= 2)
            levels++;
    }
    int ok = kp_texture_resource(v, &r->resource, w, h, format, levels);
    if (!ok) {
        free(generated);
        return 0;
    }
    r->state = D3D12_RESOURCE_STATE_COMMON;
    if (data) {
        D3D12_RESOURCE_DESC desc = ID3D12Resource_GetDesc(r->resource);
        D3D12_PLACED_SUBRESOURCE_FOOTPRINT footprints[32];
        UINT rows[32];
        UINT64 row_sizes[32], total = 0;
        ID3D12Device_GetCopyableFootprints(v->device, &desc, 0, levels, 0, footprints, rows, row_sizes, &total);
        ID3D12Resource *upload = NULL;
        if (total > UINT_MAX || !kp_buffer_resource(v, &upload, (unsigned)total, D3D12_HEAP_TYPE_UPLOAD,
                                                    D3D12_RESOURCE_STATE_GENERIC_READ)) {
            free(generated);
            return 0;
        }
        unsigned char *mapped = NULL;
        D3D12_RANGE empty = {0, 0};
        ok = kp_result(v, ID3D12Resource_Map(upload, 0, &empty, (void **)&mapped), "map texture upload");
        if (ok) {
            const unsigned char *src = data;
            memset(mapped, 0, (size_t)total);
            for (unsigned n = 0; n < levels; n++) {
                for (unsigned y = 0; y < rows[n]; y++)
                    memcpy(mapped + footprints[n].Offset + (size_t)y * footprints[n].Footprint.RowPitch,
                           src + (size_t)y * row_sizes[n], (size_t)row_sizes[n]);
                src += (size_t)rows[n] * row_sizes[n];
            }
            ID3D12Resource_Unmap(upload, 0, NULL);
            ok = kp_upload_begin(v);
            if (ok) {
                kp_transition(v->upload_list, r, D3D12_RESOURCE_STATE_COPY_DEST);
                for (unsigned n = 0; n < levels; n++) {
                    D3D12_TEXTURE_COPY_LOCATION src = {0}, dst = {0};
                    src.pResource = upload;
                    src.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
                    src.PlacedFootprint = footprints[n];
                    dst.pResource = r->resource;
                    dst.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
                    dst.SubresourceIndex = n;
                    ID3D12GraphicsCommandList_CopyTextureRegion(v->upload_list, &dst, 0, 0, 0, &src, NULL);
                }
                kp_transition(v->upload_list, r, D3D12_RESOURCE_STATE_COMMON);
                ok = kp_upload_end(v);
            }
        }
        KP_RELEASE(upload);
        if (!ok) {
            free(generated);
            return 0;
        }
    }
    free(generated);
    unsigned index = (unsigned)(r - v->resources[KG_TEX]);
    D3D12_SHADER_RESOURCE_VIEW_DESC view = {0};
    view.Format = format == KG_DEPTH16 ? DXGI_FORMAT_R16_UNORM : kp_format(format);
    view.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
    view.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
    view.Texture2D.MipLevels = levels;
    ID3D12Device_CreateShaderResourceView(v->device, r->resource, &view, kp_cpu(v->views, v->view_step, index));
    if (format == KG_DEPTH16) {
        D3D12_DEPTH_STENCIL_VIEW_DESC z = {0};
        z.Format = DXGI_FORMAT_D16_UNORM;
        z.ViewDimension = D3D12_DSV_DIMENSION_TEXTURE2D;
        ID3D12Device_CreateDepthStencilView(v->device, r->resource, &z, kp_cpu(v->dsvs, v->dsv_step, index));
    } else if (format <= KG_SRGBA8)
        ID3D12Device_CreateRenderTargetView(v->device, r->resource, NULL, kp_cpu(v->rtvs, v->rtv_step, index));
    return 1;
}

static int kp_write_chunk(kp_device *v, kp_resource *r, const kg_upload_plan *plan, const uint8_t *pixels) {
    D3D12_PLACED_SUBRESOURCE_FOOTPRINT footprints[sizeof plan->rects / sizeof *plan->rects];
    UINT64 total = 0;
    for (unsigned n = 0; n < plan->count; ++n) {
        const kg_upload_rect *a = &plan->rects[n];
        unsigned pitch = (a->width * 4 + D3D12_TEXTURE_DATA_PITCH_ALIGNMENT - 1) & ~(D3D12_TEXTURE_DATA_PITCH_ALIGNMENT - 1);
        total = (total + D3D12_TEXTURE_DATA_PLACEMENT_ALIGNMENT - 1) & ~((UINT64)D3D12_TEXTURE_DATA_PLACEMENT_ALIGNMENT - 1);
        footprints[n] = (D3D12_PLACED_SUBRESOURCE_FOOTPRINT){total, {DXGI_FORMAT_R8G8B8A8_UNORM, a->width, a->height, 1, pitch}};
        total += (UINT64)pitch * a->height;
    }
    if (total > UINT_MAX)
        return kg_fail(v->cpu, "D3D12 texture chunk too large");
    ID3D12Resource *upload = NULL;
    if (!kp_buffer_resource(v, &upload, (unsigned)total, D3D12_HEAP_TYPE_UPLOAD, D3D12_RESOURCE_STATE_GENERIC_READ))
        return 0;
    unsigned char *mapped = NULL;
    D3D12_RANGE empty = {0, 0};
    int ok = kp_result(v, ID3D12Resource_Map(upload, 0, &empty, (void **)&mapped), "map texture chunk");
    if (ok) {
        for (unsigned n = 0; n < plan->count; ++n) {
            const kg_upload_rect *a = &plan->rects[n];
            unsigned row = a->width * 4;
            for (unsigned y = 0; y < a->height; ++y)
                memcpy(mapped + footprints[n].Offset + (size_t)y * footprints[n].Footprint.RowPitch,
                       pixels + a->offset + (size_t)y * row, row);
        }
        ID3D12Resource_Unmap(upload, 0, NULL);
        ok = kp_upload_begin(v);
    }
    if (ok) {
        kp_transition(v->upload_list, r, D3D12_RESOURCE_STATE_COPY_DEST);
        for (unsigned n = 0; n < plan->count; ++n) {
            const kg_upload_rect *a = &plan->rects[n];
            D3D12_TEXTURE_COPY_LOCATION src = {0}, dst = {0};
            src.pResource = upload;
            src.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
            src.PlacedFootprint = footprints[n];
            dst.pResource = r->resource;
            dst.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
            dst.SubresourceIndex = a->level;
            ID3D12GraphicsCommandList_CopyTextureRegion(v->upload_list, &dst, a->x, a->y, 0, &src, NULL);
        }
        kp_transition(v->upload_list, r, D3D12_RESOURCE_STATE_COMMON);
        ok = kp_upload_end(v);
    }
    KP_RELEASE(upload);
    return ok;
}

static int kp_make_sampler(kp_device *v, kp_resource *r, unsigned linear, unsigned repeat, unsigned mips) {
    D3D12_SAMPLER_DESC d = {0};
    d.Filter = linear ? D3D12_FILTER_MIN_MAG_MIP_LINEAR : D3D12_FILTER_MIN_MAG_MIP_POINT;
    d.AddressU = d.AddressV = d.AddressW = repeat ? D3D12_TEXTURE_ADDRESS_MODE_WRAP : D3D12_TEXTURE_ADDRESS_MODE_CLAMP;
    d.MaxLOD = mips ? D3D12_FLOAT32_MAX : 0;
    d.MaxAnisotropy = 1;
    d.ComparisonFunc = D3D12_COMPARISON_FUNC_ALWAYS;
    ID3D12Device_CreateSampler(v->device, &d,
                               kp_cpu(v->samplers, v->sampler_step, (unsigned)(r - v->resources[KG_SAMP])));
    return 1;
}

static DXGI_FORMAT kp_attr(const kg_attr *a) {
    static const DXGI_FORMAT types[4][4] = {
        {DXGI_FORMAT_R32_FLOAT, DXGI_FORMAT_R32G32_FLOAT, DXGI_FORMAT_R32G32B32_FLOAT, DXGI_FORMAT_R32G32B32A32_FLOAT},
        {DXGI_FORMAT_R16_FLOAT, DXGI_FORMAT_R16G16_FLOAT, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_R16G16B16A16_FLOAT},
        {DXGI_FORMAT_R8_UNORM, DXGI_FORMAT_R8G8_UNORM, DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_R8G8B8A8_UNORM},
        {DXGI_FORMAT_R32_UINT, DXGI_FORMAT_R32G32_UINT, DXGI_FORMAT_R32G32B32_UINT, DXGI_FORMAT_R32G32B32A32_UINT}};
    return types[a->format][a->components - 1];
}

static int kp_make_pipeline(kp_device *v, kp_resource *r, const kg_pipeline_desc *p) {
    if (!p->vertex || !p->fragment || p->vertex_len < 4 || p->fragment_len < 4 || memcmp(p->vertex, "DXBC", 4) ||
        memcmp(p->fragment, "DXBC", 4))
        return kg_fail(v->cpu, "D3D12 requires offline DXIL/DXBC");
    D3D12_INPUT_ELEMENT_DESC attrs[16] = {0};
    for (unsigned n = 0; n < p->attr_count; n++) {
        kg_attr a = p->attrs[n];
        attrs[n].SemanticName = "TEXCOORD";
        attrs[n].SemanticIndex = a.location;
        attrs[n].Format = kp_attr(&a);
        if (attrs[n].Format == DXGI_FORMAT_UNKNOWN)
            return kg_fail(v->cpu, "D3D12 unsupported vertex format");
        attrs[n].InputSlot = a.instance ? 1 : 0;
        attrs[n].AlignedByteOffset = a.offset;
        attrs[n].InputSlotClass =
            a.instance ? D3D12_INPUT_CLASSIFICATION_PER_INSTANCE_DATA : D3D12_INPUT_CLASSIFICATION_PER_VERTEX_DATA;
        attrs[n].InstanceDataStepRate = a.instance ? 1 : 0;
    }
    D3D12_GRAPHICS_PIPELINE_STATE_DESC d = {0};
    d.pRootSignature = v->root;
    d.VS = (D3D12_SHADER_BYTECODE){p->vertex, p->vertex_len};
    d.PS = (D3D12_SHADER_BYTECODE){p->fragment, p->fragment_len};
    d.InputLayout = (D3D12_INPUT_LAYOUT_DESC){attrs, p->attr_count};
    d.SampleMask = UINT_MAX;
    d.SampleDesc.Count = 1;
    d.NumRenderTargets = 1;
    d.PrimitiveTopologyType = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;
    d.RasterizerState.FillMode = D3D12_FILL_MODE_SOLID;
    d.RasterizerState.CullMode = p->cull == KG_CULL_BACK ? D3D12_CULL_MODE_BACK : p->cull == KG_CULL_FRONT ? D3D12_CULL_MODE_FRONT
                                                                                                           : D3D12_CULL_MODE_NONE;
    d.RasterizerState.FrontCounterClockwise = TRUE;
    d.RasterizerState.DepthClipEnable = TRUE;
    d.DepthStencilState.DepthEnable = p->depth_test;
    d.DepthStencilState.DepthWriteMask = p->depth_write ? D3D12_DEPTH_WRITE_MASK_ALL : D3D12_DEPTH_WRITE_MASK_ZERO;
    d.DepthStencilState.DepthFunc = D3D12_COMPARISON_FUNC_LESS_EQUAL;
    d.DepthStencilState.FrontFace.StencilFailOp = d.DepthStencilState.FrontFace.StencilDepthFailOp =
        d.DepthStencilState.FrontFace.StencilPassOp = D3D12_STENCIL_OP_KEEP;
    d.DepthStencilState.FrontFace.StencilFunc = D3D12_COMPARISON_FUNC_ALWAYS;
    d.DepthStencilState.BackFace = d.DepthStencilState.FrontFace;
    D3D12_RENDER_TARGET_BLEND_DESC *b = &d.BlendState.RenderTarget[0];
    b->BlendEnable = p->blend != KG_OPAQUE;
    b->SrcBlend = (p->blend == KG_MULTIPLY || p->blend == KG_LIGHT) ? D3D12_BLEND_DEST_COLOR : D3D12_BLEND_SRC_ALPHA;
    b->DestBlend = (p->blend == KG_ADD || p->blend == KG_LIGHT) ? D3D12_BLEND_ONE
                   : p->blend == KG_MULTIPLY                    ? D3D12_BLEND_ZERO
                                                                : D3D12_BLEND_INV_SRC_ALPHA;
    b->BlendOp = b->BlendOpAlpha = D3D12_BLEND_OP_ADD;
    b->SrcBlendAlpha = p->blend >= KG_ADD ? D3D12_BLEND_ZERO : D3D12_BLEND_ONE;
    b->DestBlendAlpha = p->blend >= KG_ADD ? D3D12_BLEND_ONE : D3D12_BLEND_INV_SRC_ALPHA;
    b->LogicOp = D3D12_LOGIC_OP_NOOP;
    b->RenderTargetWriteMask = D3D12_COLOR_WRITE_ENABLE_ALL;
    DXGI_FORMAT colors[] = {DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM_SRGB,
                            DXGI_FORMAT_B8G8R8A8_UNORM};
    for (unsigned c = 0; c < 4; c++)
        for (unsigned z = 0; z < 2; z++) {
            d.RTVFormats[0] = colors[c];
            d.DSVFormat = z ? DXGI_FORMAT_D16_UNORM : DXGI_FORMAT_UNKNOWN;
            d.DepthStencilState.DepthEnable = z && p->depth_test;
            if (!kp_result(v,
                           ID3D12Device_CreateGraphicsPipelineState(v->device, &d, &IID_ID3D12PipelineState,
                                                                    (void **)&r->pipelines[c][z]),
                           "create PSO"))
                return 0;
        }
    return 1;
}

static unsigned kp_resource_index(kp_device *v, kg_handle h, unsigned kind) {
    kg_resource *r = kg_resource_get(v->cpu, h, kind, 1);
    return r ? (unsigned)(r - v->cpu->resources[kind]) : v->resource_count;
}

static int kp_descriptors(kp_device *v, kp_frame *f, unsigned command, const kg_draw *d, const kg_pipeline_desc *p) {
    kg_handle samplers[8] = {0};
    for (unsigned n = 0; n < p->binding_count; n++)
        samplers[p->bindings[n].sampler_slot] = d->samplers[p->bindings[n].sampler_slot];
    uint32_t hash = 2166136261u;
    kg_handle textures[8] = {0};
    uint32_t view_hash = 2166136261u;
    for (unsigned n = 0; n < 8; n++) {
        hash = (hash ^ (uint32_t)samplers[n]) * 16777619u;
        hash = (hash ^ (uint32_t)(samplers[n] >> 32)) * 16777619u;
    }
    unsigned pos = hash & 511;
    while (f->sampler_cache[pos].live && memcmp(f->sampler_cache[pos].handles, samplers, sizeof samplers))
        pos = (pos + 1) & 511;
    kp_sampler_entry *entry = &f->sampler_cache[pos];
    if (!entry->live) {
        if (f->sampler_count == 256)
            return kg_fail(v->cpu, "D3D12 frame exceeds 256 distinct sampler tables");
        entry->live = 1;
        entry->index = f->sampler_count++;
        memcpy(entry->handles, samplers, sizeof samplers);
        for (unsigned n = 0; n < 8; n++)
            ID3D12Device_CopyDescriptorsSimple(
                v->device, 1, kp_cpu(f->samplers, v->sampler_step, entry->index * 8 + n),
                kp_cpu(v->samplers, v->sampler_step, kp_resource_index(v, samplers[n], KG_SAMP)),
                D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER);
    }
    for (unsigned n = 0; n < 8; n++) {
        kg_handle tex = 0;
        for (unsigned b = 0; b < p->binding_count; b++)
            if (p->bindings[b].texture_slot == n)
                tex = d->textures[n];
        if (tex)
            kp_transition(f->list, kp_handle_resource(v, tex, KG_TEX),
                          D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE | D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        textures[n] = tex;
        view_hash = (view_hash ^ (uint32_t)tex) * 16777619u;
        view_hash = (view_hash ^ (uint32_t)(tex >> 32)) * 16777619u;
    }
    view_hash ^= view_hash >> 16;
    view_hash *= 0x7feb352du;
    view_hash ^= view_hash >> 15;
    kp_sampler_entry *views = &f->view_cache[view_hash & 63];
    if (!views->live || memcmp(views->handles, textures, sizeof textures)) {
        for (unsigned n = 0; n < 8; n++)
            ID3D12Device_CopyDescriptorsSimple(
                v->device, 1, kp_cpu(f->views, v->view_step, command * 8 + n),
                kp_cpu(v->views, v->view_step, kp_resource_index(v, textures[n], KG_TEX)),
                D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
        views->live = 1;
        views->index = command;
        memcpy(views->handles, textures, sizeof textures);
    }
    if (f->bound_views != views->index) {
        ID3D12GraphicsCommandList_SetGraphicsRootDescriptorTable(f->list, 4,
                                                                 kp_gpu(f->views, v->view_step, views->index * 8));
        f->bound_views = views->index;
    }
    if (f->bound_samplers != entry->index) {
        ID3D12GraphicsCommandList_SetGraphicsRootDescriptorTable(
            f->list, 5, kp_gpu(f->samplers, v->sampler_step, entry->index * 8));
        f->bound_samplers = entry->index;
    }
    return 1;
}

static int kp_execute(kp_device *v, kg_frame *cpu) {
    kp_frame *f = &v->frames[v->cpu->slot];
    kp_dynamic_ready(v);
    if (!kp_result(v, ID3D12CommandAllocator_Reset(f->allocator), "reset allocator") ||
        !kp_result(v, ID3D12GraphicsCommandList_Reset(f->list, f->allocator, NULL), "reset list"))
        return 0;
    memset(f->sampler_cache, 0, sizeof f->sampler_cache);
    memset(f->view_cache, 0, sizeof f->view_cache);
    f->bound_views = f->bound_samplers = UINT_MAX;
    f->sampler_count = 0;
    ID3D12GraphicsCommandList *list = f->list;
    f->timed = v->cpu->profiling && v->cpu->caps.timestamp_queries;
    if (f->timed)
        ID3D12GraphicsCommandList_EndQuery(list, f->timers, D3D12_QUERY_TYPE_TIMESTAMP, 0);
    ID3D12DescriptorHeap *heaps[] = {f->views, f->samplers};
    ID3D12GraphicsCommandList_SetDescriptorHeaps(list, 2, heaps);
    ID3D12GraphicsCommandList_SetGraphicsRootSignature(list, v->root);
    ID3D12GraphicsCommandList_IASetPrimitiveTopology(list, D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    unsigned image = v->swapchain ? IDXGISwapChain3_GetCurrentBackBufferIndex(v->swapchain) : 0;
    int surface_used = 0, has_depth = 0;
    unsigned color_format = 0;
    kg_pass pass = {0};
    kg_handle bound = 0;
    uint32_t bound_uniforms[4] = {UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX};
    D3D12_CPU_DESCRIPTOR_HANDLE rtv = {0}, dsv = {0};
    for (unsigned n = 0; n < cpu->count; n++) {
        kg_command *c = &cpu->commands[cpu->order[n]];
        if (c->kind == 1) {
            pass = c->pass;
            kg_resource *target = kg_resource_get(v->cpu, pass.target, KG_TARGET, 1);
            has_depth = target ? target->depth != 0 : 1;
            if (target) {
                kg_resource *color = kg_resource_get(v->cpu, target->color, KG_TEX, 1);
                color_format = color->format;
                kp_transition(list, kp_handle_resource(v, target->color, KG_TEX), D3D12_RESOURCE_STATE_RENDER_TARGET);
                rtv = kp_cpu(v->rtvs, v->rtv_step, kp_resource_index(v, target->color, KG_TEX));
                if (has_depth) {
                    kp_transition(list, kp_handle_resource(v, target->depth, KG_TEX), D3D12_RESOURCE_STATE_DEPTH_WRITE);
                    dsv = kp_cpu(v->dsvs, v->dsv_step, kp_resource_index(v, target->depth, KG_TEX));
                }
            } else {
                color_format = 3;
                if (!surface_used) {
                    kp_barrier(list, v->backbuffers[image], D3D12_RESOURCE_STATE_PRESENT,
                               D3D12_RESOURCE_STATE_RENDER_TARGET);
                    surface_used = 1;
                }
                rtv = kp_cpu(v->rtvs, v->rtv_step, v->resource_count + image);
                dsv = kp_cpu(v->dsvs, v->dsv_step, v->resource_count + v->cpu->slot);
            }
            ID3D12GraphicsCommandList_OMSetRenderTargets(list, 1, &rtv, FALSE, has_depth ? &dsv : NULL);
            D3D12_VIEWPORT view = {0, 0, (float)pass.width, (float)pass.height, 0, 1};
            ID3D12GraphicsCommandList_RSSetViewports(list, 1, &view);
            if (pass.color_load == KG_CLEAR)
                ID3D12GraphicsCommandList_ClearRenderTargetView(list, rtv, pass.color, 0, NULL);
            if (has_depth && pass.depth_load == KG_CLEAR)
                ID3D12GraphicsCommandList_ClearDepthStencilView(list, dsv, D3D12_CLEAR_FLAG_DEPTH, pass.depth, 0, 0,
                                                                NULL);
            bound = 0;
        } else if (c->kind == 2) {
            kg_draw *d = &c->draw;
            uint32_t box[4];
            if (!kp_scissor(d, &pass, box))
                continue;
            D3D12_RECT rect = {(LONG)box[0], (LONG)box[1], (LONG)(box[0] + box[2]), (LONG)(box[1] + box[3])};
            ID3D12GraphicsCommandList_RSSetScissorRects(list, 1, &rect);
            kg_resource *p = kg_resource_get(v->cpu, d->pipeline, KG_PIPE, 1);
            kp_resource *r = kp_res(v, p, KG_PIPE);
            if (bound != d->pipeline) {
                ID3D12GraphicsCommandList_SetPipelineState(list, r->pipelines[color_format][has_depth]);
                bound = d->pipeline;
                ++v->cpu->stats.state_changes;
            }
            if (!kp_descriptors(v, f, n, d, &p->pipeline))
                return 0;
            for (unsigned b = 0; b < p->pipeline.block_count; b++) {
                unsigned slot = p->pipeline.blocks[b].slot;
                if (bound_uniforms[slot] == d->uniform_offsets[slot])
                    continue;
                ID3D12GraphicsCommandList_SetGraphicsRootConstantBufferView(
                    list, slot, ID3D12Resource_GetGPUVirtualAddress(f->streams[KG_UNIFORM]) + d->uniform_offsets[slot]);
                bound_uniforms[slot] = d->uniform_offsets[slot];
            }
            D3D12_VERTEX_BUFFER_VIEW views[2];
            unsigned kinds[] = {KG_VERTEX, KG_INSTANCE};
            kg_handle handles[] = {d->vertices, d->instances};
            unsigned offsets[] = {d->vertex_offset, d->instance_offset};
            for (unsigned b = 0; b < (p->pipeline.instance_stride ? 2u : 1u); b++) {
                ID3D12Resource *buffer =
                    handles[b] ? kp_vertex_buffer(v, handles[b]) : f->streams[kinds[b]];
                D3D12_RESOURCE_DESC desc = ID3D12Resource_GetDesc(buffer);
                views[b].BufferLocation = ID3D12Resource_GetGPUVirtualAddress(buffer) + offsets[b];
                views[b].SizeInBytes = (UINT)desc.Width - offsets[b];
                views[b].StrideInBytes = b ? p->pipeline.instance_stride : p->pipeline.stride;
            }
            ID3D12GraphicsCommandList_IASetVertexBuffers(list, 0, p->pipeline.instance_stride ? 2 : 1, views);
            unsigned count = d->instance_count ? d->instance_count : 1;
            if (d->index_size) {
                ID3D12Resource *buffer =
                    d->indices ? kp_handle_resource(v, d->indices, KG_BUFF)->resource : f->streams[KG_INDEX];
                D3D12_RESOURCE_DESC desc = ID3D12Resource_GetDesc(buffer);
                D3D12_INDEX_BUFFER_VIEW index = {ID3D12Resource_GetGPUVirtualAddress(buffer) + d->index_offset,
                                                 (UINT)desc.Width - d->index_offset,
                                                 d->index_size == 2 ? DXGI_FORMAT_R16_UINT : DXGI_FORMAT_R32_UINT};
                ID3D12GraphicsCommandList_IASetIndexBuffer(list, &index);
                ID3D12GraphicsCommandList_DrawIndexedInstanced(list, d->count, count, 0, 0, 0);
            } else
                ID3D12GraphicsCommandList_DrawInstanced(list, d->count, count, 0, 0);
            ++v->cpu->stats.state_changes;
        }
    }
    int capture = surface_used && v->capture_requested;
    if (surface_used) {
        if (capture) {
            kp_barrier(list, v->backbuffers[image], D3D12_RESOURCE_STATE_RENDER_TARGET,
                       D3D12_RESOURCE_STATE_COPY_SOURCE);
            D3D12_TEXTURE_COPY_LOCATION src = {0}, dst = {0};
            src.pResource = v->backbuffers[image];
            src.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
            dst.pResource = v->readback;
            dst.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
            dst.PlacedFootprint = v->footprint;
            ID3D12GraphicsCommandList_CopyTextureRegion(list, &dst, 0, 0, 0, &src, NULL);
        }
        kp_barrier(list, v->backbuffers[image],
                   capture ? D3D12_RESOURCE_STATE_COPY_SOURCE : D3D12_RESOURCE_STATE_RENDER_TARGET,
                   D3D12_RESOURCE_STATE_PRESENT);
    }
    if (f->timed) {
        ID3D12GraphicsCommandList_EndQuery(list, f->timers, D3D12_QUERY_TYPE_TIMESTAMP, 1);
        ID3D12GraphicsCommandList_ResolveQueryData(list, f->timers, D3D12_QUERY_TYPE_TIMESTAMP, 0, 2, f->timer_readback, 0);
    }
    if (!kp_result(v, ID3D12GraphicsCommandList_Close(list), "close frame"))
        return 0;
    ID3D12CommandList *lists[] = {(ID3D12CommandList *)list};
    ID3D12CommandQueue_ExecuteCommandLists(v->queue, 1, lists);
    f->serial = ++v->serial;
    if (!kp_result(v, ID3D12CommandQueue_Signal(v->queue, v->fence, f->serial), "signal frame"))
        return 0;
    if (capture) {
        v->capture_serial = f->serial;
        v->capture_requested = 0;
    }
    if (surface_used) {
        HRESULT hr = IDXGISwapChain3_Present(v->swapchain, v->vsync ? 1 : 0, DXGI_PRESENT_DO_NOT_WAIT);
        v->present_pending = hr == DXGI_ERROR_WAS_STILL_DRAWING;
        v->occluded = hr == DXGI_STATUS_OCCLUDED;
        if (!v->present_pending)
            v->latency_acquired = 0;
        if (FAILED(hr) && !v->present_pending)
            return kp_result(v, hr, "present");
    }
    return 1;
}

static int kp_frame_ready(kp_device *v) {
    if (!v->window)
        return 1;
    if (v->occluded) {
        HRESULT hr = IDXGISwapChain3_Present(v->swapchain, 0, DXGI_PRESENT_TEST);
        if (hr == DXGI_STATUS_OCCLUDED)
            return 0;
        if (!kp_result(v, hr, "test occlusion"))
            return -1;
        v->occluded = 0;
    }
    if (v->present_pending) {
        HRESULT hr = IDXGISwapChain3_Present(v->swapchain, v->vsync ? 1 : 0, DXGI_PRESENT_DO_NOT_WAIT);
        if (hr == DXGI_ERROR_WAS_STILL_DRAWING)
            return 0;
        if (!kp_result(v, hr, "retry present"))
            return -1;
        v->present_pending = v->latency_acquired = 0;
        v->occluded = hr == DXGI_STATUS_OCCLUDED;
        if (v->occluded)
            return 0;
    }
    if (!v->latency || v->latency_acquired)
        return 1;
    DWORD r = WaitForSingleObject(v->latency, 0);
    if (r == WAIT_TIMEOUT)
        return 0;
    if (r != WAIT_OBJECT_0) {
        kg_fail(v->cpu, "DXGI frame latency failed");
        return -1;
    }
    v->latency_acquired = 1;
    return 1;
}

static void kp_detach(kp_device *v) {
    kp_wait_idle(v);
    kp_drop_surface(v);
}

static int kp_configure(kp_device *v, void *window, uint32_t w, uint32_t h, int vsync) {
    kp_detach(v);
    IDXGIFactory4 *factory = NULL;
    IDXGISwapChain1 *swap = NULL;
    int ok = 0;
    if (!kp_result(v, CreateDXGIFactory1(&IID_IDXGIFactory4, (void **)&factory), "create DXGI factory"))
        goto done;
    DXGI_SWAP_CHAIN_DESC1 d = {0};
    d.Width = w;
    d.Height = h;
    d.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    d.SampleDesc.Count = 1;
    d.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    d.BufferCount = v->frame_count;
    d.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    d.Flags = DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT;
    if (!kp_result(v,
                   IDXGIFactory4_CreateSwapChainForHwnd(factory, (IUnknown *)v->queue, window, &d, NULL, NULL, &swap),
                   "create D3D12 swapchain") ||
        !kp_result(v, IDXGISwapChain1_QueryInterface(swap, &IID_IDXGISwapChain3, (void **)&v->swapchain),
                   "get swapchain3"))
        goto done;
    IDXGIFactory4_MakeWindowAssociation(factory, window, DXGI_MWA_NO_ALT_ENTER);
    HRESULT hr = IDXGISwapChain3_SetMaximumFrameLatency(v->swapchain, v->frame_count - 1);
    if (SUCCEEDED(hr))
        v->latency = IDXGISwapChain3_GetFrameLatencyWaitableObject(v->swapchain);
    else if (hr != E_NOTIMPL && hr != E_NOINTERFACE) {
        kp_result(v, hr, "set frame latency");
        goto done;
    }
    for (unsigned n = 0; n < v->frame_count; n++) {
        if (!kp_result(v, IDXGISwapChain3_GetBuffer(v->swapchain, n, &IID_ID3D12Resource, (void **)&v->backbuffers[n]),
                       "get backbuffer") ||
            !kp_texture_resource(v, &v->frames[n].depth, w, h, KG_DEPTH16, 1))
            goto done;
        ID3D12Device_CreateRenderTargetView(v->device, v->backbuffers[n], NULL,
                                            kp_cpu(v->rtvs, v->rtv_step, v->resource_count + n));
        D3D12_DEPTH_STENCIL_VIEW_DESC z = {0};
        z.Format = DXGI_FORMAT_D16_UNORM;
        z.ViewDimension = D3D12_DSV_DIMENSION_TEXTURE2D;
        ID3D12Device_CreateDepthStencilView(
            v->device, v->frames[n].depth, &z,
            kp_cpu(v->dsvs, v->dsv_step, v->resource_count + n)); /* Default depth has no CPU resource record. */
        if (!kp_upload_begin(v))
            goto done;
        kp_barrier(v->upload_list, v->frames[n].depth, D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_DEPTH_WRITE);
        if (!kp_upload_end(v))
            goto done;
    }
    v->window = window;
    v->width = w;
    v->height = h;
    v->vsync = vsync;
    ok = 1;
done:
    KP_RELEASE(swap);
    KP_RELEASE(factory);
    if (!ok)
        kp_drop_surface(v);
    return ok;
}

static void kp_capture(kp_device *v) {
    if (v->capture_serial)
        return;
    if (!v->readback) {
        D3D12_RESOURCE_DESC desc = ID3D12Resource_GetDesc(v->backbuffers[0]);
        UINT64 bytes;
        ID3D12Device_GetCopyableFootprints(v->device, &desc, 0, 1, 0, &v->footprint, NULL, NULL, &bytes);
        if (bytes > UINT_MAX || !kp_buffer_resource(v, &v->readback, (unsigned)bytes, D3D12_HEAP_TYPE_READBACK,
                                                    D3D12_RESOURCE_STATE_COPY_DEST))
            return;
        v->pixels = malloc((size_t)v->width * v->height * 4);
        if (!v->pixels) {
            KP_RELEASE(v->readback);
            kg_fail(v->cpu, "allocate screenshot");
            return;
        }
    }
    v->capture_requested = 1;
    v->captured_width = v->captured_height = 0;
}

#define KP_FRAME_READY kp_frame_ready
#include "portable_api.h"
#include "native_surface_api.h"
