// The package graph is compiler data owned by Kontur. Native operations
// supply checked file/import handles and bridge filesystem/header APIs.
// A package has one dense key per loader. Failed requests are remembered
// separately so the next importer never mistakes an earlier error for a cycle.
enum PackagePhase {
    New
    Loading
    Ready
    Failed
}

struct PackageSlot {
    phase: PackagePhase
    owner: int
}

enum PackageStep {
    Visit
    Runtime
    Link
}

struct PackageDependency {
    request: int
    compute: bool
}

struct PackageFrame {
    step: PackageStep
    request, key, file, next, count: int
    compute: bool
}

@safe extern fun kc_package_key(request: int) -> int

@safe extern fun kc_package_origin(request: int, position: bool) -> int

@safe extern fun kc_package_files(request: int) -> int

@safe extern fun kc_package_declarations(request, file: int) -> int

@safe extern fun kc_package_import(request, file, declaration, field: int) -> int

@safe extern fun kc_package_resolve(request, file, declaration: int) -> int

@safe extern fun kc_package_child(path, position: int, internal: bool) -> int

@safe extern fun kc_package_link(request, file, declaration, child: int, compute: bool)

@safe extern fun kc_package_finish(request: int)

// Leave path lookup to the filesystem bridge. The graph decides which
// declarations form edges and which dependencies are compiler-private.
fun package_dependency(request, file, declaration: int) -> PackageDependency {
    if DeclKind(kc_rt_declaration(request, file, declaration)) != DeclKind.Import ||
    kc_package_import(request, file, declaration, 0) != 0 {return PackageDependency{}}
    origin := kc_package_import(request, file, declaration, 1)
    name := tr_text(origin)
    if import_source(&name) != ImportSource.Package {
        return PackageDependency{}
    }
    at := kc_package_import(request, file, declaration, 2)
    if name == "std:runtime_task" {
        sp_error(at, (kc_english() ? "std:runtime_task is reserved for the compiler" : "std:runtime_task — внутренний пакет компилятора"))
        return PackageDependency{}
    }
    target := origin
    if !tc_instance_starts(&name, "std:") {
        target = kc_package_resolve(request, file, declaration)
        if target == 0 {
            return PackageDependency{}
        }
        if !package_path_found(target) {
            sp_error(at, (kc_english() ? "package {name} not found. Expected a directory or a .k file at {tr_text(target)}" : "нет пакета {name}: нет папки или файла .k {tr_text(target)}"))
            return PackageDependency{}
        }
    }
    compute := name == "engine:compute" || name == "engine:graphics/compute"
    return PackageDependency{request: kc_package_child(target, at, false), compute: compute}
}

// Depth-first postorder. A suspended frame holds only integer IDs so
// loading another package can safely grow the native request array.
export fun kc_load_package_graph(root: int) -> int {
    cw_reset()
    cw_trusted.clear()
    cxx_reset()
    library_folders.clear()
    cb_symbols.clear()
    header_packages.clear()
    defer {
        header_packages.clear()
    }
    slots: list[PackageSlot]
    stack: list[PackageFrame]
    stack.push(PackageFrame{step: PackageStep.Visit, request: root})
    result := 0
    for {
        frame := stack.pop() or break
        request := frame.request
        if frame.step == PackageStep.Visit {
            key := kc_package_key(request)
            for slots.len <= key {
                slots.push(PackageSlot{})
            }
            result = 0
            switch slots[key].phase {
            case PackagePhase.Ready:
                result = slots[key].owner
                continue
            case PackagePhase.Loading:
                path := tr_text(kc_package_origin(request, false))
                sp_error(kc_package_origin(request, true), (kc_english() ? "import cycle through {path}. Move the shared code to a third package" : "пакеты подключают друг друга по кругу (через {path}): общее вынесите в третий пакет"))
                continue
            case PackagePhase.Failed:
                continue
            case PackagePhase.New:
                slots[key].phase = PackagePhase.Loading
            }
            if !package_open(request) || !runtime_validate(request) {
                slots[key].phase = PackagePhase.Failed
                continue
            }
            frame.key = key
            frame.next = -1
            if runtime_needed(request) {
                frame.step = PackageStep.Runtime
                stack.push(frame)
                runtime := kc_package_child(tc_native_text("std:runtime_task"), kc_package_origin(request, true), true)
                stack.push(PackageFrame{step: PackageStep.Visit, request: runtime})
                continue
            }
        } else if frame.step == PackageStep.Runtime {
            if result == 0 {
                slots[frame.key].phase = PackagePhase.Failed
                continue
            }
            kc_rt_mark(request)
        } else if frame.step == PackageStep.Link && result != 0 {
            kc_package_link(request, frame.file, frame.next - 1, result, frame.compute)
        }
        // Header wrappers and language imports share the same package order.
        count := kc_package_files(request)
        child := 0
        for frame.file < count {
            if frame.next < 0 {
                package_native(request, frame.file)
                frame.count = kc_package_declarations(request, frame.file)
                frame.next = 0
            }
            for frame.next < frame.count {
                dependency := package_dependency(request, frame.file, frame.next)
                frame.next += 1
                if dependency.request == 0 {
                    continue
                }
                frame.compute = dependency.compute
                child = dependency.request
                break
            }
            if child != 0 {
                break
            }
            frame.file += 1
            frame.next = -1
        }
        if child != 0 {
            frame.step = PackageStep.Link
            stack.push(frame)
            stack.push(PackageFrame{step: PackageStep.Visit, request: child})
            continue
        }
        cw_expand(kc_request_info(request, 5))
        kc_package_finish(request)
        slots[frame.key] = PackageSlot{phase: PackagePhase.Ready, owner: request}
        result = request
    }
    return result
}

