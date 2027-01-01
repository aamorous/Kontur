package compute

import "std:reflect"
import "std:temp"
import vk "vulkan/vulkan.h"

@c("include", "../../../vendor/vulkan/include")

when build.os == "linux" || build.os == "android" {
    @c("lib", "vulkan")
}
when build.os == "windows" {
    @c("lib", "vulkan-1")
}

// Persistent, synchronous single-buffer compute pipeline. The queue belongs
// to this device; a dispatch never waits for a graphics queue.
pub struct Kernel {
    instance: ptr[vk.Instance_T]
    device: ptr[vk.Device_T]
    queue: ptr[vk.Queue_T]
    buffer: ptr[vk.Buffer_T]
    memory: ptr[vk.DeviceMemory_T]
    mapped: ptr[void]
    layout: ptr[vk.DescriptorSetLayout_T]
    pipeline_layout: ptr[vk.PipelineLayout_T]
    pipeline: ptr[vk.Pipeline_T]
    pool: ptr[vk.DescriptorPool_T]
    bindings: ptr[vk.DescriptorSet_T]
    commands: ptr[vk.CommandPool_T]
    command: ptr[vk.CommandBuffer_T]
    capacity, recorded: int
    uniform_offset, uniform_bytes: int
    uniform_layout: string
    gpu: bool
}

@drop
file fun release(k: *Kernel) {
    unsafe {
        d := k.device
        if d != {} {
            vk.DestroyCommandPool(d, k.commands, {})
            vk.DestroyPipeline(d, k.pipeline, {})
            vk.DestroyPipelineLayout(d, k.pipeline_layout, {})
            vk.DestroyDescriptorPool(d, k.pool, {})
            vk.DestroyDescriptorSetLayout(d, k.layout, {})
            if k.mapped != {} {
                vk.UnmapMemory(d, k.memory)
            }
            vk.DestroyBuffer(d, k.buffer, {})
            vk.FreeMemory(d, k.memory, {})
            vk.DestroyDevice(d, {})
        }
        if k.instance != {} {
            vk.DestroyInstance(k.instance, {})
        }
    }
}

// This is the interface check for Kontur-generated compute kernels, not a
// general-purpose SPIR-V validator. The compiler validates the entire module
// with spirv-val. Never pass untrusted bytecode directly to a GPU driver.
file struct SpvId {
    at, op, binding, descriptor_set, block, stride: int
}

file struct SpvMember {
    offset, stride: int
    column: bool
}

file struct SpvField {
    type_name: string
    size, alignment: int
    matrix: bool
}

// Read only references checked against the module's declared ID bound.
// Instruction lengths are checked once, before any indexed access.
file fun reference(ids: &list[SpvId], value: u32, expected: int) -> int or string {
    id := int(value)
    if id < 1 || id >= ids.len || ids[id].op != expected {
        return fail "compute: incompatible SPIR-V type"
    }
    return ok ids[id].at
}

file fun spv_field(words: &list[u32], ids: &list[SpvId], raw: u32) -> SpvField or string {
    id := int(raw)
    if id < 1 || id >= ids.len {
        return fail "compute: invalid SPIR-V field type"
    }
    t := ids[id]
    i := t.at
    if t.op == 22 && words[i + 2] == 32 {
        return ok SpvField{type_name: "float", size: 4, alignment: 4}
    }
    if t.op == 21 && words[i + 2] == 32 && words[i + 3] <= 1 {
        return ok SpvField{type_name: words[i + 3] == 0 ? "uint" : "int", size: 4, alignment: 4}
    }
    if t.op == 23 || t.op == 24 {
        matrix := t.op == 24
        vec := i
        if matrix {
            vec = reference(ids, words[i + 2], 23)?
        }
        element := reference(ids, words[vec + 2], 22)?
        width := int(words[vec + 3])
        if words[element + 2] != 32 || width < 2 || width > 4 {
            return fail "compute: unsupported uniform vector"
        }
        if !matrix {
            return ok SpvField{type_name: "vec{width}", size: width * 4, alignment: width == 2 ? 8 : 16}
        }
        if width == 4 && words[i + 3] == 4 {
            return ok SpvField{type_name: "mat4", size: 64, alignment: 16, matrix: true}
        }
    }
    return fail "compute: unsupported uniform field type"
}

file fun spv_members(words: &list[u32], record, count: int) -> list[SpvMember] or string {
    members: list[SpvMember]
    members.reserve(count)
    for _ in 0..count {
        members.push(SpvMember{offset: -1})
    }
    i := 5
    for i < words.len {
        size := int(words[i] >> 16)
        // OpMemberDecorate: Offset, ColMajor and MatrixStride.
        if (words[i] & 65535) == 72 && int(words[i + 1]) == record {
            member := int(words[i + 2])
            kind := words[i + 3]
            if member >= count {
                return fail "compute: invalid member decoration"
            }
            if kind == 35 && size == 5 && members[member].offset < 0 {
                members[member].offset = int(words[i + 4])
            } else if kind == 5 && size == 4 && !members[member].column {
                members[member].column = true
            } else if kind == 7 && size == 5 && members[member].stride == 0 && words[i + 4] != 0 {
                members[member].stride = int(words[i + 4])
            } else if kind != 0 {
                return fail "compute: incompatible member decoration"
            }
        }
        i += size
    }
    return ok members
}

file fun spv_uniform(words: &list[u32], ids: &list[SpvId], record, bytes: int) -> string or string {
    i := ids[record].at
    count := int(words[i] >> 16) - 2
    if ids[record].block != 2 || count < 1 || count > bytes / 4 {
        return fail "compute: invalid uniform block"
    }
    members := spv_members(words, record, count)?
    layout: string
    offset := 0
    for k in 0..count {
        raw := words[i + 2 + k]
        if int(raw) >= ids.len {
            return fail "compute: invalid uniform type"
        }
        t := ids[int(raw)]
        is_array := t.op == 28
        field := spv_field(words, ids, is_array ? words[t.at + 2] : raw)?
        alignment := is_array ? 16 : field.alignment
        offset = ((offset + alignment - 1) / alignment) * alignment
        member := members[k]
        if member.offset != offset || member.column != field.matrix || member.stride != (field.matrix ? 16 : 0) {
            return fail "compute: uniform layout is not std140"
        }
        layout.push("{offset}:{field.type_name}")
        length := 1
        if is_array {
            constant := reference(ids, words[t.at + 3], 43)?
            integer := reference(ids, words[constant + 1], 21)?
            length = int(words[constant + 3])
            if words[integer + 2] != 32 || length < 1 || length > bytes / field.size ||
            field.size % 16 != 0 || t.stride != field.size {
                return fail "compute: incompatible uniform array"
            }
            layout.push("[{length}]")
        }
        layout.push(";")
        offset += field.size * length
    }
    if ((offset + 15) / 16) * 16 != bytes {
        return fail "compute: wrong uniform block size"
    }
    return ok layout
}

file fun spv_storage(words: &list[u32], ids: &list[SpvId], record: int) -> void or string {
    i := ids[record].at
    if ids[record].block != 3 || (words[i] >> 16) != 3 {
        return fail "compute: expected one storage array"
    }
    members := spv_members(words, record, 1)?
    if members[0].offset != 0 || members[0].column || members[0].stride != 0 {
        return fail "compute: invalid storage array offset"
    }
    array := reference(ids, words[i + 2], 29)?
    element := reference(ids, words[array + 2], 22)?
    if ids[int(words[i + 2])].stride != 4 || words[element + 2] != 32 {
        return fail "compute: storage buffer must contain f32 values"
    }
    return ok
}

file fun spv_scan(words: &list[u32], ids: *list[SpvId]) -> void or string {
    entry, local, functions := 0, 0, 0
    memory_model, shader, in_function, label := false, false, false, false
    i := 5
    for i < words.len {
        count := int(words[i] >> 16)
        op := int(words[i] & 65535)
        if count < 1 || count > words.len - i {
            return fail "compute: malformed SPIR-V instruction"
        }
        // OpMemoryModel Logical GLSL450, OpEntryPoint GLCompute "main"
        // and OpExecutionMode LocalSize must agree with record().
        if op == 17 {
            // The device enables only core Shader plus robustBufferAccess.
            if shader || count != 2 || words[i + 1] != 1 {
                return fail "compute: unsupported SPIR-V capability"
            }
            shader = true
        } else if op == 10 || op == 331 || op == 332 || (op >= 48 && op <= 52) {
            // Extensions, OpExecutionModeId, OpDecorateId and specialization
            // constants could change the interface assumed by record().
            return fail "compute: unsupported SPIR-V extension or specialization"
        } else if op == 14 {
            if memory_model || count != 3 || words[i + 1] != 0 || words[i + 2] != 1 {
                return fail "compute: incompatible memory model"
            }
            memory_model = true
        } else if op == 15 {
            if entry != 0 || count < 5 || words[i + 2] == 0 || words[i + 1] != 5 || words[i + 3] != 0x6e69616d || words[i + 4] != 0 {
                return fail "compute: expected a single compute entry point named main"
            }
            entry = int(words[i + 2])
        } else if op == 16 {
            if local != 0 || count != 6 || words[i + 1] == 0 || words[i + 2] != 17 || words[i + 3] != 64 || words[i + 4] != 1 || words[i + 5] != 1 {
                return fail "compute: expected local size 64 x 1 x 1"
            }
            local = int(words[i + 1])
        } else if op == 248 {
            if count != 2 || !in_function || words[i + 1] == 0 || int(words[i + 1]) >= ids.len {
                return fail "compute: invalid SPIR-V basic block"
            }
            label = true
        } else if op == 56 {
            if count != 1 || !in_function || !label {
                return fail "compute: invalid SPIR-V function end"
            }
            in_function = false
        } else if op == 71 {
            // OpDecorate: Block, BufferBlock, ArrayStride, Binding, DescriptorSet.
            if count < 3 || words[i + 1] == 0 || int(words[i + 1]) >= ids.len {
                return fail "compute: invalid SPIR-V decoration"
            }
            id := int(words[i + 1])
            kind := int(words[i + 2])
            if kind == 2 || kind == 3 {
                if count != 3 || ids[id].block != 0 {
                    return fail "compute: ambiguous block type"
                }
                ids[id].block = kind
            } else if kind == 6 {
                if count != 4 || ids[id].stride != 0 || words[i + 3] == 0 {
                    return fail "compute: invalid array stride"
                }
                ids[id].stride = int(words[i + 3])
            } else if kind == 33 {
                if count != 4 || ids[id].binding != 0 || words[i + 3] > 1 {
                    return fail "compute: unsupported descriptor binding"
                }
                ids[id].binding = int(words[i + 3]) + 1
            } else if kind == 34 {
                if count != 4 || ids[id].descriptor_set != 0 || words[i + 3] != 0 {
                    return fail "compute: expected descriptor set 0"
                }
                ids[id].descriptor_set = 1
            }
        } else if op == 72 {
            if count < 4 || words[i + 1] == 0 || int(words[i + 1]) >= ids.len {
                return fail "compute: invalid member decoration"
            }
        } else if op == 73 || op == 74 || op == 75 {
            return fail "compute: indirect decorations are unsupported"
        } else if op == 21 || op == 22 || op == 23 || op == 24 || op == 28 || op == 29 || op == 30 || op == 32 ||
        op == 43 || op == 54 || op == 59 {
            // Integer, float, vector, matrix, array, runtime array, struct,
            // pointer, scalar constant, function and variable declarations.
            size := op == 22 || op == 29 ? 3 : op == 30 ? 2 : op == 54 ? 5 : 4
            if count < size || (op == 59 && count > 5) || (op != 30 && op != 59 && count != size) {
                return fail "compute: malformed SPIR-V declaration"
            }
            id := int(words[i + (op >= 43 ? 2 : 1)])
            if id < 1 || id >= ids.len || ids[id].op != 0 {
                return fail "compute: invalid or duplicate SPIR-V id"
            }
            ids[id].at = i
            ids[id].op = op
            if op == 54 {
                if in_function {
                    return fail "compute: nested SPIR-V function"
                }
                in_function = true
                label = false
                functions += 1
            }
        }
        i += count
    }
    if !shader || !memory_model || in_function || entry < 1 || entry >= ids.len || local != entry || ids[entry].op != 54 || functions == 0 {
        return fail "compute: incomplete compute module"
    }
    return ok
}

file fun check_layout(words: &list[u32], bytes: int) -> string or string {
    if words.len < 5 || words[0] != 0x07230203 || words[1] != 0x10000 || words[4] != 0 {
        return fail "compute: expected SPIR-V 1.0"
    }
    bound := int(words[3])
    // The compiler compacts IDs. Bound allocations by the input as well
    // as by the SPIR-V universal limit, even for a corrupt header.
    if bound < 2 || bound > 4194303 || bound > words.len * 2 {
        return fail "compute: invalid SPIR-V id bound"
    }
    ids: list[SpvId]
    ids.reserve(bound)
    for _ in 0..bound {
        ids.push(SpvId{})
    }
    spv_scan(words, *ids)?
    storage, block := 0, 0
    for id in 1..ids.len {
        v := ids[id]
        if v.op != 59 {
            if v.binding != 0 || v.descriptor_set != 0 {
                return fail "compute: descriptor must be a variable"
            }
            continue
        }
        class := words[v.at + 3]
        if class != 2 {
            if (class != 1 && class != 6 && class != 7) || v.binding != 0 || v.descriptor_set != 0 {
                return fail "compute: unsupported shader storage class"
            }
            continue
        }
        pointer := reference(&ids, words[v.at + 1], 32)?
        if v.descriptor_set != 1 || words[pointer + 2] != 2 {
            return fail "compute: invalid descriptor set or pointer"
        }
        record := int(words[pointer + 3])
        if record < 1 || record >= ids.len || ids[record].op != 30 {
            return fail "compute: descriptor must point to a block"
        }
        if v.binding == 1 && storage == 0 {
            storage = record
        } else if v.binding == 2 && block == 0 {
            block = record
        } else {
            return fail "compute: missing or duplicate descriptor binding"
        }
    }
    if storage == 0 || (block != 0) != (bytes != 0) {
        return fail "compute: buffers do not match the shader"
    }
    spv_storage(words, &ids, storage)?
    if block != 0 {
        return spv_uniform(words, &ids, block, bytes)
    }
    return ok ""
}

// Prefer a hardware device even when a software ICD was registered first.
// Device order still breaks ties between equally capable queues.
file fun device_rank(kind: int) -> int {
    if kind == int(vk.PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) {
        return 4
    }
    if kind == int(vk.PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU) {
        return 3
    }
    if kind == int(vk.PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU) {
        return 2
    }
    return kind == int(vk.PHYSICAL_DEVICE_TYPE_CPU) ? 0 : 1
}

pub fun is_gpu(k: &Kernel) -> bool = k.gpu

// Ordinary @compute dispatches require a Vulkan GPU. A test can request a
// software device explicitly when no hardware queue is available.
pub fun open(code: &string, capacity: int, uniform_bytes: int = 0, allow_software: bool = false) -> Kernel or string {
    if capacity < 1 || capacity > 65535 * 64 || code.len < 20 || code.len % 4 != 0 {
        return fail "compute: invalid capacity or SPIR-V size"
    }
    if uniform_bytes < 0 || uniform_bytes > 16384 || uniform_bytes % 16 != 0 {
        return fail "compute: expected up to 16 KiB of std140 uniform data"
    }
    // SPIR-V requires aligned words even when embedded in a byte string.
    words: list[u32]
    words.reserve(code.len / 4)
    for i in 0..(code.len / 4) {
        j := i * 4
        words.push(u32(code[j]) | (u32(code[j + 1]) << 8) | (u32(code[j + 2]) << 16) | (u32(code[j + 3]) << 24))
    }
    signature := check_layout(&words, uniform_bytes)?
    k: Kernel
    k.uniform_layout = signature.take()
    k.capacity = capacity
    k.uniform_bytes = uniform_bytes
    if uniform_bytes != 0 {
        // 256 is a multiple of every conforming Vulkan UBO offset alignment.
        k.uniform_offset = ((capacity * 4 + 255) / 256) * 256
    }
    unsafe {
        info: vk.InstanceCreateInfo = {sType: vk.STRUCTURE_TYPE_INSTANCE_CREATE_INFO}
        instance: ptr[vk.Instance_T]
        if vk.CreateInstance(addr(info), {}, addr(instance)) != vk.SUCCESS {
            return fail "compute: Vulkan unavailable"
        }
        k.instance = instance
        devices: (ptr[vk.PhysicalDevice_T])[16]
        count: u32 = 16
        status := vk.EnumeratePhysicalDevices(instance, addr(count), addr(devices[0]))
        if status != vk.SUCCESS && status != vk.INCOMPLETE {
            return fail "compute: cannot enumerate devices"
        }
        family: u32
        physical: ptr[vk.PhysicalDevice_T]
        best := -1
        for i in 0..int(count) {
            props: vk.PhysicalDeviceProperties
            vk.GetPhysicalDeviceProperties(devices[i], addr(props))
            rank := device_rank(int(props.deviceType))
            if rank <= best {
                continue
            }
            supported: vk.PhysicalDeviceFeatures
            vk.GetPhysicalDeviceFeatures(devices[i], addr(supported))
            if supported.robustBufferAccess == 0 {
                continue
            }
            families: vk.QueueFamilyProperties[64]
            n: u32 = 64
            vk.GetPhysicalDeviceQueueFamilyProperties(devices[i], addr(n), addr(families[0]))
            for j in 0..int(n) {
                if families[j].queueCount != 0 && (families[j].queueFlags & u32(vk.QUEUE_COMPUTE_BIT)) != 0 {
                    best = rank
                    physical = devices[i]
                    family = u32(j)
                    break
                }
            }
            if best == 4 {
                break
            }
        }
        k.gpu = best >= 2
        if physical == {} {
            return fail "compute: no compute queue with robustBufferAccess"
        }
        if !k.gpu && !allow_software {
            return fail "compute: no Vulkan GPU (software device only)"
        }
        priority: f32 = 1
        queue_info: vk.DeviceQueueCreateInfo = {sType: vk.STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, queueFamilyIndex: family, queueCount: 1, pQueuePriorities: addr(priority)}
        features: vk.PhysicalDeviceFeatures = {robustBufferAccess: 1}
        device_info: vk.DeviceCreateInfo = {sType: vk.STRUCTURE_TYPE_DEVICE_CREATE_INFO, queueCreateInfoCount: 1, pQueueCreateInfos: addr(queue_info), pEnabledFeatures: addr(features)}
        device: ptr[vk.Device_T]
        if vk.CreateDevice(physical, addr(device_info), {}, addr(device)) != vk.SUCCESS {
            return fail "compute: cannot create device"
        }
        k.device = device
        vk.GetDeviceQueue(device, family, 0, addr(k.queue))
        bytes := u64(capacity * 4)
        spec: vk.BufferCreateInfo = {sType: vk.STRUCTURE_TYPE_BUFFER_CREATE_INFO, size: bytes, usage: vk.BUFFER_USAGE_STORAGE_BUFFER_BIT}
        descriptor_count: u32 = 1
        if uniform_bytes != 0 {
            descriptor_count = 2
            bytes = u64(k.uniform_offset + uniform_bytes)
            spec.size = bytes
            spec.usage = spec.usage | u32(vk.BUFFER_USAGE_UNIFORM_BUFFER_BIT)
        }
        buffer: ptr[vk.Buffer_T]
        if vk.CreateBuffer(device, addr(spec), {}, addr(buffer)) != vk.SUCCESS {
            return fail "compute: cannot allocate buffer"
        }
        k.buffer = buffer
        req: vk.MemoryRequirements
        vk.GetBufferMemoryRequirements(device, buffer, addr(req))
        mem: vk.PhysicalDeviceMemoryProperties
        vk.GetPhysicalDeviceMemoryProperties(physical, addr(mem))
        wanted := u32(vk.MEMORY_PROPERTY_HOST_VISIBLE_BIT) | u32(vk.MEMORY_PROPERTY_HOST_COHERENT_BIT)
        for index in 0..int(mem.memoryTypeCount) {
            if (req.memoryTypeBits & (u32(1) << u32(index))) == 0 || (mem.memoryTypes[index].propertyFlags & wanted) != wanted {
                continue
            }
            alloc: vk.MemoryAllocateInfo = {sType: vk.STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, allocationSize: req.size, memoryTypeIndex: u32(index)}
            memory: ptr[vk.DeviceMemory_T]
            if vk.AllocateMemory(device, addr(alloc), {}, addr(memory)) == vk.SUCCESS {
                k.memory = memory
                break
            }
        }
        if k.memory == {} || vk.BindBufferMemory(device, buffer, k.memory, 0) != vk.SUCCESS {
            return fail "compute: no coherent buffer memory"
        }
        mapped: ptr[void]
        if vk.MapMemory(device, k.memory, 0, bytes, 0, addr(mapped)) != vk.SUCCESS {
            return fail "compute: cannot map buffer"
        }
        k.mapped = mapped
        binding: vk.DescriptorSetLayoutBinding = {binding: 0, descriptorType: vk.DESCRIPTOR_TYPE_STORAGE_BUFFER, descriptorCount: 1, stageFlags: vk.SHADER_STAGE_COMPUTE_BIT}
        block: vk.DescriptorSetLayoutBinding = {binding: 1, descriptorType: vk.DESCRIPTOR_TYPE_UNIFORM_BUFFER, descriptorCount: 1, stageFlags: vk.SHADER_STAGE_COMPUTE_BIT}
        bindings: vk.DescriptorSetLayoutBinding[2] = {binding, block}
        set_info: vk.DescriptorSetLayoutCreateInfo = {sType: vk.STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, bindingCount: descriptor_count, pBindings: addr(bindings[0])}
        layout: ptr[vk.DescriptorSetLayout_T]
        if vk.CreateDescriptorSetLayout(device, addr(set_info), {}, addr(layout)) != vk.SUCCESS {
            return fail "compute: cannot create set layout"
        }
        k.layout = layout
        layout_info: vk.PipelineLayoutCreateInfo = {sType: vk.STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, setLayoutCount: 1, pSetLayouts: addr(layout)}
        pipeline_layout: ptr[vk.PipelineLayout_T]
        if vk.CreatePipelineLayout(device, addr(layout_info), {}, addr(pipeline_layout)) != vk.SUCCESS {
            return fail "compute: cannot create pipeline layout"
        }
        k.pipeline_layout = pipeline_layout
        size: vk.DescriptorPoolSize = {type: vk.DESCRIPTOR_TYPE_STORAGE_BUFFER, descriptorCount: 1}
        sizes: vk.DescriptorPoolSize[2] = {size, {type: vk.DESCRIPTOR_TYPE_UNIFORM_BUFFER, descriptorCount: 1}}
        pool_info: vk.DescriptorPoolCreateInfo = {sType: vk.STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, maxSets: 1, poolSizeCount: descriptor_count, pPoolSizes: addr(sizes[0])}
        pool: ptr[vk.DescriptorPool_T]
        if vk.CreateDescriptorPool(device, addr(pool_info), {}, addr(pool)) != vk.SUCCESS {
            return fail "compute: cannot create descriptor pool"
        }
        k.pool = pool
        set_alloc: vk.DescriptorSetAllocateInfo = {sType: vk.STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, descriptorPool: pool, descriptorSetCount: 1, pSetLayouts: addr(layout)}
        if vk.AllocateDescriptorSets(device, addr(set_alloc), addr(k.bindings)) != vk.SUCCESS {
            return fail "compute: cannot allocate descriptors"
        }
        shader_info: vk.ShaderModuleCreateInfo = {sType: vk.STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, codeSize: u64(code.len), pCode: addr(words[0])}
        shader: ptr[vk.ShaderModule_T]
        if vk.CreateShaderModule(device, addr(shader_info), {}, addr(shader)) != vk.SUCCESS {
            return fail "compute: cannot create shader"
        }
        defer vk.DestroyShaderModule(device, shader, {})
        pipeline_info: vk.ComputePipelineCreateInfo = {sType: vk.STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO, stage: {sType: vk.STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, stage: vk.SHADER_STAGE_COMPUTE_BIT, module: shader, pName: temp.cstr("main")}, layout: pipeline_layout}
        pipeline: ptr[vk.Pipeline_T]
        if vk.CreateComputePipelines(device, {}, 1, addr(pipeline_info), {}, addr(pipeline)) != vk.SUCCESS {
            return fail "compute: cannot create pipeline"
        }
        k.pipeline = pipeline
        command_info: vk.CommandPoolCreateInfo = {sType: vk.STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, queueFamilyIndex: family}
        commands: ptr[vk.CommandPool_T]
        if vk.CreateCommandPool(device, addr(command_info), {}, addr(commands)) != vk.SUCCESS {
            return fail "compute: cannot create command pool"
        }
        k.commands = commands
        command_alloc: vk.CommandBufferAllocateInfo = {sType: vk.STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, commandPool: commands, commandBufferCount: 1}
        if vk.AllocateCommandBuffers(device, addr(command_alloc), addr(k.command)) != vk.SUCCESS {
            return fail "compute: cannot allocate commands"
        }
    }
    return ok k
}

// Re-record only when the active range changes. The shader sees exactly
// count floats, including when the final group is only partly occupied.
file fun record(k: *Kernel, count: int) -> void or string {
    unsafe {
        bind_uniform := k.recorded == 0 && k.uniform_bytes != 0
        k.recorded = 0
        if vk.ResetCommandPool(k.device, k.commands, 0) != vk.SUCCESS {
            return fail "compute: cannot reset commands"
        }
        data: vk.DescriptorBufferInfo = {buffer: k.buffer, range: u64(count * 4)}
        write: vk.WriteDescriptorSet = {sType: vk.STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, dstSet: k.bindings, descriptorCount: 1, descriptorType: vk.DESCRIPTOR_TYPE_STORAGE_BUFFER, pBufferInfo: addr(data)}
        block: vk.DescriptorBufferInfo = {buffer: k.buffer, offset: u64(k.uniform_offset), range: u64(k.uniform_bytes)}
        settings: vk.WriteDescriptorSet = {sType: vk.STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, dstSet: k.bindings, dstBinding: 1, descriptorCount: 1, descriptorType: vk.DESCRIPTOR_TYPE_UNIFORM_BUFFER, pBufferInfo: addr(block)}
        writes: vk.WriteDescriptorSet[2] = {write, settings}
        vk.UpdateDescriptorSets(k.device, bind_uniform ? 2 : 1, addr(writes[0]), 0, {})
        start: vk.CommandBufferBeginInfo = {sType: vk.STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO}
        if vk.BeginCommandBuffer(k.command, addr(start)) != vk.SUCCESS {
            return fail "compute: cannot start recording"
        }
        vk.CmdBindPipeline(k.command, vk.PIPELINE_BIND_POINT_COMPUTE, k.pipeline)
        vk.CmdBindDescriptorSets(k.command, vk.PIPELINE_BIND_POINT_COMPUTE, k.pipeline_layout, 0, 1, addr(k.bindings), 0, {})
        vk.CmdDispatch(k.command, u32((count + 63) / 64), 1, 1)
        barrier: vk.MemoryBarrier = {sType: vk.STRUCTURE_TYPE_MEMORY_BARRIER, srcAccessMask: vk.ACCESS_SHADER_WRITE_BIT, dstAccessMask: vk.ACCESS_HOST_READ_BIT}
        vk.CmdPipelineBarrier(k.command, vk.PIPELINE_STAGE_COMPUTE_SHADER_BIT, vk.PIPELINE_STAGE_HOST_BIT, 0, 1, addr(barrier), 0, {}, 0, {})
        if vk.EndCommandBuffer(k.command) != vk.SUCCESS {
            return fail "compute: cannot finish recording"
        }
        k.recorded = count
    }
    return ok
}

// One synchronous dispatch. Repeated workloads can retain a Kernel via open/run.
pub fun apply(code: &string, values: *list[f32]) -> void or string {
    if values.len == 0 {
        return ok
    }
    kernel := open(code, values.len)?
    return run(*kernel, *values)
}

pub fun apply_uniform[T](code: &string, values: *list[f32], settings: &T) -> void or string {
    if values.len == 0 {
        return ok
    }
    kernel := open(code, values.len, size_of(T))?
    return run_uniform(*kernel, *values, settings)
}

pub fun run_uniform[T](k: *Kernel, values: *list[f32], settings: &T) -> void or string {
    if k.uniform_bytes == 0 || k.uniform_bytes != size_of(T) {
        return fail "compute: uniform size mismatch"
    }
    if k.uniform_layout != reflect.uniform_layout[T]() {
        return fail "compute: uniform field layout mismatch"
    }
    if values.len == 0 {
        return ok
    }
    if values.len > k.capacity {
        return fail "compute: capacity exceeded"
    }
    unsafe {
        src := ptr[u8](addr(settings))
        dst := ptr[u8](k.mapped) + k.uniform_offset
        _ = dst[0..k.uniform_bytes].copy_from(src[0..k.uniform_bytes])
    }
    return submit_values(*k, *values)
}

pub fun run(k: *Kernel, values: *list[f32]) -> void or string {
    if k.uniform_bytes != 0 {
        return fail "compute: call run_uniform with settings"
    }
    return submit_values(*k, *values)
}

file fun submit_values(k: *Kernel, values: *list[f32]) -> void or string {
    if values.len == 0 {
        return ok
    }
    if values.len > k.capacity {
        return fail "compute: capacity exceeded"
    }
    if k.recorded != values.len {
        record(*k, values.len)?
    }
    unsafe {
        data := ptr[f32](k.mapped)
        _ = data[0..values.len].copy_from(values)
        submit: vk.SubmitInfo = {sType: vk.STRUCTURE_TYPE_SUBMIT_INFO, commandBufferCount: 1, pCommandBuffers: addr(k.command)}
        if vk.QueueSubmit(k.queue, 1, addr(submit), {}) != vk.SUCCESS || vk.QueueWaitIdle(k.queue) != vk.SUCCESS {
            return fail "compute: dispatch failed"
        }
        _ = values.copy_from(data[0..values.len])
    }
    return ok
}
