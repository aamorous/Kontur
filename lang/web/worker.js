// Kontur Web's worker: Kontur's compiler (kontur.wasm) makes C, xcc's wcc (cc.wasm) makes it
// wasm, and that runs — all here, in the browser. A small WASI over files kept in memory.
"use strict";

const E = {
    SUCCESS: 0,
    BADF: 8,
    EXIST: 20,
    INVAL: 28,
    ISDIR: 31,
    NOENT: 44,
    NOSYS: 52,
    NOTDIR: 54,
    NOTEMPTY: 55,
};
const enc = new TextEncoder();
const dec = new TextDecoder();

class Exit {
    constructor(code) {
        this.code = code;
    }
}

// the files: path → bytes; the folders: a set of paths
const files = new Map();
// Only grow buffers allocated here. Imported files may be views into other assets.
const writable = new WeakSet();
const dirs = new Set(["/", "/usr", "/usr/include", "/usr/lib", "/tmp", "/work"]);

function norm(p) {
    const out = [];
    for (const part of p.split("/")) {
        if (!part || part === ".") continue;
        if (part === "..") out.pop();
        else out.push(part);
    }
    return "/" + out.join("/");
}

function parent(p) {
    return norm(p + "/..");
}

function instantiate(module, args, env, stdout, stderr, cwd = "/work") {
    // WASI libc normalizes "/" and "." to the same prefix. The compiler uses
    // absolute paths and needs "/" as the last matching preopen. Preserve
    // the original order for WCC and user programs running in their own cwd.
    const fds = new Map();
    fds.set(module === kontur ? 4 : 3, { dir: "/", name: "/" });
    fds.set(module === kontur ? 3 : 4, { dir: cwd, name: "." });
    let next = 5;
    let mem;
    const u8 = () => new Uint8Array(mem.buffer);
    const dv = () => new DataView(mem.buffer);
    const str = (p, n) => dec.decode(u8().subarray(p, p + n));
    const argv = args.map((a) => enc.encode(a + "\0"));
    const envv = Object.entries(env).map(([k, v]) => enc.encode(k + "=" + v + "\0"));

    function lists(list, ptrs, buf) {
        let at = buf;
        for (let i = 0; i < list.length; i++) {
            dv().setUint32(ptrs + i * 4, at, true);
            u8().set(list[i], at);
            at += list[i].length;
        }
        return E.SUCCESS;
    }

    function sizes(list, countp, sizep) {
        dv().setUint32(countp, list.length, true);
        dv().setUint32(
            sizep,
            list.reduce((n, a) => n + a.length, 0),
            true,
        );
        return E.SUCCESS;
    }

    function resolve(dirfd, p, n) {
        const d = fds.get(dirfd);
        const path = str(p, n);
        return norm(path.startsWith("/") ? path : (d && d.dir ? d.dir : "/") + "/" + path);
    }

    function stat(buf, isDir, size) {
        const v = dv();
        for (let i = 0; i < 64; i++) v.setUint8(buf + i, 0);
        v.setUint8(buf + 16, isDir ? 3 : 4);
        v.setBigUint64(buf + 24, 1n, true);
        v.setBigUint64(buf + 32, BigInt(size), true);
        return E.SUCCESS;
    }

    const wasi = {
        args_get: (ptrs, buf) => lists(argv, ptrs, buf),
        args_sizes_get: (c, s) => sizes(argv, c, s),
        environ_get: (ptrs, buf) => lists(envv, ptrs, buf),
        environ_sizes_get: (c, s) => sizes(envv, c, s),
        fd_write(fd, iovs, n, written) {
            let total = 0;
            for (let i = 0; i < n; i++) {
                const p = dv().getUint32(iovs + i * 8, true),
                    len = dv().getUint32(iovs + i * 8 + 4, true);
                const bytes = u8().subarray(p, p + len);
                total += len;
                if (fd === 1) stdout(bytes.slice());
                else if (fd === 2) stderr(bytes.slice());
                else {
                    const f = fds.get(fd);
                    if (!f || f.dir) return E.BADF;
                    let data = files.get(f.path) || new Uint8Array(0);
                    const at = f.append ? data.length : f.pos;
                    if (!len) continue;
                    if (at + len > data.length) {
                        // Keep the logical length for stat, append, reads and compilation.
                        // wcc emits many small writes and used to copy its entire output each time.
                        if (writable.has(data.buffer) && data.buffer.byteLength >= at + len) {
                            data = new Uint8Array(data.buffer, 0, at + len);
                        } else {
                            const grown = new Uint8Array(Math.max(256, at + len, data.length * 2));
                            writable.add(grown.buffer);
                            grown.set(data);
                            data = grown.subarray(0, at + len);
                        }
                    }
                    data.set(bytes, at);
                    files.set(f.path, data);
                    f.pos = at + len;
                }
            }
            dv().setUint32(written, total, true);
            return E.SUCCESS;
        },
        fd_read(fd, iovs, n, nread) {
            let total = 0;
            if (fd !== 0) {
                const f = fds.get(fd);
                if (!f || f.dir) return E.BADF;
                const data = files.get(f.path) || new Uint8Array(0);
                for (let i = 0; i < n; i++) {
                    const p = dv().getUint32(iovs + i * 8, true),
                        len = dv().getUint32(iovs + i * 8 + 4, true);
                    const part = data.subarray(f.pos, Math.min(data.length, f.pos + len));
                    u8().set(part, p);
                    f.pos += part.length;
                    total += part.length;
                    if (part.length < len) break;
                }
            }
            dv().setUint32(nread, total, true);
            return E.SUCCESS;
        },
        fd_seek(fd, offset, whence, newp) {
            const f = fds.get(fd);
            if (!f || f.dir) return fd < 3 ? E.SUCCESS : E.BADF;
            const size = (files.get(f.path) || []).length;
            const off = Number(offset);
            f.pos = whence === 0 ? off : whence === 1 ? f.pos + off : size + off;
            dv().setBigUint64(newp, BigInt(f.pos), true);
            return E.SUCCESS;
        },
        fd_tell(fd, p) {
            const f = fds.get(fd);
            dv().setBigUint64(p, BigInt(f ? f.pos || 0 : 0), true);
            return E.SUCCESS;
        },
        fd_close(fd) {
            fds.delete(fd);
            return E.SUCCESS;
        },
        fd_sync: () => E.SUCCESS,
        fd_datasync: () => E.SUCCESS,
        fd_fdstat_get(fd, buf) {
            const v = dv();
            for (let i = 0; i < 24; i++) v.setUint8(buf + i, 0);
            const f = fds.get(fd);
            v.setUint8(buf, fd < 3 ? 2 : f && f.dir ? 3 : 4);
            v.setBigUint64(buf + 8, 0xffffffffn, true);
            v.setBigUint64(buf + 16, 0xffffffffn, true);
            return E.SUCCESS;
        },
        fd_fdstat_set_flags: () => E.SUCCESS,
        fd_filestat_get(fd, buf) {
            if (fd < 3) return stat(buf, false, 0);
            const f = fds.get(fd);
            if (!f) return E.BADF;
            return f.dir ? stat(buf, true, 0) : stat(buf, false, (files.get(f.path) || []).length);
        },
        fd_prestat_get(fd, buf) {
            if (fd !== 3 && fd !== 4) return E.BADF;
            dv().setUint8(buf, 0);
            dv().setUint32(buf + 4, 1, true);
            return E.SUCCESS;
        },
        fd_prestat_dir_name(fd, p, n) {
            if (fd !== 3 && fd !== 4) return E.BADF;
            u8().set(enc.encode(fds.get(fd).name).subarray(0, n), p);
            return E.SUCCESS;
        },
        fd_readdir(fd, buffer, length, cookie, used) {
            const f = fds.get(fd);
            if (!f) return E.BADF;
            if (!f.dir) return E.NOTDIR;
            const start = Number(cookie);
            if (!Number.isSafeInteger(start) || start < 0) return E.INVAL;
            const entries = new Map();
            for (const path of dirs)
                if (path !== f.dir && parent(path) === f.dir)
                    entries.set(path.slice(f.dir === "/" ? 1 : f.dir.length + 1), 3);
            for (const path of files.keys())
                if (parent(path) === f.dir)
                    entries.set(path.slice(f.dir === "/" ? 1 : f.dir.length + 1), 4);
            const names = [...entries.keys()].sort();
            let bytes = 0;
            for (let index = start; index < names.length && bytes < length; index++) {
                const name = enc.encode(names[index]),
                    record = new Uint8Array(24 + name.length),
                    view = new DataView(record.buffer);
                view.setBigUint64(0, BigInt(index + 1), true);
                view.setBigUint64(8, BigInt(index + 1), true);
                view.setUint32(16, name.length, true);
                view.setUint8(20, entries.get(names[index]));
                record.set(name, 24);
                const count = Math.min(record.length, length - bytes);
                u8().set(record.subarray(0, count), buffer + bytes);
                bytes += count;
                if (count < record.length) break;
            }
            dv().setUint32(used, bytes, true);
            return E.SUCCESS;
        },
        path_open(dirfd, flags, p, n, oflags, rb, ri, fdflags, fdp) {
            const path = resolve(dirfd, p, n);
            const creat = oflags & 1,
                directory = oflags & 2,
                excl = oflags & 4,
                trunc = oflags & 8;
            if (dirs.has(path)) {
                const fd = next++;
                fds.set(fd, { dir: path });
                dv().setUint32(fdp, fd, true);
                return E.SUCCESS;
            }
            if (directory) return E.NOTDIR;
            if (files.has(path)) {
                if (creat && excl) return E.EXIST;
                if (trunc) files.set(path, new Uint8Array(0));
            } else {
                if (!creat) return E.NOENT;
                if (!dirs.has(parent(path))) return E.NOENT;
                files.set(path, new Uint8Array(0));
            }
            const fd = next++;
            fds.set(fd, { path, pos: 0, append: !!(fdflags & 1) });
            dv().setUint32(fdp, fd, true);
            return E.SUCCESS;
        },
        path_filestat_get(dirfd, flags, p, n, buf) {
            const path = resolve(dirfd, p, n);
            if (dirs.has(path)) return stat(buf, true, 0);
            if (files.has(path)) return stat(buf, false, files.get(path).length);
            return E.NOENT;
        },
        path_create_directory(dirfd, p, n) {
            const path = resolve(dirfd, p, n);
            if (dirs.has(path) || files.has(path)) return E.EXIST;
            dirs.add(path);
            return E.SUCCESS;
        },
        path_remove_directory(dirfd, p, n) {
            const path = resolve(dirfd, p, n);
            if (!dirs.has(path)) return E.NOENT;
            for (const f of files.keys()) if (f.startsWith(path + "/")) return E.NOTEMPTY;
            dirs.delete(path);
            return E.SUCCESS;
        },
        path_unlink_file(dirfd, p, n) {
            const path = resolve(dirfd, p, n);
            if (dirs.has(path)) return E.ISDIR;
            return files.delete(path) ? E.SUCCESS : E.NOENT;
        },
        path_rename(fd1, p1, n1, fd2, p2, n2) {
            const a = resolve(fd1, p1, n1),
                b = resolve(fd2, p2, n2);
            if (!files.has(a)) return E.NOENT;
            files.set(b, files.get(a));
            files.delete(a);
            return E.SUCCESS;
        },
        clock_time_get(id, precision, p) {
            const ns =
                id === 0
                    ? BigInt(Date.now()) * 1000000n
                    : BigInt(Math.round(performance.now() * 1e6));
            dv().setBigUint64(p, ns, true);
            return E.SUCCESS;
        },
        clock_res_get(id, p) {
            dv().setBigUint64(p, 1000n, true);
            return E.SUCCESS;
        },
        random_get(p, n) {
            crypto.getRandomValues(u8().subarray(p, p + n));
            return E.SUCCESS;
        },
        sched_yield: () => E.SUCCESS,
        poll_oneoff: () => E.NOSYS,
        proc_exit(code) {
            throw new Exit(code);
        },
    };
    const api = new Proxy(wasi, { get: (t, k) => t[k] || (() => E.NOSYS) });
    const unstable = new Proxy(wasi, {
        get(t, k) {
            // The original WASI ABI numbered CUR, END and SET in that order.
            if (k === "fd_seek")
                return (fd, offset, whence, result) => {
                    if (whence > 2) return E.INVAL;
                    return t.fd_seek(fd, offset, (whence + 1) % 3, result);
                };
            return api[k];
        },
    });
    const imports = { wasi_snapshot_preview1: api, wasi_unstable: unstable };
    const inst = new WebAssembly.Instance(module, imports);
    mem = inst.exports.memory;
    return inst.exports;
}

function run(module, args, env, stdout, stderr, cwd) {
    const program = instantiate(module, args, env, stdout, stderr, cwd);
    try {
        program._start();
        return 0;
    } catch (e) {
        if (e instanceof Exit) return e.code;
        throw e;
    }
}

let kontur, cc;
let interactive = null;

function collect() {
    const parts = [];
    const f = (b) => parts.push(b);
    f.bytes = () => {
        let n = 0;
        for (const p of parts) n += p.length;
        const all = new Uint8Array(n);
        let at = 0;
        for (const p of parts) {
            all.set(p, at);
            at += p.length;
        }
        return all;
    };
    f.text = () => dec.decode(f.bytes());
    return f;
}

// Flush small writes together so a print loop cannot fill the WebView event queue.
// A stream can split one UTF-8 character across consecutive WASI writes.
function consoleStreams(say, lang) {
    const limit = 524288;
    let size = 0, sent = 0, truncated = false;
    function stream(kind) {
        const decoder = new TextDecoder();
        // Batch independently so alternating stdout/stderr cannot defeat the bound.
        let pending = "";
        function flush() {
            if (pending) say(kind, { text: pending });
            pending = "";
        }
        function put(text) {
            if (!text) return;
            pending += text;
            if (++sent <= 16 || pending.length >= 8192) flush();
        }
        return {
            write(data) {
                if (truncated) return;
                const chunk = data.subarray(0, limit - size);
                size += chunk.length;
                put(decoder.decode(chunk, { stream: true }));
                if (chunk.length < data.length) {
                    truncated = true;
                    stdout.close();
                    stderr.close();
                    say("err", { text: lang === "ru" ? "\n[Вывод обрезан]\n" : "\n[Output truncated]\n" });
                }
            },
            close() { put(decoder.decode()); flush(); },
        };
    }
    const stdout = stream("out"), stderr = stream("err");
    return [stdout, stderr];
}

// Run each frame on the same instance. Return to the worker event loop
// between calls so input can use postMessage on ordinary static hosting.
function runInteractive(module, id, say, lang) {
    let out, err;
    const program = instantiate(module, [lang === "ru" ? "пример" : "example"], {}, (data) => out.write(data), (data) => err.write(data));

    function frame(action) {
        let text = "", stderr = "", code = null, failure = null;
        [out, err] = consoleStreams((kind, record) => {
            if (kind === "out") text += record.text;
            else stderr += record.text;
        }, lang);
        try {
            code = action();
            program.fflush(0);
            if (code !== null) program.exit(code);
        } catch (error) {
            if (error instanceof Exit) code = error.code;
            else failure = String(error.message || error);
        } finally {
            out.close();
            err.close();
        }
        const waiting = code === null && failure === null;
        say("frame", { text, stderr, waiting });
        if (!waiting) {
            interactive = null;
            if (failure !== null) say("crash", { text: failure });
            else say("done", { code });
        }
    }

    interactive = {
        id,
        key: (key) => frame(() => program.kontur_on_key(key) ? null : 0),
    };
    frame(() => {
        program._start0();
        const code = program.__main_void();
        return code === 0 ? null : code;
    });
}

async function runProject(project, say, lang) {
    const root = "/work/editor-project";
    const build = "/work/editor-build";
    const output = build + "/program.wasm";
    const created = new Set();
    function pathFor(name) {
        if (
            typeof name !== "string" ||
            name.includes("\\") ||
            name.includes("\0") ||
            name.split("/").some((part) => part === "" || part === "." || part === "..")
        )
            throw new Error("Invalid project path");
        return root + "/" + name;
    }
    function directory(path) {
        while (!dirs.has(path)) {
            dirs.add(path);
            created.add(path);
            path = parent(path);
        }
    }
    function diagnostic(out, err) {
        return (err.text() + out.text()).split(root + "/").join("");
    }
    try {
        directory(root);
        directory(build);
        for (const { name, text } of project.files) {
            const path = pathFor(name);
            directory(parent(path));
            files.set(path, enc.encode(text));
        }
        const entry = pathFor(project.entry);
        if (project.runtimeBytes) {
            files.set(output, project.runtimeBytes);
        } else if (project.language === "wasm" || project.language === "javascript") {
            const bytes = atob(project.wasm);
            const binary = new Uint8Array(bytes.length);
            for (let i = 0; i < binary.length; ++i) binary[i] = bytes.charCodeAt(i);
            files.set(output, binary);
        } else {
            let sources;
            if (project.language === "kontur") {
                const folder = parent(entry);
                const count = project.files.filter(({ name }) => {
                    return name.endsWith(".k") && !name.endsWith("_test.k") && parent(pathFor(name)) === folder;
                }).length;
                const compilerOut = collect(), compilerErr = collect();
                const code = run(
                    kontur,
                    ["kontur", "c", count > 1 ? folder : entry, "--os", "web", "--debug"],
                    { KONTUR_STACKFUL: "1", KONTUR_LANG: lang },
                    compilerOut,
                    compilerErr,
                    root,
                );
                if (code !== 0) return say("error", { code, text: compilerErr.text().split(root + "/").join("") });
                const generated = build + "/program.c";
                files.set(generated, compilerOut.bytes());
                sources = [generated];
            } else if (project.language === "c") {
                const folder = parent(entry);
                sources = project.files
                    .filter(({ name }) => name.endsWith(".c") && parent(pathFor(name)) === folder)
                    .map(({ name }) => pathFor(name));
            } else throw new Error("Unsupported language");
            const out = collect(), err = collect();
            const code = run(
                cc,
                ["cc", "--stack-size=1048576", "-I" + root, "-I" + parent(entry), "-o", output, ...sources],
                {},
                out,
                err,
                root,
            );
            if (code !== 0 || !files.has(output)) return say("cfail", { code: code || 1, text: diagnostic(out, err) });
        }
        const program = await WebAssembly.compile(files.get(output));
        say("built");
        const [stdout, stderr] = consoleStreams(say, lang);
        const argv = [project.entry, ...project.arguments];
        if (project.language === "javascript") argv.unshift("qjs");
        if (project.language === "python") argv.unshift("python");
        let code;
        try {
            code = run(program, argv, {}, stdout.write, stderr.write, root);
        } finally {
            stdout.close();
            stderr.close();
        }
        say("done", { code });
    } finally {
        for (const path of files.keys()) {
            if (path.startsWith(root + "/") || path.startsWith(build + "/")) files.delete(path);
        }
        for (const path of dirs) {
            if (created.has(path) || path.startsWith(root + "/") || path.startsWith(build + "/"))
                dirs.delete(path);
        }
    }
}

// The optional XZ package decodes away from the UI thread. The decoder
// requests no WASI imports and can access only its private WASM memory.
async function expandArchive(m) {
    const { instance } = await WebAssembly.instantiate(m.decoder, {});
    const xz = instance.exports;
    const input = xz.malloc(m.packed.length);
    const output = xz.malloc(m.size);
    if (!input || !output) throw new Error(m.lang === "ru" ? "Недостаточно памяти для Kontur Web" : "Not enough memory for Kontur Web");
    new Uint8Array(xz.memory.buffer, input, m.packed.length).set(m.packed);
    if (xz.kontur_xz_decode_exact(input, m.packed.length, output, m.size))
        throw new Error(m.lang === "ru" ? "Повреждён архив Kontur Web" : "Invalid Kontur Web archive");
    const bytes = new Uint8Array(xz.memory.buffer, output, m.size);
    let at = 0;
    m.files = Object.create(null);
    for (const [path, size] of m.index) {
        const part = bytes.subarray(at, at + size);
        at += size;
        if (path === "kontur.wasm") m.kontur = part;
        else if (path === "cc.wasm") m.cc = part;
        else m.files[path] = part;
    }
    if (at !== m.size || !m.kontur || !m.cc) throw new Error(m.lang === "ru" ? "Неполный архив Kontur Web" : "Incomplete Kontur Web archive");
}

// Older editors pass the Russian filename even when requesting English
// diagnostics. Keep exactly one source in /work when the editor switches.
const examplePath = "/work/example.k";
const legacyPath = "/work/пример.k";
function setSource(path, source) {
    files.delete(path === examplePath ? legacyPath : examplePath);
    files.set(path, enc.encode(source));
}

self.onmessage = async (ev) => {
    const m = ev.data;
    const lang = m.lang === "ru" ? "ru" : "en";
    if (m.key !== undefined) {
        if (interactive?.id === m.id && Number.isInteger(m.key) && m.key >= 32 && m.key <= 126)
            interactive.key(m.key);
        return;
    }
    if (m.init) {
        try {
            if (m.packed) await expandArchive(m);
            for (const [path, bytes] of Object.entries(m.files)) {
                let d = parent(path);
                while (!dirs.has(d)) {
                    dirs.add(d);
                    d = parent(d);
                }
                // Do not retain both compiler modules through a header's view.
                files.set(path, bytes.buffer === m.kontur.buffer ? bytes.slice() : bytes);
            }
            kontur = await WebAssembly.compile(m.kontur);
            cc = await WebAssembly.compile(m.cc);
            self.postMessage({ ready: true });
        } catch (error) {
            self.postMessage({ initError: String(error) });
        }
        return;
    }
    if (m.tool) {
        // (the compiler's own tools over the code — kontur check (errors, what's at a place, names
        // that fit), kontur fmt: what an editor asks while it's written; the file after, too)
        const t0 = performance.now();
        try {
            const path = m.tool.includes(examplePath) ? examplePath : legacyPath;
            setSource(path, m.code);
            const o = collect(),
                e = collect();
            const code = run(kontur, ["kontur"].concat(m.tool), { KONTUR_LANG: lang }, o, e);
            self.postMessage({
                id: m.id,
                kind: "tool",
                code,
                out: o.text(),
                err: e.text(),
                file: dec.decode(files.get(path) || new Uint8Array(0)),
                ms: Math.round(performance.now() - t0),
            });
        } catch (err) {
            self.postMessage({
                id: m.id,
                kind: "tool",
                code: -1,
                out: "",
                err: String((err && err.message) || err),
                file: m.code,
            });
        }
        return;
    }
    const t0 = performance.now();
    const say = (kind, extra) =>
        self.postMessage(
            Object.assign({ id: m.id, kind, ms: Math.round(performance.now() - t0) }, extra || {}),
        );
    try {
        if (m.project) {
            await runProject(m.project, say, lang);
            return;
        }
        for (const p of ["/work/x.c", "/work/x.wasm"]) files.delete(p);
        const path = lang === "ru" ? legacyPath : examplePath;
        setSource(path, m.code + "\n");
        // 1. Kontur → C
        say("stage", { stage: "kontur" });
        const c = collect(),
            ce = collect();
        // (xcc takes no case inside a block: a task made into steps is one — each task on a stack here)
        const code1 = run(
            kontur,
            ["kontur", "c", path, "--os", "web", "--debug"],
            { KONTUR_STACKFUL: "1", KONTUR_LANG: lang },
            c,
            ce,
        );
        if (code1 !== 0) return say("error", { text: ce.text().replace(/\/work\//g, "") });
        const generated = c.bytes();
        files.set("/work/x.c", generated);
        // Only an explicit, typed Kontur export opts in. Comments and local
        // functions in the user's source cannot change the linker flags.
        const callback = /^K_EXPORT [^\n]*\bkontur_on_key\([^\n]*\);$/m.exec(dec.decode(generated));
        if (callback && !/^K_EXPORT bool kontur_on_key\(i32 \w+\);$/.test(callback[0]))
            return say("error", { text: (lang === "ru" ? "Для ввода объявите " : "To accept input, declare ") + "export fun kontur_on_key(key: i32) -> bool" });
        const exports = callback
            ? ["-ekontur_on_key", "-e_start0", "-e__main_void", "-efflush", "-eexit"]
            : [];
        // 2. C → wasm (xcc's wcc)
        say("stage", { stage: "xcc" });
        const w = collect(),
            we = collect();
        const code2 = run(
            cc,
            ["cc", "--stack-size=1048576", ...exports, "-o", "/work/x.wasm", "/work/x.c"],
            {},
            w,
            we,
        );
        if (code2 !== 0 || !files.has("/work/x.wasm"))
            return say("cfail", { text: (we.text() + w.text()).replace(/\/work\//g, "") });
        const prog = await WebAssembly.compile(files.get("/work/x.wasm"));
        say("built");
        if (callback) {
            runInteractive(prog, m.id, say, lang);
            return;
        }
        // 3. run it: what it prints, as it prints
        const [out, err] = consoleStreams(say, lang);
        let code3;
        try {
            code3 = run(prog, [lang === "ru" ? "пример" : "example"], {}, out.write, err.write);
        } finally {
            out.close();
            err.close();
        }
        say("done", { code: code3 });
    } catch (e) {
        say("crash", { text: String((e && e.message) || e) });
    }
};
