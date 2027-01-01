// Run the delivered WASM compiler/worker and the documentation's inline editor.
// Test tool only: node source/web/check.cjs
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const http = require("node:http");
const { chromium } = require("playwright");
const docs = path.resolve(__dirname, "../../docs");
const fixtures = path.resolve(__dirname, "../../tests/web");
// Pass exported folders after the script path to check gzip/XZ bundles in
// addition to the checked-in, self-contained version.
const exportsToCheck = process.argv.slice(2).map((dir) => path.resolve(dir));
let downloads = 0, truncate = false;
const cases = [],
    errors = [];
const server = http.createServer((request, response) => {
    const name = new URL(request.url, "http://localhost").pathname;
    const file = /^\/export\/(\d+)\/(kontur-web(?:\.js|-[0-9a-f]{64}\.bin))$/.exec(name);
    if (file && exportsToCheck[file[1]]) {
        const script = file[2].endsWith(".js");
        response.setHeader("Content-Type", script ? "text/javascript; charset=utf-8" : "application/octet-stream");
        response.setHeader("Cache-Control", "no-store");
        const data = fs.readFileSync(path.join(exportsToCheck[file[1]], file[2]));
        if (!script) downloads++;
        return response.end(!script && truncate ? data.subarray(0, -1) : data);
    }
    if (name === "/worker.html") {
        response.setHeader("Content-Type", "text/html; charset=utf-8");
        return response.end(
            '<!doctype html><meta charset="utf-8"><script src="kontur-web.js"></script>',
        );
    }
    if (name === "/empty.html") {
        response.setHeader("Content-Type", "text/html; charset=utf-8");
        return response.end("<!doctype html><title>Kontur Web</title>");
    }
    if (name === "/favicon.ico") {
        response.writeHead(204);
        return response.end();
    }
    if (!["/index.html", "/ru.html", "/en.html", "/kontur-web.js"].includes(name)) {
        response.writeHead(404);
        return response.end();
    }
    response.setHeader(
        "Content-Type",
        name.endsWith(".js") ? "text/javascript; charset=utf-8" : "text/html; charset=utf-8",
    );
    response.end(fs.readFileSync(path.join(docs, name.slice(1))));
});
(async () => {
    await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
    const base = "http://127.0.0.1:" + server.address().port;
    const browser = await chromium.launch({
        executablePath: process.env.CHROMIUM || "/usr/bin/chromium",
        headless: true,
        args: ["--no-sandbox", "--disable-dev-shm-usage"],
    });
    try {
        const page = await browser.newPage();
        page.setDefaultTimeout(60000);
        page.on("pageerror", (error) => errors.push(error.message));
        await page.goto(base + "/worker.html");
        await page.waitForFunction(() => window.KonturWeb?.available);
        const tool = (code, args) =>
            page.evaluate(
                ([source, command]) => KonturWeb.tool(source, command),
                [code, args],
            );
        const check = (source) =>
            tool(source, ["check", "/work/пример.k", "--os", "web", "--debug"]);
        const hello =
            "import \"std:fmt\"\nfun identity[T](value: T) -> T = value\nfun main() { items: list[int] = {40, 2}; moved := identity[list[int]](items); fmt.println(\"Kontur wasm: {identity[int](moved[0] + moved[1])}\") }\n";
        let result = await check(hello);
        assert.equal(result.code, 0, JSON.stringify(result));
        assert.deepEqual(JSON.parse(result.out).diagnostics, []);
        cases.push("WASM check/generic explicit call");
        result = await check('fun main() { value: int = "bad" }\n');
        assert.notEqual(result.code, 0);
        assert(JSON.parse(result.out).diagnostics.length > 0);
        const english = JSON.parse(result.out).diagnostics[0];
        assert.match(english.msg, /expected int, found &string/);
        const newPath = await tool('fun main() { value: int = "bad" }\n',
            ["check", "/work/example.k", "--os", "web", "--debug"]);
        assert.notEqual(newPath.code, 0);
        assert.deepEqual(JSON.parse(newPath.out).diagnostics[0], { ...english, file: "/work/example.k" });
        const formatted = await tool("fun main(){ x:=1\n}\n", ["fmt", "/work/example.k"]);
        assert.equal(formatted.code, 0, formatted.err);
        assert.match(formatted.file, /fun main\(\) \{/);
        cases.push("English filename and legacy editor path in the same worker");
        await page.evaluate(() => document.documentElement.lang = "ru");
        const russian = JSON.parse((await check('fun main() { value: int = "bad" }\n')).out).diagnostics[0];
        assert.match(russian.msg, /нужен int/);
        assert.deepEqual({ ...english, msg: russian.msg }, russian);
        const twoErrors = 'fun accept(x: int, y: int) {}\nfun main() { accept("a", "b") }\n';
        const positions = async () => JSON.parse((await check(twoErrors)).out)
            .diagnostics.map(({ line, col }) => [line, col]);
        const expectedPositions = await positions();
        assert.equal(expectedPositions.length, 2);
        await page.evaluate(() => document.documentElement.lang = "en");
        assert.deepEqual(await positions(), expectedPositions);
        await page.evaluate(() => document.documentElement.lang = "ru");
        cases.push("WASM English and Russian diagnostics in the same worker");
        cases.push("Independent errors on one line survive translation");
        result = await check(
            "import \"std:strings\"\nfun main() -> void or string { n := strings.parse_int(\"12\") or return; ok() }\n",
        );
        assert.notEqual(result.code, 0);
        assert(
            JSON.parse(result.out).diagnostics.some((item) =>
                item.msg.includes("or return без значения удалён"),
            ),
        );
        cases.push("WASM rejects obsolete bare or return");
        result = await tool("fun main(){ x:=1\n}\n", ["fmt", "/work/пример.k"]);
        assert.equal(result.code, 0, result.err);
        assert.match(result.file, /fun main\(\) \{/);
        cases.push("WASM formatter");
        result = await tool(
            'import("std:fmt"; "std:strings")\nfun main(){fmt.println(strings.trim("  Kontur  "))}\n',
            ["fmt", "/work/пример.k"],
        );
        assert.equal(result.code, 0, result.err);
        const grouped = result.file;
        assert.match(grouped, /import \(\n    "std:fmt"\n    "std:strings"\n\)/);
        result = await check(grouped);
        assert.equal(result.code, 0, JSON.stringify(result));
        assert.deepEqual(JSON.parse(result.out).diagnostics, []);
        cases.push("WASM format and check grouped imports");
        result = await tool(
            "enum Mode u8 { Idle = 1, Active, }\nunion Value { int, map[string, int], }\nfun main() {}\n",
            ["fmt", "/work/пример.k"],
        );
        assert.equal(result.code, 0, result.err);
        assert.match(result.file, /enum Mode u8 \{\n    Idle = 1\n    Active\n\}/);
        assert.match(result.file, /union Value \{\n    int\n    map\[string, int\]\n\}/);
        const variants = result.file;
        result = await tool(variants, ["fmt", "/work/пример.k"]);
        assert.equal(result.code, 0, result.err);
        assert.equal(result.file, variants);
        result = await check(variants);
        assert.equal(result.code, 0, JSON.stringify(result));
        assert.deepEqual(JSON.parse(result.out).diagnostics, []);
        cases.push("WASM formats variants once and preserves nested type separators");
        result = await tool(
            "fun main(){ values:list[int]=true ? {1,2}:{3}; assert(values[1]==2) }\n",
            ["fmt", "/work/пример.k"],
        );
        assert.equal(result.code, 0, result.err);
        assert.match(result.file, /true \? \{/);
        result = await check(result.file);
        assert.equal(result.code, 0, JSON.stringify(result));
        assert.deepEqual(JSON.parse(result.out).diagnostics, []);
        cases.push("WASM formatter keeps ternary list literals distinct from optional types");
        const toc = fs.readFileSync(path.join(docs, "doc.md"), "utf8");
        const markdown = Array.from(toc.matchAll(/\]\((guide\/[^)]+\.md)\)/g),
            ([, file]) => fs.readFileSync(path.join(docs, file), "utf8")).join("\n");
        const section = markdown.slice(markdown.indexOf("### Сеть и база — в фоне"));
        const sample = /```k check[^\n]*\n([\s\S]*?)\n```/.exec(section)[1];
        result = await check(sample);
        assert.equal(result.code, 0, JSON.stringify(result));
        assert.deepEqual(JSON.parse(result.out).diagnostics, []);
        cases.push("cross-platform HTTP documentation sample");
        const wsSample = /```k check[^\n]*\n([\s\S]*?)\n```/.exec(
            markdown.slice(markdown.indexOf("### WebSocket")),
        )[1];
        result = await check(wsSample);
        assert.equal(result.code, 0, JSON.stringify(result));
        assert.deepEqual(JSON.parse(result.out).diagnostics, []);
        cases.push("cross-platform WebSocket documentation sample");
        result = await check('import "std:net"\nfun main() {}\n');
        assert.notEqual(result.code, 0);
        assert(
            JSON.parse(result.out).diagnostics.some((item) =>
                /std:net под web пока нет/.test(item.msg),
            ),
        );
        cases.push("raw socket platform diagnostic");

        async function run(source, expected, compileFailure) {
            const messages = await page.evaluate(
                (code) =>
                    new Promise((resolve, reject) => {
                        const events = [];
                        KonturWeb.run(
                            code,
                            (event) => {
                                events.push(event);
                                if (
                                    ["done", "error", "cfail", "crash", "timeout"].includes(
                                        event.kind,
                                    )
                                )
                                    resolve(events);
                            },
                            30000,
                        ).catch(reject);
                    }),
                source,
            );
            const last = messages[messages.length - 1];
            if (compileFailure) {
                assert.equal(last.kind, "cfail", JSON.stringify(messages));
                assert.match(last.text, compileFailure);
                return;
            }
            assert.equal(last.kind, "done", JSON.stringify(messages));
            assert.equal(last.code, 0, JSON.stringify(messages));
            assert.equal(
                messages
                    .filter((m) => m.kind === "out")
                    .map((m) => m.text)
                    .join(""),
                expected,
            );
            assert.equal(
                messages
                    .filter((m) => m.kind === "err")
                    .map((m) => m.text)
                    .join(""),
                "",
            );
        }

        await run(hello, "Kontur wasm: 42\n");
        await run(grouped, "Kontur\n");
        cases.push("WASM run grouped imports");
        cases.push("WASM C compilation/execution");
        const numbers = fs.readFileSync(path.join(fixtures, "469_constant_numbers.k"), "utf8");
        await run(numbers + "\nfun main() {\n    integer_to_single_rounds_once()\n    exact_real_constants()\n}\n", "");
        cases.push("WASM exact f32 and f64 constants through XCC");
        const initializerCleanup = fs.readFileSync(path.join(fixtures, "../regressions/501_initializer_cleanup.k"), "utf8").replace(/@test\s+fun/g, "fun");
        await run(initializerCleanup + "\nfun main() {\n    partial_assignment_releases_staged_owner_on_error()\n    partial_declaration_releases_initialized_owner_on_error()\n    missing_later_values_release_earlier_owners()\n    staged_moves_are_released_exactly_once()\n}\n", "");
        cases.push("WASM cleans earlier owners when a later initializer returns early");
        const tupleOrder = fs.readFileSync(path.join(fixtures, "../regressions/502_tuple_order.k"), "utf8").replace(/@test\s+fun/g, "fun");
        await run(tupleOrder + "\nfun main() {\n    tuple_return_reads_each_member_in_source_order()\n    tuple_return_preserves_conditional_evaluation()\n}\n", "");
        cases.push("WASM returns tuple members in source order");
        const arenaOrder = fs.readFileSync(path.join(fixtures, "../regressions/504_arena_order.k"), "utf8").replace(/@test\s+fun/g, "fun");
        await run(arenaOrder + "\nfun main() {\n    arena_record_initializes_fields_in_source_order()\n    arena_record_preserves_named_argument_order()\n    arena_record_saves_fields_before_formatting()\n    arena_record_releases_partial_values_on_error()\n}\n", "");
        cases.push("WASM initializes arena-backed records in source order");
        const bound = fs.readFileSync(path.join(fixtures, "e_constant_bound_overflow.k"), "utf8");
        const overflow = JSON.parse((await check(bound)).out).diagnostics;
        assert.equal(overflow.length, 1, JSON.stringify(overflow));
        assert.match(overflow[0].msg, /переполнение сложения/);
        cases.push("WASM single diagnostic for a failed array bound");
        // Passing an address-taken lambda must retain its literals and
        // transitive callees through both the frontend and the wasm linker.
        const arrows = fs.readFileSync(path.join(fixtures, "435_ufcs_arrow.k"), "utf8");
        await run(arrows, "ufcs\n");
        cases.push("WASM lambdas, captures, UFCS and list chains");
        result = await check(
            'import "std:fmt"\nfun main() { items: list[int] = {1, 2, 3}\n    fmt.println(items.each(x -> x *= 2))\n}\n',
        );
        assert.notEqual(result.code, 0);
        assert(JSON.parse(result.out).diagnostics.some(({ msg }) =>
            msg.includes("each ничего не возвращает") && msg.includes("выведи сам список")));
        cases.push("WASM explains why each cannot be printed directly");
        for (const name of ["450_print_aggregates", "452_print_maps", "453_print_values", "454_list_retain"]) {
            const source = fs.readFileSync(path.join(fixtures, name + ".k"), "utf8");
            const [program, output] = source.split("// Вывод:\n");
            await run(program, output.replace(/^\/\/ /gm, ""));
            cases.push("WASM " + name);
        }
        const lesson = (id, book = markdown) => {
            const section = book.split("```k run id=" + id + "\n")[1];
            assert.ok(section, "missing lesson " + id);
            return section.split("\n```")[0];
        };
        await run(lesson("first-animation"), "3.0 с\n");
        await run(lesson("web-greeting"), "Сумма 108\n");
        await run(lesson("archive-roundtrip"), "map/title.txt — 12 байт\nmap/tiles.bin — 3 байт\nОстров\n");
        cases.push("WASM documentation, ZIP and gzip with UTF-8 text and binary data");
        const englishRoot = path.join(docs, "en");
        const englishToc = fs.readFileSync(path.join(englishRoot, "doc.md"), "utf8");
        const englishBook = Array.from(englishToc.matchAll(/\]\((guide\/[^)]+\.md)\)/g),
            ([, file]) => fs.readFileSync(path.join(englishRoot, file), "utf8")).join("\n");
        await page.evaluate(() => document.documentElement.lang = "en");
        await run(lesson("two-squares", englishBook), "25\n");
        await run(lesson("first-animation", englishBook), "3.0 s\n");
        await run(lesson("web-greeting", englishBook), "Sum 108\n");
        await run(lesson("archive-roundtrip", englishBook), "map/title.txt — 6 bytes\nmap/tiles.bin — 3 bytes\nIsland\n");
        await run(lesson("game-rpc-db", englishBook), "Moves 8 · charge 0 · score 18\nBeacon lit!\n");
        await page.evaluate(() => document.documentElement.lang = "ru");
        cases.push("English task, animation, archive and RPC lessons run in WebAssembly");
        const frames = lesson("frame-report");
        await run(frames, "Опоздало 2 из 4\nХудший кадр занял 19000 мкс\n");
        await run(frames.replace("&frames, 60", "&frames, 30"), "Опоздало 0 из 4\nХудший кадр занял 19000 мкс\n");
        await run(frames.replace("17880", "?"), "нет времени в строке 2\n");
        cases.push("WASM frame report, edited budget and error propagation");
        result = await check('import "engine:model"\nfun main() { _ = model.cube() }\n');
        assert.notEqual(result.code, 0);
        assert.match(result.out + result.err, /model|engine/);
        cases.push("WASM compiler excludes the native engine");
        const retain = /```k run id=lambda-retain\n([\s\S]*?)\n```/.exec(markdown);
        assert.ok(retain, "missing lambda-retain in the documentation");
        await run(retain[1], "[20, 40]\n");
        await run(retain[1].replace(">= 10", ">= 15"), "[40]\n");
        result = await check(retain[1].replace(".retain(", ".where(").replace(".each(p -> p *= 2)", ".map(p -> p * 2)"));
        assert.notEqual(result.code, 0);
        assert(JSON.parse(result.out).diagnostics.some(({ msg }) => msg.includes("retain(...).each(...)")));
        cases.push("WASM filtering in place and edited threshold");
        // Use the actual Lab lesson. Run it twice with an edited capture: the
        // compiler caches and the in-memory table must not survive a new run.
        const ranking = /```k run id=db-ranking\n([\s\S]*?)\n```/.exec(markdown);
        assert.ok(ranking, "missing db-ranking in the documentation");
        await run(ranking[1], "1 160\n");
        await run(ranking[1].replace("bonus := 30", "bonus := 10"), "2 150\n");
        cases.push("WASM db transaction and edited leaderboard in a fresh instance");
        const game = /```k run id=game-rpc-db\n([\s\S]*?)\n```/.exec(markdown);
        assert.ok(game, "missing game-rpc-db in the documentation");
        await run(game[1], "Ходов 8 · заряд 0 · очков 18\nМаяк спасён!\n");
        await run(game[1].replace("+++!+++!", "+!+!+!+!"), "Ходов 8 · заряд 0 · очков 4\nМаяк погас\n");
        cases.push("WASM local RPC, database update and edited moves");
        for (const interrupt of ["stopped", "timeout"]) {
            const trace = await page.evaluate((mode) => new Promise((resolve, reject) => {
                const events = [];
                KonturWeb.run("fun main() { for {} }\n", (m) => {
                    events.push(m.stage || m.kind);
                    if (m.kind === "built") {
                        if (mode === "stopped") KonturWeb.stop();
                    } else {
                        resolve({ kind: m.kind, events });
                    }
                }, mode === "timeout" ? 40 : 10000, 30000, (m) => events.push(m.stage)).catch(reject);
            }), interrupt);
            assert.equal(trace.kind, interrupt, JSON.stringify(trace));
            assert.deepEqual(trace.events, ["kontur", "xcc", "built", interrupt === "timeout" ? "run" : "stopped"]);
            assert.equal(await page.evaluate(() => KonturWeb.stop()), false);
            await run(hello, "Kontur wasm: 42\n");
        }
        cases.push("Separate build/run limits, stop and restart");
        const noisy = await page.evaluate(() => new Promise((resolve, reject) => {
            const output = { out: "", err: "", messages: 0 };
            KonturWeb.run('import "std:fmt"\nfun main() { for i in 0..50000 { fmt.print("язык"); debug(i) } }\n', (m) => {
                if (m.kind === "built") return;
                if (m.kind === "out" || m.kind === "err") {
                    output[m.kind] += m.text;
                    output.messages++;
                    return;
                }
                const bytes = new TextEncoder().encode(output.out + output.err);
                resolve({
                    end: m.kind,
                    messages: output.messages,
                    truncated: output.err.split("[Вывод обрезан]").length - 1,
                    length: bytes.length,
                    first: output.out.slice(0, 4),
                });
            }, 30000).catch(reject);
        }));
        assert.equal(noisy.end, "done", JSON.stringify(noisy));
        assert.equal(noisy.first, "язык");
        assert.equal(noisy.truncated, 1);
        assert(noisy.messages < 128 && noisy.length >= 524288 && noisy.length < 524400);
        cases.push("Bounded UTF-8 output on alternating streams");
        for (const name of ["99_list_map", "99_arena_maps", "99_arena_virtual"]) {
            const source = fs.readFileSync(path.join(fixtures, name + ".k"), "utf8");
            await run(source, "");
            cases.push("WASM runs " + name);
        }
        for (const spawn of ["thread", "task"]) {
            await run(`fun compute(n: int) -> int = n + 1

fun main() {
    count := mutex[int](1)
    lock *count {
        count += 2
        assert(count == 3)
    }
    sum := 0
    parallel for i in 0..16 {
        sum += i
    }
    assert(sum == 120)
    job := ${spawn} compute(8)
    assert(job.wait() == 9)
}
`, "");
            cases.push("WASM runs mutex, parallel for and " + spawn);
        }
        for (const [anchor, output] of [
            ["implicit-return", "точка (3, 5)\nуспех: 6\nошибка: число меньше нуля\n"],
            ["typed-failure", "Заняли место 5\nМесто уже занято\nНомер места начинается с 1\n"],
            ["void-success", "доступ закрыт\n"],
            ["short-result-return", ""],
            ["optional-success", ""],
        ]) {
            const sample = /```k run\n([\s\S]*?)\n```/.exec(markdown.slice(markdown.indexOf(`{#${anchor}}`)))[1];
            await run(sample, output);
            cases.push(`WASM runs the ${anchor} return example`);
        }
        await run(
            `import "std:fmt"
struct User { id: int }
fun adult(age: int) -> int or string {
    if age < 18 { return fail "минимальный возраст — 18 лет" }
    return ok age
}
fun register(age: int) -> string or string {
    checked := adult(age)?
    return ok "Регистрация завершена, возраст: {checked}"
}
fun find_user(id: int) -> User? or string {
    if id < 0 { return fail "некорректный id" }
    if id != 42 { return ok none }
    return ok User{id: id}
}
fun main() {
    switch result_value in adult(16) {
    case ok: age := result_value;  fmt.println("Возраст: {age}")
    case fail: reason := result_value;  fmt.println("Отказ: {reason}")
    }
    fmt.println(register(16) or "Регистрация недоступна")
    switch result_value_1 in find_user(42) {
    case ok:
        found := result_value_1
        if user := found { fmt.println("Найден пользователь: {user.id}") }
        else { fmt.println("Пользователь не найден") }
    case fail: reason := result_value_1;  fmt.println("Ошибка поиска: {reason}")
    }
}
`,
            "Отказ: минимальный возраст — 18 лет\nРегистрация недоступна\nНайден пользователь: 42\n",
        );
        cases.push("tagged results, propagation, fallback and optional success");
        await run(
            `import "std:fmt"
fun next_at(values: &list[int], index: int) -> int? {
    n := values.get(index)?
    return n + 1
}
fun main() {
    values: list[int] = {10, 20}
    fmt.println("{next_at(&values, 0) or -1} {next_at(&values, 5) or -1}")
}
`,
            "11 -1\n",
        );
        cases.push("WASM optional question propagates none");
        await run(
            `import "std:binary"
import "std:crypto"
import "std:glob"
import "std:heap"
import "std:strings"
import "std:url"
import "std:fmt"
fun earlier(a, b: &int) -> bool { return a < b }
fun main() -> void or string {
    packet: string
    binary.write_u32_le(*packet, 0x12345678)
    binary.write_f32_be(*packet, 1.5)
    assert(binary.read_u32_le(&packet, 0)? == 0x12345678)
    assert(binary.read_f32_be(&packet, 4)? == 1.5)
    assert(crypto.unbase64url(crypto.base64url(&packet))? == packet)
    state := crypto.sha256_new()
    crypto.sha256_update(*state, "a")
    crypto.sha256_update(*state, "bc")
    assert(crypto.hex(crypto.sha256_sum(state)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    text := url.decode_percent(url.encode_component("карта 1"))?
    assert(text == "карта 1" && strings.valid_utf8(&text))
    assert(glob.match("assets/**/*.png", "assets/terrain/grass.png"))
    queue: list[int] = {3, 1, 2}
    heap.build(*queue, earlier)
    heap.push(*queue, 0, earlier)
    assert(heap.is_valid(&queue, earlier))
    assert((heap.pop(*queue, earlier) or -1) == 0)
    fmt.println("Kontur std wasm")
    return ok()
}
`,
            "Kontur std wasm\n",
        );
        cases.push("WASM binary, URL, glob, heap, UTF-8 and streaming SHA-256");
        await run(
            `import "std:os"
import "std:process"
import "std:fmt"
fun main() -> void or string {
    path := "/work/std-stream.bin"
    os.write_file(path, "abc")?
    file := os.open(path)?
    assert(os.read(*file, 1)? == "a")
    switch result_value in os.seek(*file, 0) {
    case ok: position := result_value;  assert(false)
    case fail: reason := result_value;  assert(reason.len > 0)
    }
    os.close(*file)?
    switch reason in os.write_atomic(path, "new", durable: true) {
    case ok: assert(false)
    case fail: assert(reason.len > 0)
    }
    switch reason in os.write_atomic(path, "new") {
    case ok: assert(false)
    case fail: assert(reason.len > 0)
    }
    assert(os.read_file(path, limit: 3)? == "abc")
    command: list[string] = {"unavailable-child"}
    switch result_value_1 in process.start(&command) {
    case ok: handle := result_value_1;  process.close(handle); assert(false)
    case fail: reason := result_value_1;  assert(reason.len > 0)
    }
    fmt.println("Kontur WASI platform contracts")
    return ok
}
`,
            "Kontur WASI platform contracts\n",
        );
        cases.push("WASM file streaming and explicit unsupported seek, atomic and process contracts");
        await run(
            "import \"std:fmt\"\ncalls: int = 0\nstruct Item { value: int }\nfun clone(src: &Item) -> Item { calls += 1; return {value: src.value + 1} }\nfun main() { a := Item{value: 7}; b := a.clone(); c := clone(a); fmt.println(\"{calls} {b.value} {c.value}\") }\n",
            "1 7 8\n",
        );
        cases.push("standard clone and ordinary clone remain separate");
        result = await check(
            "struct Resource { id: int }\n@drop fun close(r: *Resource) {}\nfun clone(r: &Resource) -> Resource { return {id: r.id} }\nfun main() { values: list[Resource] = {{id: 7}}; _ = values.clone() }\n",
        );
        assert.notEqual(result.code, 0);
        assert(JSON.parse(result.out).diagnostics.some((item) => item.msg.includes("@drop")));
        cases.push("ordinary clone does not enable implicit resource duplication");
        await run(
            "import \"std:fmt\"\nfun value() -> list[int] { return {49} }\nfun main() { h := task value(); ready := h.ready(); result := h.wait(); fmt.println(\"{ready} {result[0]}\") }\n",
            "true 49\n",
        );
        cases.push("single-thread task ready/wait");
        await run(
            'import "std:fmt"\nfun main() { frame: arena = {}\nfor i in 0..3 { frame.reset(); label: string in frame = "frame {i}"; fmt.println(label) } }\n',
            "frame 0\nframe 1\nframe 2\n",
        );
        cases.push("arena string reset/execution");
        await run('import "std:http"\nfun main() {}\n', "", /Emscripten browser runtime/);
        cases.push("WASI browser network transport requirement is explicit");
        for (const [i, directory] of exportsToCheck.entries()) {
            const loader = fs.readFileSync(path.join(directory, "kontur-web.js"), "utf8");
            assert(!loader.includes("// kontur:xz-wasm "), "export kept the build-only XZ decoder metadata");
            const external = /var KONTUR_WEB_FILE = "/.test(loader);
            const mode = (/var KONTUR_WEB_XZ = "/.test(loader) ? "xz" : "gzip") +
                (external ? " split" : " single");
            async function openExport() {
                downloads = 0;
                await page.goto(base + "/empty.html");
                await page.addScriptTag({ url: base + "/export/" + i + "/kontur-web.js" });
                assert.equal(await page.evaluate(() => window.KonturWeb?.available), true);
                assert.equal(downloads, 0, "binary fetched before the first request");
            }
            await openExport();
            if (external) {
                truncate = true;
                try {
                    await assert.rejects(check(hello), /архив|неполный|archive|compressed|stream|data/i);
                } finally {
                    truncate = false;
                }
                assert.equal(downloads, 1);
            }
            result = await check(hello);
            assert.equal(result.code, 0, mode + " " + result.err);
            await run(hello, "Kontur wasm: 42\n");
            assert.equal(downloads, external ? 2 : 0, mode + " fetched the archive again");
            cases.push(mode + " export, lazy load and reuse" + (external ? ", truncated transfer retry" : ""));
        }
        await page.goto(base + "/index.html");
        const editor = page.locator(".ex textarea.ed").first();
        await editor.fill('fun main() {\n    value: int = "bad"\n}\n');
        await page.waitForFunction(() =>
            document.querySelector(".ex .ed-line.error .inline-diagnostic"),
        );
        cases.push("HTML inline error from WASM worker");
        await editor.fill(hello);
        await page.waitForFunction(() => {
            const editor = document.querySelector(".ex textarea.ed");
            return (
                editor.dataset.checkedRevision === editor.dataset.revision &&
                !document.querySelector(".ex .ed-line.error")
            );
        });
        cases.push("HTML inline error recovery");
        await page.goto(base + "/index.html#task-example");
        assert.equal(await page.locator("html").getAttribute("lang"), "en");
        const switcher = page.locator(".book-languages a:visible");
        await switcher.click();
        await page.waitForURL(base + "/ru.html#task-example");
        assert.equal(await page.locator("html").getAttribute("lang"), "ru");
        await page.goto(base + "/index.html#web-maze");
        await page.waitForURL(base + "/ru.html#web-maze");
        cases.push("Book language follows the selected chapter and persists on the default route");
        const maze = page.locator("#section-web-maze .ex");
        const play = maze.getByRole("button", { name: "запустить", exact: true });
        const screen = maze.locator(".playfield");
        await play.click();
        await page.waitForFunction(() => {
            const screen = document.querySelector("#section-web-maze .playfield");
            return screen && screen === document.activeElement && screen.textContent.includes("Клетка 1, 1 · шаги 0");
        });
        await page.keyboard.press("w");
        await page.waitForFunction(() =>
            document.querySelector("#section-web-maze .playfield").textContent.includes("Клетка 2, 1 · шаги 1"),
        );
        await maze.getByRole("button", { name: "W", exact: true }).click();
        await page.waitForFunction(() =>
            document.querySelector("#section-web-maze .playfield").textContent.includes("Клетка 3, 1 · шаги 2"),
        );
        assert.equal(await screen.evaluate((node) => node === document.activeElement), true);
        await page.keyboard.press("Escape");
        await play.waitFor({ state: "visible" });
        assert.equal(await maze.getByRole("button", { name: "W", exact: true }).count(), 0);
        await play.click();
        await page.waitForFunction(() =>
            document.querySelector("#section-web-maze .playfield")?.textContent.includes("Клетка 1, 1 · шаги 0"),
        );
        await page.keyboard.press("Escape");
        await play.waitFor({ state: "visible" });
        cases.push("HTML maze keyboard, touch buttons, shared state and fresh restart");
        assert.deepEqual(errors, []);
        console.log(
            JSON.stringify({ passed: cases.length, cases, browserErrors: errors }, null, 2),
        );
    } finally {
        await browser.close();
    }
})()
    .catch((error) => {
        console.error(error);
        process.exitCode = 1;
    })
    .finally(() => server.close());
