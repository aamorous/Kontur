/* Browser operations kept behind a narrow numeric WASM bridge. GPU descriptors
 * are created at load time; a bounded content cache reuses immutable bind groups
 * per flight slot, while render-pass state skips redundant encoder calls. */
EM_JS(int, kp_js_prepare, (), {
    let g = globalThis.KonturGPU;
    if (!g) {
        g = globalThis.KonturGPU = {status: 0, error: "", devices: [], next: 1, decoder: new TextDecoder()};
        g.fail = error => {if (g.status !== -1) g.error = String(error); g.status = -1;};
        g.canvases = new WeakMap();
        g.releaseSurface = v => {
            if (v.surface) {v.surface.context.unconfigure(); g.canvases.delete(v.surface.canvas);}
            for (const f of v.frames) {if (f.depth) f.depth.destroy(); f.depth = null; f.depthView = null;}
            const capture = v.capture; v.capture = null;
            if (capture) capture.buffer.destroy();
            v.surface = null; v.drawable = null;
        };
        (async () => {
            try {
                if (!navigator.gpu) throw new Error('WebGPU unavailable (secure context required)');
                const adapter = await navigator.gpu.requestAdapter({powerPreference: 'low-power'});
                if (!adapter) throw new Error('WebGPU adapter unavailable');
                const features = ['texture-compression-astc', 'texture-compression-etc2', 'texture-compression-bc'].filter(f => adapter.features.has(f));
                g.device = await adapter.requestDevice({requiredFeatures: features});
                g.device.addEventListener('uncapturederror', e => g.fail(e.error.message));
                g.device.lost.then(info => g.fail('WebGPU device lost: ' + info.message));
                g.status = 1;
            } catch (e) {g.error = String(e); g.status = -1;}
        })();
    }
    return g.status;
});
EM_JS(void, kp_js_error, (char *out, unsigned capacity), { stringToUTF8(globalThis.KonturGPU ?.error || 'WebGPU not prepared; call kg_webgpu_prepare from the event loop', out, capacity);
});
EM_JS(int, kp_js_open, (unsigned owner, unsigned frames, const uint32_t *capacities, unsigned commands), {
    const g = globalThis.KonturGPU;
    if (!g || g.status !== 1) return 0;
    let v;
    try {
        const d = g.device, usage = [GPUBufferUsage.VERTEX, GPUBufferUsage.INDEX, GPUBufferUsage.UNIFORM, GPUBufferUsage.VERTEX];
        // createBuffer reports validation errors asynchronously, outside catch.
        // Check every stream before allocating or publishing a partial device.
        for (let k = 0; k < 4; k++) if (Math.ceil(HEAPU32[(capacities >> 2) + k] / 4) * 4 > d.limits.maxBufferSize)
            throw new Error('WebGPU frame buffer exceeds device limit');
        v = {device: d, objects: new Map(), frames: [], state: {offsets: new Uint32Array(4), scissor: new Uint32Array(4)}};
        for (let n = 0; n < frames; n++) {
            const f = {streams: [], tail: new Uint8Array(4), bindings: new Array(64), done: true};
            v.frames.push(f);
            for (let k = 0; k < 4; k++) {
                const size = Math.ceil(HEAPU32[(capacities >> 2) + k] / 4) * 4;
                f.streams.push(d.createBuffer({size, usage: usage[k] | GPUBufferUsage.COPY_DST}));
            }
        }
        g.devices[owner] = v;
        return 1;
    } catch (e) {
        if (v) for (const f of v.frames) for (const b of f.streams) b.destroy();
        g.error = String(e); return 0;
    }
});
EM_JS(unsigned, kp_js_limit, (unsigned owner, unsigned kind), {
    const d = globalThis.KonturGPU.devices[owner].device;
    if (kind === 0) return d.limits.minUniformBufferOffsetAlignment;
    if (kind === 1) return d.limits.maxTextureDimension2D;
    if (kind === 3) return d.limits.maxUniformBufferBindingSize;
    return (d.features.has('texture-compression-astc') ? 1 : 0) | (d.features.has('texture-compression-etc2') ? 2 : 0) | (d.features.has('texture-compression-bc') ? 12 : 0);
});
EM_JS(void, kp_js_close, (unsigned owner), {
    const g = globalThis.KonturGPU, v = g?.devices[owner];
    if (!v) return;
    g.releaseSurface(v);
    for (const f of v.frames) for (const b of f.streams) b.destroy();
    g.devices[owner] = null;
});
EM_JS(void, kp_js_destroy, (unsigned owner, int object), {
    const v = globalThis.KonturGPU?.devices[owner];
    if (!v) return;
    const r = v.objects.get(object);
    if (r?.gpu?.destroy) r.gpu.destroy();
    v.objects.delete(object);
    // Cached bind groups must not keep destroyed resources alive indefinitely.
    for (const f of v.frames) f.bindings.fill(undefined);
    v.state.pipeline = v.state.group = v.state.vertex = v.state.index = v.state.instance = null;
});
EM_JS(int, kp_js_poll, (unsigned owner, unsigned slot), {
    const g = globalThis.KonturGPU;
    return g.status < 0 ? -1 : g.devices[owner].frames[slot].done ? 1 : 0;
});
EM_JS(int, kp_js_buffer, (unsigned owner, unsigned kind, const void *data, unsigned bytes), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        const size = Math.ceil(bytes / 4) * 4;
        if (size > v.device.limits.maxBufferSize) throw new Error('WebGPU buffer exceeds device limit');
        const gpu = v.device.createBuffer({size, usage: GPUBufferUsage.COPY_DST | [GPUBufferUsage.VERTEX, GPUBufferUsage.INDEX, GPUBufferUsage.UNIFORM, GPUBufferUsage.VERTEX][kind], mappedAtCreation: true});
        const mapped = new Uint8Array(gpu.getMappedRange());
        if (data) mapped.set(HEAPU8.subarray(data, data + bytes));
        gpu.unmap(); const id = g.next++; v.objects.set(id, {gpu}); return id;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_write_buffer, (unsigned owner, int object, unsigned offset, const void *data, unsigned bytes), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        v.device.queue.writeBuffer(v.objects.get(object).gpu, offset, HEAPU8, data, bytes);
        return 1;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_texture, (unsigned owner, unsigned w, unsigned h, unsigned format, const void *data, unsigned bytes, unsigned levels), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        const generate = !levels;
        if (generate && format > 2) throw new Error('automatic mipmaps require an uncompressed color texture');
        if (generate) levels = Math.floor(Math.log2(Math.max(w, h))) + 1;
        if (format === 3 && data) throw new Error('WebGPU depth upload is not supported');
        const formats = ['rgba8unorm', 'r8unorm', 'rgba8unorm-srgb', 'depth16unorm', 'astc-4x4-unorm', 'astc-6x6-unorm', 'astc-8x8-unorm', 'etc2-rgba8unorm', 'bc3-rgba-unorm', 'bc7-rgba-unorm'];
        const block = format === 5 ? 6 : format === 6 ? 8 : 4;
        if (format >= 4 && (w % block || h % block)) throw new Error('WebGPU compressed base dimensions must be block-aligned');
        const gpu = v.device.createTexture({size: [w, h], format: formats[format], mipLevelCount: levels,
            usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_SRC | (format !== 3 ? GPUTextureUsage.COPY_DST : 0) | (format <= 3 ? GPUTextureUsage.RENDER_ATTACHMENT : 0)});
        let offset = 0;
        if (data) for (let n = 0; n < (generate ? 1 : levels); n++) {
            const compressed = format >= 4, cols = compressed ? Math.ceil(w / block) : w, rows = compressed ? Math.ceil(h / block) : h;
            const row = cols * (compressed ? 16 : format === 1 ? 1 : 4), length = row * rows;
            if (offset + length > bytes) throw new Error('WebGPU mip chain exceeds supplied bytes');
            v.device.queue.writeTexture({texture: gpu, mipLevel: n}, HEAPU8.subarray(data + offset, data + offset + length), {bytesPerRow: row, rowsPerImage: rows}, [compressed ? cols * block : w, compressed ? rows * block : h]);
            offset += length; w = Math.max(1, w >> 1); h = Math.max(1, h >> 1);
        }
        if (generate && levels > 1) {
            // Built once per device/format during resource loading, never in a frame.
            if (!v.mips) {
                const module = v.device.createShaderModule({code: `
                    struct Out { @builtin(position) position:vec4f, @location(0) uv:vec2f };
                    @vertex fn vertex(@builtin(vertex_index) index:u32)->Out {
                        var xy=array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
                        var out:Out; out.position=vec4f(xy[index],0,1); out.uv=xy[index]*vec2f(0.5,-0.5)+vec2f(0.5); return out;
                    }
                    @group(0) @binding(0) var image:texture_2d<f32>;
                    @group(0) @binding(1) var linear_sampler:sampler;
                    @fragment fn fragment(in:Out)->@location(0) vec4f {return textureSampleLevel(image,linear_sampler,in.uv,0);}`});
                v.mips = {module, sampler:v.device.createSampler({minFilter:'linear',magFilter:'linear'}), pipelines:new Map()};
            }
            const cache = v.mips;
            let pipeline = cache.pipelines.get(formats[format]);
            if (!pipeline) {
                pipeline = v.device.createRenderPipeline({layout:'auto',vertex:{module:cache.module,entryPoint:'vertex'},fragment:{module:cache.module,entryPoint:'fragment',targets:[{format:formats[format]}]},primitive:{topology:'triangle-list'}});
                cache.pipelines.set(formats[format],pipeline);
            }
            const encoder = v.device.createCommandEncoder();
            for (let n = 1; n < levels; n++) {
                const input = gpu.createView({baseMipLevel:n-1,mipLevelCount:1}), output = gpu.createView({baseMipLevel:n,mipLevelCount:1});
                const group = v.device.createBindGroup({layout:pipeline.getBindGroupLayout(0),entries:[{binding:0,resource:input},{binding:1,resource:cache.sampler}]});
                const pass = encoder.beginRenderPass({colorAttachments:[{view:output,loadOp:'clear',storeOp:'store'}]});
                pass.setPipeline(pipeline); pass.setBindGroup(0,group); pass.draw(3); pass.end();
            }
            v.device.queue.submit([encoder.finish()]);
        }
        const id = g.next++; v.objects.set(id, {gpu, view: gpu.createView(), renderView: gpu.createView({baseMipLevel: 0, mipLevelCount: 1}), format: formats[format], color: format < 3 ? format : -1}); return id;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_write_texture, (unsigned owner, unsigned object, unsigned level, unsigned x, unsigned y, unsigned w, unsigned h, const void *data), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        v.device.queue.writeTexture({texture: v.objects.get(object).gpu, mipLevel: level, origin: [x, y]},
            HEAPU8.subarray(data, data + w * h * 4), {bytesPerRow: w * 4}, [w, h]);
        return 1;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_sampler, (unsigned owner, unsigned linear, unsigned repeat, unsigned mipmaps), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        const filter = linear ? 'linear' : 'nearest', address = repeat ? 'repeat' : 'clamp-to-edge';
        const gpu = v.device.createSampler({minFilter: filter, magFilter: filter, mipmapFilter: filter, addressModeU: address, addressModeV: address, lodMaxClamp: mipmaps ? 32 : 0});
        const id = g.next++; v.objects.set(id, {gpu}); return id;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_pipeline, (unsigned owner, const char *vs, unsigned vs_len, const char *fs, unsigned fs_len, unsigned stride, unsigned instance_stride,
    const kg_attr *attrs, unsigned attr_count, const uint32_t *blocks, unsigned block_count, const uint32_t *bindings, unsigned binding_count, unsigned blend, unsigned depth_test, unsigned depth_write, unsigned cull), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        if (stride % 4 || instance_stride % 4) throw new Error('WebGPU vertex/instance strides require four-byte alignment');
        if (stride > v.device.limits.maxVertexBufferArrayStride || instance_stride > v.device.limits.maxVertexBufferArrayStride)
            throw new Error('WebGPU vertex/instance stride exceeds device limit');
        const d = v.device, entries = [], slots = [], bindingSlots = [], occupied = new Map();
        const add = (slot, type, desc) => {if (occupied.has(slot)) {if (occupied.get(slot) !== type) throw new Error('WebGPU bindings share one namespace'); return;} occupied.set(slot, type); entries.push({binding: slot, visibility: GPUShaderStage.VERTEX | GPUShaderStage.FRAGMENT, ...desc});};
        for (let n = 0; n < block_count; n++) {const slot = HEAPU32[(blocks >> 2) + n]; slots.push(slot); add(slot, 'buffer', {buffer: {type: 'uniform', hasDynamicOffset: true}});}
        slots.sort((a, b) => a - b);
        for (let n = 0; n < binding_count; n++) {
            const t = HEAPU32[(bindings >> 2) + n * 2], s = HEAPU32[(bindings >> 2) + n * 2 + 1];
            bindingSlots.push([t, s]); add(t, 'texture', {texture: {sampleType: 'float'}}); add(s, 'sampler', {sampler: {type: 'filtering'}});
        }
        const layout = d.createBindGroupLayout({entries}), pipelineLayout = d.createPipelineLayout({bindGroupLayouts: [layout]});
        const vertexAttrs = [], instanceAttrs = [];
        for (let n = 0; n < attr_count; n++) {
            const p = (attrs >> 2) + n * 5, location = HEAPU32[p], count = HEAPU32[p + 1], type = HEAPU32[p + 2], offset = HEAPU32[p + 3], instance = HEAPU32[p + 4];
            if ((type === 1 || type === 2) && count !== 2 && count !== 4) throw new Error('WebGPU half/UNorm attributes require 2/4 components');
            const alignment = Math.min(4, [4, 2, 1, 4][type] * count);
            if (offset % alignment) throw new Error('WebGPU vertex attribute offset is unaligned');
            const format = ['float32', 'float16', 'unorm8', 'uint32'][type] + (count > 1 ? 'x' + count : "");
            (instance ? instanceAttrs : vertexAttrs).push({shaderLocation: location, offset, format});
        }
        const buffers = [{arrayStride: stride, stepMode: 'vertex', attributes: vertexAttrs}];
        if (instance_stride) buffers.push({arrayStride: instance_stride, stepMode: 'instance', attributes: instanceAttrs});
        const vertex = d.createShaderModule({code: g.decoder.decode(HEAPU8.subarray(vs, vs + vs_len))});
        const fragment = d.createShaderModule({code: g.decoder.decode(HEAPU8.subarray(fs, fs + fs_len))});
        const blending = blend === 0 ? undefined : {color: {operation: 'add', srcFactor: (blend === 3 || blend === 4) ? 'dst' : 'src-alpha', dstFactor: (blend === 2 || blend === 4) ? 'one' : blend === 3 ? 'zero' : 'one-minus-src-alpha'}, alpha: {operation: 'add', srcFactor: blend >= 2 ? 'zero' : 'one', dstFactor: blend >= 2 ? 'one' : 'one-minus-src-alpha'}};
        const pipelines = [];
        for (const format of ['rgba8unorm', 'r8unorm', 'rgba8unorm-srgb', 'bgra8unorm']) for (let depth = 0; depth < 2; depth++) pipelines.push(d.createRenderPipeline({
            layout: pipelineLayout, vertex: {module: vertex, entryPoint: 'main', buffers}, fragment: {module: fragment, entryPoint: 'main', targets: [{format, blend: blending}]},
            primitive: {topology: 'triangle-list', frontFace: 'ccw', cullMode: ['none','back','front'][cull]}, depthStencil: depth ? {format: 'depth16unorm', depthWriteEnabled: !!depth_write, depthCompare: depth_test ? 'less-equal' : 'always'} : undefined}));
        const textureSlots = [...new Set(bindingSlots.map(pair => pair[0]))], samplerSlots = [...new Set(bindingSlots.map(pair => pair[1]))];
        const id = g.next++; v.objects.set(id, {pipelines, layout, slots, textureSlots, samplerSlots, instance_stride}); return id;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_begin, (unsigned owner, unsigned slot), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    if (g.status !== 1) return 0;
    try {v.frame = v.frames[slot]; v.drawable = null; v.encoder = v.device.createCommandEncoder(); return 1;} catch (e) {g.error = String(e); return 0;}
});
EM_JS(void, kp_js_upload, (unsigned owner, unsigned kind, const void *data, unsigned bytes), {
    const v = globalThis.KonturGPU.devices[owner], f = v.frame, aligned = Math.floor(bytes / 4) * 4;
    // writeBuffer copies before returning. Aligned streams go straight from WASM
    // memory; only the final 1..3 bytes use a reusable, zero-padded four-byte tail.
    if (aligned) v.device.queue.writeBuffer(f.streams[kind], 0, HEAPU8, data, aligned);
    if (aligned !== bytes) {
        f.tail.fill(0); f.tail.set(HEAPU8.subarray(data + aligned, data + bytes));
        v.device.queue.writeBuffer(f.streams[kind], aligned, f.tail);
    }
});
EM_JS(int, kp_js_pass, (unsigned owner, int color, int depth, unsigned w, unsigned h, unsigned color_load, unsigned color_store, unsigned depth_load, unsigned depth_store, const float *clear, float clear_depth), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        let c, z;
        if (color) {c = v.objects.get(color); z = depth ? v.objects.get(depth) : null;}
        else {
            if (!v.surface) throw new Error('WebGPU canvas is detached');
            if (!v.drawable) v.drawable = v.surface.context.getCurrentTexture();
            c = {renderView: v.drawable.createView(), color: v.surface.format === 'bgra8unorm' ? 3 : 0};
            z = {renderView: v.frame.depthView};
        }
        v.variant = c.color * 2 + (z ? 1 : 0);
        v.pass = v.encoder.beginRenderPass({colorAttachments: [{view: c.renderView, loadOp: color_load === 0 ? 'load' : 'clear', storeOp: color_store ? 'discard' : 'store',
            clearValue: {r: HEAPF32[clear >> 2], g: HEAPF32[(clear >> 2) + 1], b: HEAPF32[(clear >> 2) + 2], a: HEAPF32[(clear >> 2) + 3]}}],
            depthStencilAttachment: z ? {view: z.renderView, depthLoadOp: depth_load === 0 ? 'load' : 'clear', depthStoreOp: depth_store ? 'discard' : 'store', depthClearValue: clear_depth} : undefined});
        // Every encoder starts with independent state, including multiple passes
        // in one submission. Offset snapshots never alias mutable cache entries.
        const state = v.state;
        state.pipeline = state.group = state.vertex = state.index = state.instance = null;
        state.vo = state.io = state.instanceOffset = -1; state.scissor.fill(0xffffffff);
        v.pass.setViewport(0, 0, w, h, 0, 1); return 1;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(void, kp_js_end_pass, (unsigned owner), {const v = globalThis.KonturGPU.devices[owner]; v.pass.end(); v.pass = null;});
EM_JS(int, kp_js_draw, (unsigned owner, unsigned command, int pipeline, int vertex, int index, int instance, unsigned vo, unsigned io, unsigned inst_offset,
    unsigned count, unsigned instances, unsigned index_size, const uint32_t *uniform_offsets, const uint32_t *uniform_sizes, const uint32_t *textures, const uint32_t *samplers, const uint32_t *scissor), {
    const g = globalThis.KonturGPU, v = g.devices[owner], f = v.frame;
    try {
        const p = v.objects.get(pipeline), state = v.state;
        let hash = pipeline;
        for (const slot of p.slots) hash = Math.imul(hash ^ HEAPU32[(uniform_sizes >> 2) + slot], 16777619);
        for (const slot of p.textureSlots) hash = Math.imul(hash ^ HEAPU32[(textures >> 2) + slot], 16777619);
        for (const slot of p.samplerSlots) hash = Math.imul(hash ^ HEAPU32[(samplers >> 2) + slot], 16777619);
        hash ^= hash >>> 16; hash = Math.imul(hash, 0x7feb352d); hash ^= hash >>> 15;
        const bucket = hash & 63;
        let cached = f.bindings[bucket];
        let match = cached && cached.pipeline === pipeline;
        if (match) for (const slot of p.slots) if (cached.sizes[slot] !== HEAPU32[(uniform_sizes >> 2) + slot]) match = false;
        if (match) for (const slot of p.textureSlots) if (cached.textures[slot] !== HEAPU32[(textures >> 2) + slot]) match = false;
        if (match) for (const slot of p.samplerSlots) if (cached.samplers[slot] !== HEAPU32[(samplers >> 2) + slot]) match = false;
        if (!match) {
            const entries = [];
            for (const slot of p.slots) entries.push({binding: slot, resource: {buffer: f.streams[2], offset: 0, size: HEAPU32[(uniform_sizes >> 2) + slot]}});
            for (const slot of p.textureSlots) entries.push({binding: slot, resource: v.objects.get(HEAPU32[(textures >> 2) + slot]).view});
            for (const slot of p.samplerSlots) entries.push({binding: slot, resource: v.objects.get(HEAPU32[(samplers >> 2) + slot]).gpu});
            cached = {pipeline, sizes: HEAPU32.slice(uniform_sizes >> 2, (uniform_sizes >> 2) + 4), textures: HEAPU32.slice(textures >> 2, (textures >> 2) + 8), samplers: HEAPU32.slice(samplers >> 2, (samplers >> 2) + 8),
                group: v.device.createBindGroup({layout: p.layout, entries}), offsets: new Uint32Array(p.slots.length)};
            // Evict only the lookup entry; recorded GPU commands retain the
            // immutable group, so collisions cannot rewrite earlier draws.
            f.bindings[bucket] = cached;
        }
        let bind = state.group !== cached.group;
        for (let n = 0; n < p.slots.length; n++) {
            const offset = HEAPU32[(uniform_offsets >> 2) + p.slots[n]];
            cached.offsets[n] = offset;
            if (state.offsets[n] !== offset) bind = true;
        }
        if (state.pipeline !== p.pipelines[v.variant]) {v.pass.setPipeline(p.pipelines[v.variant]); state.pipeline = p.pipelines[v.variant];}
        if (bind) {
            v.pass.setBindGroup(0, cached.group, cached.offsets); state.group = cached.group;
            state.offsets.set(cached.offsets);
        }
        const vertices = vertex ? v.objects.get(vertex).gpu : f.streams[0];
        if (state.vertex !== vertices || state.vo !== vo) {v.pass.setVertexBuffer(0, vertices, vo); state.vertex = vertices; state.vo = vo;}
        if (p.instance_stride) {
            const instancesBuffer = instance ? v.objects.get(instance).gpu : f.streams[3];
            if (state.instance !== instancesBuffer || state.instanceOffset !== inst_offset) {v.pass.setVertexBuffer(1, instancesBuffer, inst_offset); state.instance = instancesBuffer; state.instanceOffset = inst_offset;}
        }
        let clip = false;
        for (let n = 0; n < 4; n++) if (state.scissor[n] !== HEAPU32[(scissor >> 2) + n]) clip = true;
        if (clip) {for (let n = 0; n < 4; n++) state.scissor[n] = HEAPU32[(scissor >> 2) + n]; v.pass.setScissorRect(state.scissor[0], state.scissor[1], state.scissor[2], state.scissor[3]);}
        if (index_size) {
            const indices = index ? v.objects.get(index).gpu : f.streams[1];
            if (state.index !== indices || state.io !== io || state.indexSize !== index_size) {v.pass.setIndexBuffer(indices, index_size === 2 ? 'uint16' : 'uint32', io); state.index = indices; state.io = io; state.indexSize = index_size;}
            v.pass.drawIndexed(count, instances);
        } else v.pass.draw(count, instances);
        return 1;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_submit, (unsigned owner), {
    const g = globalThis.KonturGPU, v = g.devices[owner], f = v.frame;
    try {
        const capture = v.capture;
        const copying = capture && capture.state === 'requested' && v.drawable;
        if (copying) v.encoder.copyTextureToBuffer({texture: v.drawable}, {buffer: capture.buffer, bytesPerRow: capture.row}, [capture.width, capture.height]);
        f.done = false; v.device.queue.submit([v.encoder.finish()]); v.encoder = null; v.drawable = null;
        v.device.queue.onSubmittedWorkDone().then(() => {f.done = true;}, e => g.fail('WebGPU submit failed: ' + e));
        if (copying) {
            capture.state = 'mapping';
            capture.buffer.mapAsync(GPUMapMode.READ).then(() => {
                if (v.capture !== capture) return;
                const bytes = new Uint8Array(capture.buffer.getMappedRange());
                for (let y = 0; y < capture.height; y++) capture.pixels.set(bytes.subarray(y * capture.row, y * capture.row + capture.width * 4), y * capture.width * 4);
                if (capture.bgra) for (let n = 0; n < capture.pixels.length; n += 4) {const red = capture.pixels[n]; capture.pixels[n] = capture.pixels[n + 2]; capture.pixels[n + 2] = red;}
                capture.buffer.unmap(); capture.state = 'ready';
            }, e => {if (v.capture === capture) {capture.state = 'failed'; g.error = String(e);}});
        }
        return 1;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_configure, (unsigned owner, const char *selector, unsigned width, unsigned height), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        if (g.status !== 1) throw new Error(g.error || 'WebGPU unavailable');
        const canvas = selector ? document.querySelector(UTF8ToString(selector)) : Module.canvas;
        if (!canvas) throw new Error('WebGPU canvas not found');
        const previous = g.canvases.get(canvas);
        if (previous && previous !== v) throw new Error('WebGPU canvas belongs to another device');
        if (v.surface?.canvas === canvas && v.surface.width === width && v.surface.height === height) return 1;
        g.releaseSurface(v);
        const context = canvas.getContext('webgpu');
        if (!context) throw new Error('canvas already belongs to another graphics API');
        if (canvas.width !== width) canvas.width = width;
        if (canvas.height !== height) canvas.height = height;
        const format = navigator.gpu.getPreferredCanvasFormat();
        context.configure({device: v.device, format, alphaMode: 'opaque', usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_SRC});
        v.surface = {canvas, context, width, height, format}; g.canvases.set(canvas, v);
        for (const f of v.frames) {
            f.depth = v.device.createTexture({size: [width, height], format: 'depth16unorm', usage: GPUTextureUsage.RENDER_ATTACHMENT});
            f.depthView = f.depth.createView();
        }
        return 1;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(void, kp_js_detach, (unsigned owner), {
    const g = globalThis.KonturGPU, v = g?.devices[owner];
    if (v) g.releaseSurface(v);
});
EM_JS(int, kp_js_capture, (unsigned owner), {
    const g = globalThis.KonturGPU, v = g.devices[owner];
    try {
        if (!v.surface) throw new Error('WebGPU capture requires a canvas');
        if (v.capture?.state === 'mapping') return 1;
        if (v.capture) v.capture.buffer.destroy();
        const {width, height, format} = v.surface, row = Math.ceil(width * 4 / 256) * 256;
        const buffer = v.device.createBuffer({size: row * height, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ});
        v.capture = {buffer, row, width, height, bgra: format === 'bgra8unorm', state: 'requested', pixels: new Uint8Array(width * height * 4)};
        return 1;
    } catch (e) {g.error = String(e); return 0;}
});
EM_JS(int, kp_js_pixel, (unsigned owner, int x, int y, uint8_t *rgba), {
    const capture = globalThis.KonturGPU?.devices[owner]?.capture;
    if (!capture || capture.state !== 'ready' || x < 0 || y < 0 || x >= capture.width || y >= capture.height) return 0;
    const offset = (y * capture.width + x) * 4;
    HEAPU8.set(capture.pixels.subarray(offset, offset + 4), rgba); return 1;
});
EM_JS(int, kp_js_capture_size, (unsigned owner, uint32_t *size), {
    const capture = globalThis.KonturGPU?.devices[owner]?.capture;
    if (!capture || capture.state !== 'ready') return 0;
    HEAPU32[size >> 2] = capture.width; HEAPU32[(size >> 2) + 1] = capture.height; return 1;
});
EM_JS(int, kp_js_capture_copy, (unsigned owner, uint8_t *pixels), {
    const capture = globalThis.KonturGPU?.devices[owner]?.capture;
    if (!capture || capture.state !== 'ready') return 0;
    HEAPU8.set(capture.pixels, pixels); return 1;
});
