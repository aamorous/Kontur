// Kontur Web: the examples built and run in the browser. KonturWeb.run(code, on)
// — on({kind: "built" | "out" | "err" | "error" | "cfail" | "done" | "crash" | "timeout" | "stopped", text, code, ms}).
// run(code, on, limitMs, buildMs) optionally budgets compilation separately.
// KonturWeb.tool(code, args) — the compiler run so over the code (in /work/пример.k):
// ["check", "/work/пример.k", "--at", "3:5"], ["fmt", "/work/пример.k"] — a promise of {code, out,
// err, file}: what an editor asks while the code is written.
(function () {
    "use strict";
    var worker = null,
        ready = null,
        waiting = {},
        ids = 0,
        current = null;

    // Each request follows the current document language, even with a warm worker.
    function language() {
        return /^ru(?:-|$)/i.test(document.documentElement.lang) ? "ru" : "en";
    }

    function message(en, ru) {
        return language() === "ru" ? ru : en;
    }

    function b64(s) {
        if (typeof Uint8Array.fromBase64 === "function") return Uint8Array.fromBase64(s);
        var bin = atob(s),
            u = new Uint8Array(bin.length);
        for (var i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
        return u;
    }

    // Resolve relative to the script even when the page is in a different
    // directory. The offline bundle never calls fetch.
    var xz = typeof KONTUR_WEB_XZ === "string";
    var external = typeof KONTUR_WEB_FILE === "string";
    var compilerURL = external
        ? new URL(KONTUR_WEB_FILE, document.currentScript.src).href
        : null;
    var compressed = null;

    async function unpack() {
        var total = 0;
        for (var entry of KONTUR_WEB_INDEX) {
            var length = entry[1];
            if (!Number.isSafeInteger(length) || length < 0 || length > 64 * 1024 * 1024 - total)
                throw new Error(message("Invalid Kontur Web index", "Повреждён индекс Kontur Web"));
            total += length;
        }

        var stream;
        if (external) {
            var response = await fetch(compilerURL, { credentials: "omit" });
            if (!response.ok || !response.body)
                throw new Error(message("Could not load Kontur Web (HTTP ", "Не удалось загрузить Kontur Web (HTTP ") + response.status + ")");
            stream = response.body;
        } else {
            if (!compressed) compressed = new Blob([b64(KONTUR_WEB_DATA)]);
            stream = compressed.stream();
        }
        var reader = (xz ? stream : stream.pipeThrough(new DecompressionStream("gzip"))).getReader();
        var expected = xz ? KONTUR_WEB_BYTES : total;
        if (!Number.isSafeInteger(expected) || expected <= 0 || expected > 64 * 1024 * 1024)
            throw new Error(message("Invalid Kontur Web archive size", "Некорректный размер архива Kontur Web"));
        var all = new Uint8Array(expected), written = 0;
        for (;;) {
            var part = await reader.read();
            if (part.done) break;
            if (part.value.length > expected - written) {
                await reader.cancel();
                throw new Error(message("Kontur Web archive exceeds its declared size", "Архив Kontur Web длиннее индекса"));
            }
            all.set(part.value, written);
            written += part.value.length;
        }
        if (written !== expected) throw new Error(message("Incomplete Kontur Web archive", "Неполный архив Kontur Web"));

        if (xz) return { init: true, packed: all, index: KONTUR_WEB_INDEX,
            decoder: b64(KONTUR_WEB_XZ), size: total };
        var at = 0, files = Object.create(null), kontur = null, cc = null;
        for (var item of KONTUR_WEB_INDEX) {
            var bytes = all.subarray(at, at + item[1]);
            at += item[1];
            if (item[0] === "kontur.wasm") kontur = bytes;
            else if (item[0] === "cc.wasm") cc = bytes;
            else files[item[0]] = bytes;
        }
        if (!kontur || !cc) throw new Error(message("Missing compiler in the archive", "В архиве нет компилятора"));
        return { init: true, files: files, kontur: kontur, cc: cc };
    }

    function start() {
        var url = URL.createObjectURL(new Blob([KONTUR_WEB_WORKER], { type: "text/javascript" }));
        var instance;
        try {
            instance = new Worker(url);
        } catch (error) {
            URL.revokeObjectURL(url);
            throw error;
        }
        worker = instance;
        instance.onmessage = function (ev) {
            if (instance !== worker) return;
            var m = ev.data;
            if (m.ready) return;
            var on = waiting[m.id];
            if (!on) return;
            if (m.kind === "stage") {
                if (current && current.id === m.id && current.progress)
                    current.progress(m);
                return;
            }
            if (m.kind === "built" && current && current.id === m.id && current.buildMs)
                arm(current, current.limitMs, "run");
            if (m.kind === "frame" && current && current.id === m.id) {
                clearTimeout(current.timer);
                current.timer = null;
                current.acceptKeys = m.waiting;
                const job = current;
                on(m);
                if (current === job) sendNextKey(job);
                return;
            }
            if (
                m.kind === "done" ||
                m.kind === "error" ||
                m.kind === "cfail" ||
                m.kind === "crash" ||
                m.kind === "tool"
            ) {
                delete waiting[m.id];
                if (current && current.id === m.id) {
                    // (a run's end: its time limit off — a tool's isn't one)
                    clearTimeout(current.timer);
                    current = null;
                }
            }
            on(m);
        };
        ready = new Promise(function (resolve, reject) {
            var settled = false;
            function settledStartup(error) {
                if (settled) return;
                settled = true;
                instance.removeEventListener("message", initialized);
                instance.removeEventListener("error", resourceError);
                instance.removeEventListener("messageerror", resourceError);
                URL.revokeObjectURL(url);
                if (error) {
                    instance.terminate();
                    if (worker === instance) worker = null;
                    reject(error);
                } else {
                    function failed(ev) {
                        if (worker === instance)
                            reset({ kind: "crash", text: ev.message || message("WebAssembly worker crashed", "Сбой WebAssembly worker") });
                    }
                    instance.addEventListener("error", failed);
                    instance.addEventListener("messageerror", failed);
                    resolve();
                }
            }
            function initialized(ev) {
                if (ev.data.initError) settledStartup(new Error(ev.data.initError));
                else if (ev.data.ready) settledStartup(null);
            }
            function resourceError(ev) {
                settledStartup(new Error(ev.message || message("Could not load the WebAssembly worker", "Не удалось загрузить WebAssembly worker")));
            }
            instance.addEventListener("message", initialized);
            instance.addEventListener("error", resourceError);
            instance.addEventListener("messageerror", resourceError);
            Promise.resolve()
                .then(function () { return unpack(); })
                .then(function (a) {
                    if (settled) return;
                    // One transfer, no second expanded compiler on the UI thread.
                    a.lang = language();
                    instance.postMessage(a, [a.packed ? a.packed.buffer : a.kontur.buffer]);
                })
                .catch(function (error) {
                    settledStartup(error);
                });
        });
        return ready;
    }

    function reset(reason) {
        var pending = waiting, job = current;
        if (job) clearTimeout(job.timer);
        if (worker) worker.terminate();
        worker = ready = current = null;
        waiting = {};
        for (var k in pending) {
            if (!job || Number(k) !== job.id)
                pending[k]({ kind: "tool", code: -1, out: "", err: message("Stopped", "Остановлено"), file: "" });
        }
        if (job && pending[job.id]) pending[job.id](reason);
    }

    function arm(job, ms, stage) {
        clearTimeout(job.timer);
        job.timer = setTimeout(function () {
            if (job === current) reset({ kind: "timeout", ms: ms, stage: stage });
        }, ms);
    }

    function sendNextKey(job) {
        if (!job.acceptKeys || job.timer || !job.keys.length) return;
        arm(job, job.limitMs, "run");
        worker.postMessage({ id: job.id, key: job.keys.shift() });
    }

    function submit(input, on, limitMs, buildMs, progress) {
        if (current) return Promise.reject(new Error(message("A program is already running", "Программа уже запущена")));
        if (!worker) start();
        var id = ++ids;
        var job = { id: id, limitMs: limitMs || 10000, buildMs: buildMs, progress: progress, keys: [] };
        waiting[id] = on;
        current = job;
        return ready.then(function () {
            if (job !== current) return;
            arm(job, buildMs || job.limitMs, buildMs ? "build" : "run");
            try {
                const runtime = input.project && input.project.runtimeBytes;
                worker.postMessage(Object.assign({ id: id, lang: language() }, input), runtime ? [runtime.buffer] : []);
                job.submitted = true;
            } catch (error) {
                clearTimeout(current.timer);
                current = null;
                delete waiting[id];
                throw error;
            }
            if (input.project) on({ kind: "runtime-ready" });
        }, function (error) {
            if (current !== job) return;
            current = null;
            delete waiting[id];
            throw error;
        });
    }

    window.KonturWeb = {
        available:
            typeof WebAssembly === "object" &&
            (xz || typeof DecompressionStream === "function") &&
            typeof Worker === "function",
        tool: function (code, args) {
            if (!worker) start();
            return ready.then(function () {
                return new Promise(function (resolve) {
                    var id = ++ids;
                    waiting[id] = function (m) {
                        if (m.kind === "tool") resolve(m);
                    };
                    worker.postMessage({ id: id, code: code, tool: args, lang: language() });
                });
            });
        },
        stop: function () {
            if (!current) return false;
            if (current.submitted) reset({ kind: "stopped" });
            else {
                // Still initializing. Retain the worker for the next run.
                var id = current.id, on = waiting[id];
                current = null;
                delete waiting[id];
                on({ kind: "stopped" });
            }
            return true;
        },
        sendKey: function (key) {
            if (!current || !current.acceptKeys || current.keys.length >= 16 ||
                !Number.isInteger(key) || key < 32 || key > 126)
                return false;
            current.keys.push(key);
            sendNextKey(current);
            return true;
        },
        run: function (code, on, limitMs, buildMs, progress) {
            return submit({ code: code }, on, limitMs, buildMs, progress);
        },
        runProject: function (project, on, limitMs) {
            return submit({ project: project }, on, limitMs);
        },
    };
})();
