package scriptcompile

import "std:os"
import "std:strings"
import "std:binary"
import "std:xz"
import "std:embed"
import "std:time"
import "std:build"
import "std:crypto"
import "desktop"

pub struct File {
    pub path, data: string
}

pub struct Job {
    pub child: desktop.Child
    pub folder, output, result, error: string
    pub phase: int
    started: i64
    link: list[string]
}

pub fun mkdir(path: &string) -> void or string {
    if path == "" || os.is_dir(path) {
        return ok
    }
    parent := os.path_dir(path)
    if parent != path {
        mkdir(parent)?
    }
    return os.make_dir(path)
}

fun tools(folder: &string) -> void or string {
    suffix := build.os == "windows" ? ".exe" : ""
    archive: string
    when build.os == "windows" {
        archive = embed
            .file("engine:vendor/kontur-config/windows-x64.xz")
            .clone()
    }
    else {
        archive = embed
            .file("engine:vendor/kontur-config/linux-x64.xz")
            .clone()
    }
    digest := crypto.hex(crypto.sha256(&archive))
    if os.exists("{folder}/kontur{suffix}") && os.exists("{folder}/tcc/tcc{suffix}") && (os.read_file("{folder}/stamp") or "") == digest {
        return ok
    }
    data := xz.decode(&archive, 64 * 1024 * 1024)?
    if data.len < 12 || data[0..8] != "KTOOLS1\n" {
        return fail "Invalid embedded Kontur toolchain"
    }
    at := 8
    for at < data.len {
        size := int(binary.read_u32_le(&data, at)?)
        at += 4
        if size == 0 {
            break
        }
        bytes := int(binary.read_u64_le(&data, at)?)
        at += 8
        if size < 1 || size > 4096 || bytes < 0 || size + bytes > data.len - at {
            return fail "Invalid embedded tool entry"
        }
        name := data[at..at + size].clone()
        at += size
        if strings.contains(&name, "..") || strings.starts(&name, "/") || strings.contains(&name, ":") {
            return fail "Unsafe embedded tool path"
        }
        path := "{folder}/{name}"
        mkdir(os.path_dir(&path))?
        os.write_file(&path, data[at..at + bytes])?
        at += bytes
        when build.os != "windows" {
            if name == "kontur" || name == "tcc/tcc" {
                _ = os.run_list({"chmod", "u+x", path})
            }
        }
    }
    os.write_file("{folder}/stamp", &digest)?
    return ok
}

pub fun start(folder, source: &string, files: &list[File], tools_folder: &string = "") -> Job or string {
    tool := tools_folder == "" ? "{folder}/tools" : tools_folder.clone()
    tools(&tool)?
    work := "{folder}/work"
    mkdir(&work)?
    for file in &files {
        path := "{work}/{file.path}"
        mkdir(os.path_dir(&path))?
        os.write_file(&path, file.data)?
    }
    os.write_file("{work}/init.k", source)?
    suffix := build.os == "windows" ? ".exe" : ""
    tcc := "{tool}/tcc/tcc{suffix}"
    includes := build.os == "windows" ? "{tool}/tcc" : "{tool}/tcc/lib/tcc"
    output := "{work}/config{suffix}"
    _ = os.remove(&output)
    // Configs are live, local scripts. Emit their C and link it with the
    // bundled TinyCC, independently of the Clang toolchain for app releases.
    native_dir := "{work}/native"
    mkdir(&native_dir)?
    link: list[string] = {tcc, "-B{includes}", "{native_dir}/main.c", "-o", output.clone()}
    when build.os == "windows" {
        // The pinned TinyCC import list predates these FILE operations.
        imports := "{native_dir}/kontur-crt.def"
        os.write_file(&imports, "LIBRARY msvcrt.dll\nEXPORTS\n_lock_file\n_unlock_file\n_ftelli64\n")?
        link.push(imports)
    }
    else {
        link.push("-pthread")
        link.push("-lm")
    }
    child := desktop.spawn({"{tool}/kontur{suffix}", "c", "{work}/init.k", "--split", native_dir}, &work)?
    return ok Job{child: child, folder: work, output: output, link: link, phase: 1, started: time.now()}
}

pub fun poll(job: *Job) {
    if job.phase != 1 && job.phase != 2 {
        return
    }
    job.result.push(desktop.read(job.child))
    job.error.push(desktop.read(job.child, true))
    if job.result.len + job.error.len > 1024 * 1024 || time.since(job.started) > 15 {
        desktop.close(*job.child)
        job.phase = -1
        job.error = "Контур: превышен лимит времени или вывода"
        return
    }
    code := desktop.status(job.child)
    if code == -1 {
        return
    }
    job.result.push(desktop.read(job.child))
    job.error.push(desktop.read(job.child, true))
    desktop.close(*job.child)
    if code != 0 {
        job.phase = -1
        if job.error == "" {
            job.error = "Контур: завершение с кодом {code}"
        }
        return
    }
    if job.phase == 1 {
        linking := job.link.len > 0
        argv: list[string] = linking ? job.link.clone() : {job.output.clone()}
        switch result_value in desktop.spawn(&argv, job.folder) {
        case ok:
            child := result_value
            job.child = child
            if linking {
                job.link.clear()
            } else {
                job.phase = 2
                job.result = ""
                job.started = time.now()
            }
        case fail:
            message := result_value
            job.phase = -1
            job.error = message
        }
    } else {
        job.phase = 3
    }
}

pub fun cancel(job: *Job) {
    desktop.close(*job.child)
    job.phase = -1
}

// The same compiler provides the built-in Kontur language server.
pub fun compiler(folder: &string) -> string or string {
    tools(folder)?
    return ok "{folder}/kontur{build.os=="windows" ? ".exe":""}"
}

// Run a compiled native handler without blocking the render loop.
pub fun execute(executable: &string, arguments: &list[string], folder: &string) -> Job or string {
    argv: list[string] = {executable.clone()}
    for arg in &arguments {
        argv.push(arg.clone())
    }
    child := desktop.spawn(&argv, folder)?
    return ok Job{child: child, folder: folder.clone(), output: executable.clone(), phase: 2, started: time.now()}
}
