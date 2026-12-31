// The translation unit is built in a growing native buffer. All fragments
// cross the ABI as spans; large unchanged runtime sources stay in place.
enum CpTable {
    Packages
    Types
    Enums
    Signatures
    Globals
    Procedures
    Tests
    Values
    Embeds
}

enum CpFlag {
    Readable
    Hot
    Module
    Shared
    Tests
    Tasks
    Threads
    SingleMaps
    Parallel
    Lanes
    Compute
    Runtime
    Trace
    Spawns
    CopyLog
    Comparing
    Verifying
    Required
    ProofHost
}

enum CpName {
    Escaped
    Upper
    Procedure
    Drop
    Field
    Variant
    VariantName
    EnumNumber
    SignedNumber
    Location
    TypePart
    Symbol
}

@safe extern fun kc_cp_append(output: int, bytes: ptr[u8], length: int)

@safe extern fun kc_cp_raw(output, text: int)

@safe extern fun kc_cp_runtime(output, path: int)

@safe extern fun kc_cp_table(table, index: int) -> int

@safe extern fun kc_cp_flag(flag: int) -> bool

@safe extern fun kc_cp_header(owner, index: int) -> int

@safe extern fun kc_cp_features(tasks, threads, single_maps, parallel, lanes: bool)

fun cp_count(table: CpTable) -> int = kc_cp_table(int(table), -1)

fun cp_item(table: CpTable, index: int) -> int = kc_cp_table(int(table), index)

fun cp_flag(flag: CpFlag) -> bool = kc_cp_flag(int(flag))

// A release must account for every contract, including imported or unused
// functions. This count is independent of the jobs collected by lowering.
required_contracts: int

export fun kc_required_contracts() -> int = required_contracts

fun cp_prove(procedure: int) -> bool {
    if cp_flag(CpFlag.Verifying) && cp_flag(CpFlag.Comparing) {
        return kc_cp_proc(procedure, 10) != 0
    }
    return (cp_flag(CpFlag.Verifying) || cp_flag(CpFlag.Required)) && kc_cp_proc(procedure, 8) != 0
}

fun cp_contracts() {
    if !cp_flag(CpFlag.Required) {
        return
    }
    for i in 0..cp_count(CpTable.Procedures) {
        if kc_cp_proc(cp_item(CpTable.Procedures, i), 8) != 0 {
            required_contracts += 1
        }
    }
    if required_contracts == 0 {
        return
    }
    if !cp_flag(CpFlag.ProofHost) {
        kc_cli_fatal(tc_native_text("#verify: not proven: requires a 64-bit Linux host"))
    }
    os := tc_text(13, 0)
    arch := tc_text(14, 0)
    if (os != "linux" && os != "android") || (arch != "amd64" && arch != "arm64") {
        kc_cli_fatal(tc_native_text("#verify: not proven: expected a Linux or Android amd64 or arm64 target"))
    }
}

fun cp_name(kind: CpName, node: int, index: int = 0) -> string {
    switch kind {
    case CpName.Escaped:
        return cp_escape(tr_text(node))
    case CpName.Upper:
        return ci_upper(tr_text(node))
    case CpName.Procedure:
        return tr_text(kc_gi_c_name(node))
    case CpName.Drop:
        return "{cp_type(node)}_drop"
    case CpName.Field:
        return ci_field(node, index)
    case CpName.Variant:
        // Keep variants distinct from kE_ helpers and user symbols. The
        // length separates A.B_C from A_B.C without escaping underscores.
        owner := cp_type(node)
        return "kV{owner.len}_{owner}_{ci_component(tc_text(7, node, index))}"
    case CpName.VariantName:
        return cp_escape(tc_text(7, node, index))
    case CpName.EnumNumber, CpName.SignedNumber:
        return ci_enum(kind == CpName.EnumNumber ? node : builtins.i64_id, kc_tc_item(7, node, index))
    case CpName.Location:
        return ci_location(node)
    case CpName.TypePart:
        return ti_part(node)
    case CpName.Symbol:
        return tr_text(kc_ob_read(3, node, 6))
    }
    assert(false)
    return ""
}

fun cp_type(type_id: int) -> string = tc_text(11, kc_bnd_type_c(type_id))

fun cp_put(output: int, text: &string) {
    if text.len > 0 {
        unsafe {
            kc_cp_append(output, ptr[u8](text), text.len)
        }
    }
}

fun cp_include(output: int, path: &string, newline: bool = true) {
    kc_cp_runtime(output, tc_native_text(path))
    if newline {
        cp_put(output, "\n")
    }
}

fun cp_hot_header(output: int) {
    header := 0
    suffix := "/hotreload/native.h"
    for i in 0..cp_count(CpTable.Packages) {
        owner := cp_item(CpTable.Packages, i)
        if kc_sp_package(owner, 0) != 0 || tc_text(10, owner) != "hotreload" {
            continue
        }
        for index in 0..kc_cp_header(owner, -1) {
            raw := kc_cp_header(owner, index)
            name := tc_text(11, raw)
            if name.len >= suffix.len && name[name.len - suffix.len..] == suffix {
                header = raw
            }
        }
    }
    if header == 0 {
        kc_cli_fatal(tc_native_text((kc_english() ? "--hot requires engine:system with automatic hot reload" : "--hot: нужен движок engine:system с автоматическим hot reload")))
        return
    }
    cp_put(output, "#ifndef _GNU_SOURCE\n#define _GNU_SOURCE 1\n#endif\n#undef KONTUR_INTERNAL_HOT_SCHEMA_LITERAL\n#undef KONTUR_INTERNAL_HOT_BASE_LITERAL\n#define K_HOT_RUNTIME 1\n")
    cp_put(output, "#include \"{cp_name(CpName.Escaped, header)}\"\n#line 1 \"KONTUR_HOT_SHARED\"\n")
}

fun cp_features(output: int, web: bool) {
    // Even uninitialized handles can require a runtime drop helper.
    tasks, threads := cp_flag(CpFlag.Tasks), cp_flag(CpFlag.Threads)
    for index in 0..cp_count(CpTable.Types) {
        part switch tc_kind(cp_item(CpTable.Types, index)) {
        case TcTypeKind.Channel, TcTypeKind.Future:
            tasks = true
        case TcTypeKind.Thread, TcTypeKind.Shared, TcTypeKind.Mutex, TcTypeKind.Atomic:
            threads = true
        }
    }
    // A map running under a caller's lock must never wait on a shared pool.
    single := cp_flag(CpFlag.SingleMaps) && !threads && !tasks
    parallel := cp_flag(CpFlag.Parallel) || single
    lanes := cp_flag(CpFlag.Lanes) || single
    kc_cp_features(tasks, threads, single, parallel, lanes)
    runtime := cp_flag(CpFlag.Runtime)
    if tasks {
        cp_put(output, "#define K_TASKS 1\n")
        if runtime {
            cp_put(output, "#define K_RUNTIME_KONTUR 1\n")
        }
    }
    if runtime && (tasks || threads || single) {
        cp_put(output, "#define K_RUNTIME_MUTEX_KONTUR 1\n")
    }
    if parallel {
        cp_put(output, "#define K_PARALLEL 1\n")
    }
    if lanes {
        cp_put(output, "#define K_LANE_MAPS 1\n")
    }
    if threads || tasks || single {
        cp_put(output, web ? "#define K_SINGLE 1\n" : "#define K_THREADS 1\n")
    }
    if json_used {
        cp_put(output, "#define K_JSON 1\n")
    }
    if cp_flag(CpFlag.Trace) {
        cp_put(output, "#define K_TRACE 1\n")
    }
    if cp_flag(CpFlag.Tests) {
        cp_put(output, "#define K_TEST_PANICS 1\n")
    }
}

fun cp_runtime(output: int, target: &string) {
    web := target == "web"
    cp_features(output, web)
    packages: map[string, bool]
    for index in 0..cp_count(CpTable.Packages) {
        owner := cp_item(CpTable.Packages, index)
        if kc_sp_package(owner, 0) != 0 {
            name := tc_text(10, owner)
            cp_put(output, "#define K_STD_{cp_name(CpName.Upper, tc_native_text(&name))} 1\n")
            packages[name] = true
        }
    }
    when build.os != "web" {
        if measure_destination.len != 0 {
            cp_put(output, "#define K_KONTUR_PROFILE 1\n#ifndef K_STD_TIME\n#define K_STD_TIME 1\n#endif\n")
        }
    }
    kc_cp_runtime(output, 0)
    when build.os != "web" {
        if measure_destination.len != 0 {
            cp_include(output, "runtime/profile.h")
        }
    }
    if cp_flag(CpFlag.Readable) {
        cp_put(output, "\n/* Signed arithmetic modulo 2^64, including at the limits. */\n")
        cp_put(output, "static inline K_UNUSED k_int k_wrap_add(k_int a, k_int b) {{ return (k_int)((u64)a + (u64)b); }}\n")
        cp_put(output, "static inline K_UNUSED k_int k_wrap_sub(k_int a, k_int b) {{ return (k_int)((u64)a - (u64)b); }}\n")
        cp_put(output, "static inline K_UNUSED k_int k_wrap_mul(k_int a, k_int b) {{ return (k_int)((u64)a * (u64)b); }}\n")
    }
    cp_put(output, "\n")
    if cp_flag(CpFlag.Lanes) {
        cp_include(output, "runtime/lanes.h")
    }
    if cp_flag(CpFlag.Compute) {
        cp_include(output, "runtime/compute.h")
    }
    if packages.has("os") {
        cp_include(output, "runtime/io.h")
    }
    if packages.has("process") {
        cp_include(output, "runtime/process.h")
    }
    if (web || target == "windows") && (packages.has("http") || packages.has("ws")) {
        if web {
            cp_put(output, "#if defined(__XCC)\n#error HTTP/WebSocket clients require the Emscripten browser runtime; Kontur Web has no network transport\n#else\n")
        }
        cp_include(output, "runtime/client_api.h")
        cp_include(output, web ? "runtime/client_web.h" : "runtime/client_windows.h")
        cp_include(output, "runtime/client_bridge.h")
        if web {
            cp_put(output, "#endif\n")
        }
    }
    if packages.has("xz") {
        cp_include(output, "vendor/xz/decoder.c", false)
        cp_include(output, "runtime/xz.h", false)
    }
}

fun cp_preamble(output, from: int) {
    source := cp_name(CpName.Escaped, from)
    if cp_flag(CpFlag.Readable) {
        cp_put(output, "// Generated from {source} by kontur c\n// Runtime, declarations and generated helpers\n")
    } else {
        cp_put(output, "// made by the Kontur compiler from {source}: not to be edited\n")
    }
    if cp_flag(CpFlag.Hot) {
        cp_hot_header(output)
    }
    cp_runtime(output, tc_text(13, 0))
    seen: map[string, bool]
    for index in 0..cp_count(CpTable.Packages) {
        owner := cp_item(CpTable.Packages, index)
        for j in 0..kc_cp_header(owner, -1) {
            header := tc_text(11, kc_cp_header(owner, j))
            if seen.has(header) {
                continue
            }
            if header.len > 0 && header[0] == '/' {
                cp_put(output, "#include \"{header}\"\n")
            } else {
                cp_put(output, "#include <{header}>\n")
            }
            seen[header] = true
        }
    }
    for index in 0..cp_count(CpTable.Packages) {
        shims := kc_sp_package(cp_item(CpTable.Packages, index), 3)
        if shims != 0 {
            kc_cp_raw(output, shims)
        }
    }
}

