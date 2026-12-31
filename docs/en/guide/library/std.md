## Standard library

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#std) · [All chapters](../../doc.md)

The compiler provides `fmt`, `temp`, `thread`, `json`, `embed` and `reflect` directly. The [standard packages](https://github.com/aamorous/Kontur/tree/main/source/std) are also embedded in `kontur.c`. Kontur implements most of the file APIs, binary formats, SHA-256, URL handling, glob patterns and queues. The C runtime supplies OS access and low-level primitives. These packages need no C++ compiler. Only the features you use are included in your program. See the [API contracts](https://aamorous.github.io/Kontur/en/stdlib/README.html).

| Package | Contents |
|---|---|
| `std:fmt` | `print` and `println` with `{x}` in a string |
| `std:math` | `sqrt sin cos atan2 pow exp log floor ceil round`, `min max abs clamp lerp smoothstep`, vector and matrix operations with `f32` and `f64` |
| `std:strings` | `index contains starts ends count`, zero-copy `trim`, `split fields lines join replace repeat to_upper to_lower`, `parse_int parse_float compare_ru valid_utf8` |
| `std:sort` | `asc desc by reverse is_sorted search swap` |
| `std:heap` | `build push pop is_valid` for a priority queue backed by `list[T]` |
| `std:binary` | Little- and big-endian number I/O with `_le` and `_be`. Structures and collections via `encode decode encode_compact decode_compact` |
| `std:url` | `parse compose query_parse query_encode encode_component encode_path decode_percent` for URLs and relative references |
| `std:csv` | `parse encode` for CSV and TSV with quoting, multiline fields and resource limits |
| `std:args` | `option positional parse usage` with Bool, String, Int and repeatable arguments |
| `std:datetime` | `parse_rfc3339 parse_iso8601`, Gregorian dates, formatting, UTC offsets and Unix time |
| `std:tar` | `read write extract safe_name` for bounded in-memory USTAR and v7 archives |
| `std:xml` | `parse write` and tree editing for UTF-8 XML 1.0 with source spelling preserved |
| `std:cbor` | `Value`, `encode decode` and deterministic mode per RFC 8949 |
| `std:jsonstream` | `create feed next finish` for bounded incremental SAX-style JSON parsing |
| `std:markdown` | `render inline` for converting a subset of Markdown to escaped HTML |
| `std:glob` | `match match_segment` with `* ? [a-z]` and the separate `**` segment |
| `std:rand` | `range float chance shuffle seed` and a local PCG32 generator via `rand.make(seed)` |
| `std:time` | `now since sleep unix` |
| `std:os` | Owned `File` handles, `open read write seek flush close`, `read_file(limit: 0) write_file append_file write_atomic copy_file rename`, `remove exists is_dir env exit run run_list list_dir make_dir path_join path_base path_dir path_ext` |
| `std:process` | Typed process `Handle` and `start poll wait signal close` without a shell |
| `std:json` | `encode pretty decode` and `Raw` for deferred parsing of fragments |
| `std:regex` | `compile`, `r.find find_all has full replace split` and `escape` for linear-time matching |
| `std:xz` | Bounded `decode`, CRC32, CRC64 and BCJ |
| `std:zip` | `deflate inflate gzip gunzip zlib unzlib`, archive operations `read read_tree write` and `crc32` |
| `std:crypto` | `sha256 sha256_new sha256_update sha256_sum sha256_file`, `sha1 md5 hmac_sha256 pbkdf2_sha256`, `base64 unbase64 base64url unbase64url hex unhex random` |
| `std:net` | `dial listen udp` for TCP, TLS and UDP, including nonblocking I/O |
| `std:db` | Typed tables, transactions, indexes, queries and binary file storage |
| `std:rpc` | `dial listen port accept is_open close`, typed `send recv`, `request receive decode reply reject`, raw `request_bytes payload reply_bytes` and in-process `local` |
| `std:http`, `std:ws` | HTTP and WebSocket clients on desktop, mobile and web. Servers on POSIX |
| `std:embed` | `embed.file("data.bin")` embeds bytes. `embed.program(project, paint)` links Kontur shaders. `embed.shader("shaders/sprite.k", name: "paint", target: "wgsl")` compiles one stage. See [shader tools and limitations](https://aamorous.github.io/Kontur/en/graphics/SHADERS.html) |
| `std:reflect` | Compile-time `fields[T]()`, `name[T]()`, `size[T]()` and `align[T]()` |
| `std:thread`, `std:temp`, `std:build` | Threads, per-frame temporary storage and target information |

### Binary data, URLs and patterns

`binary` measures offsets in bytes and checks bounds before reading. Writes append bytes to a string, including zero and values above 127. The URL encoder preserves `/` only in `encode_path`. The decoder `decode_percent` leaves paths unchanged and converts `+` to a space only with `plus_as_space: true`. For text, validate the result with `strings.valid_utf8`.

```k run
import "std:binary"
import "std:crypto"
import "std:glob"
import "std:url"
import "std:strings"
import "std:fmt"

fun main() -> void or string {
    packet: string
    binary.write_u32_le(*packet, 0x12345678)
    binary.write_u16_be(*packet, 0xcafe)
    assert(binary.read_u32_le(&packet, 0)? == 0x12345678)
    assert(binary.read_u16_be(&packet, 4)? == 0xcafe)
    token := crypto.base64url(&packet)
    assert(crypto.unbase64url(&token)? == packet)
    encoded := url.encode_component("map 1")
    decoded := url.decode_percent(&encoded)?
    assert(decoded == "map 1" && strings.valid_utf8(&decoded))
    assert(glob.match("assets/**/*.png", "assets/terrain/grass.png"))
    fmt.println("{crypto.hex(&packet)} {token}")
    return ok
}
```

### CSV and TSV

`csv.parse` returns `list[list[string]] or string` and `csv.encode` returns `string or string`. The separator is one byte. For TSV, pass `separator: '\t'`. Quote fields containing separators or line breaks and double an internal quote as `""`. The reader accepts CRLF, LF and CR. The writer uses CRLF. Both preserve bytes, spaces and NUL. They infer neither headers nor field types.

Empty input gives no records. A blank record has no fields, while `""` is a record with one empty field. A final newline adds no record. Misplaced or unclosed quotes and text after a closing quote cause an error.

The defaults are 16 MiB each for input and output, 100,000 rows, 1,000,000 cells total and 1 MiB per cell. To change the limits, supply positive values for `max_input`, `max_output`, `max_rows`, `max_cells` and `max_cell`.

```k run
import "std:csv"
import "std:fmt"

fun main() -> void or string {
    table := csv.parse("name\tnote\r\nAda\t\"line 1\nline 2\"\r\n", separator: '\t')?
    assert(table[1][1] == "line 1\nline 2")
    text := csv.encode(&table)?
    assert(csv.parse(&text)? == table)
    fmt.print(text)
    return ok
}
```

### Command-line argument schemas

Pass arguments without the executable name to `args.parse(argv, specs)`. In the schema, use `option` for a long option and `positional` for a positional argument. Choose `Kind.Bool`, `Kind.String` or `Kind.Int`. Supported forms include `--name=value`, `--name value` and `--` to end option parsing. A boolean uses `--flag` or `--flag=true/false` and leaves the next argument alone. Use `=` for a value beginning with `--`. A negative positional integer is accepted before `--`.

Set `repeated: true` to accept several occurrences. Unknown names, missing required values, invalid types, integer overflow and NUL cause errors. Positional arguments cannot be boolean. Put required ones before optional ones and a repeatable one last.

`get_bool`, `get_int` and `get_string` return the first value or `none`. `get_all` returns every string value in order. `usage` builds help text from the same schema. Defaults allow 4,096 arguments, 1 MiB of argument data and 256 schema entries. The parser neither runs a shell nor expands variables.

```k run
import "std:args"
import "std:fmt"

fun main() -> void or string {
    specs: list[args.Spec] = {
        args.option("verbose", args.Kind.Bool),
        args.option("jobs", args.Kind.Int),
        args.option("include", repeated: true),
        args.positional("file")
    }
    argv: list[string] = {"--jobs=4", "--include=a", "--include=b", "input.csv"}
    parsed := args.parse(&argv, &specs)?
    jobs := args.get_int(&parsed, "jobs") or 1
    assert(args.get_all(&parsed, "include") == list[string]{"a", "b"})
    fmt.println("{jobs} jobs, {args.get_string(&parsed, "file") or ""}")
    return ok
}
```

### RFC 3339, ISO 8601 and UTC

`datetime.DateTime` holds a Gregorian date and time in years `0001..9999`, nanoseconds and a fixed offset in minutes. `parse_rfc3339` requires seconds and either `Z/z` or `±HH:MM`. Separate date and time with `T/t` and use 1–9 digits for fractional seconds. `parse_iso8601` also accepts a date alone, a space instead of `T`, `HH:MM`, a decimal comma and offsets of the form `±HH` or `±HHMM`. Both reject invalid dates, extra fractional digits, `24:00`, leap seconds, week and ordinal dates, and named time zones.

Use `has_offset` to detect local times with no offset. They cannot be converted to Unix time or RFC 3339. The flag `offset_unknown` preserves RFC 3339 `-00:00`, meaning the UTC time is known but the local offset is unknown. Conversion treats it as UTC.

`unix_seconds` returns whole seconds. Nanoseconds stay in a separate field. Times before the epoch round down, so half a second before 1970-01-01 gives `-1` and `500000000`. Pass `nanosecond` and `offset_minutes` explicitly to `from_unix`. It makes no assumptions about the local time zone or daylight saving.

```k run
import "std:datetime"
import "std:fmt"

fun main() -> void or string {
    stamp := datetime.parse_rfc3339("2024-02-29T23:00:00.125+02:00")?
    seconds := datetime.unix_seconds(stamp)?
    utc := datetime.from_unix(seconds, nanosecond: stamp.nanosecond)?
    assert(datetime.leap_year(stamp.year))
    fmt.println(datetime.format_rfc3339(utc)?)
    return ok
}
```

### URLs and query strings

`url.parse` turns an absolute URL or relative reference into a `Url`. `compose` reconstructs the validated parts. The scheme, user info, host, port, path, query and fragment keep their original encoded bytes. Use `has_authority`, `has_userinfo`, `has_port`, `has_query` and `has_fragment` to distinguish missing components from empty ones. IPv6 hosts are stored without brackets and with `ipv6: true`.

The parser validates percent escapes and IPv6 addresses. A nonempty port must be decimal and in `0..65535`. A raw space, control byte or backslash causes an error. The package does not implement IPv6 zones, IPvFuture, IDNA, resolution of relative references or normalization. The caller must choose allowed schemes and validate decoded paths. Input and output default to a 1 MiB limit each.

`query_parse` returns an ordered list of `Pair{key, value, has_equals}`. It keeps duplicates and empty keys, distinguishes `a` from `a=` and splits on `&`. Pass raw values to `query_encode` because it applies escaping itself. A plus sign is literal unless you set `form: true`. Empty input gives an empty list. Decoded bytes may include NUL or invalid text. Use `strings.valid_utf8` to check them.

```k run
import "std:url"
import "std:fmt"

fun main() -> void or string {
    address := url.parse("https://user:pass@[::1]:443/a%20b?q=a+b&q=two#top")?
    pairs := url.query_parse(address.query, form: true)?
    assert(pairs[0].value == "a b" && pairs[1].key == "q")
    pairs.push({key: "page", value: "2", has_equals: true})
    address.query = url.query_encode(&pairs, form: true)?
    fmt.println(url.compose(&address)?)
    return ok
}
```

### TAR archives in memory

`tar.read` validates uncompressed USTAR and v7 archives. `write` produces deterministic USTAR and `extract` returns the exact bytes of the selected entry. Set `mode`, `uid`, `gid` and `mtime` explicitly or leave them at zero. An `Archive` owns the source bytes and a list of `Entry` values. Extracting an entry creates no files on disk.

Names must be portable relative paths. The reader checks headers, checksums, octal fields, ranges, zero padding and both end blocks. Links, devices, sparse files, GNU/PAX extensions and base-256 numbers are unsupported.

Adjust `limits := tar.default_limits()` before calling `read` or `write`. Defaults allow 64 MiB for the archive and total data, 16 MiB per entry, 4,096 entries and 255 bytes per name. `safe_name` cannot inspect the destination tree. Choose a trusted directory and avoid following filesystem links when writing. See the [TAR contract](https://aamorous.github.io/Kontur/en/stdlib/TAR.html).

```k run
import "std:tar"
import "std:fmt"

fun main() -> void or string {
    files: list[tar.File] = {
        {
            name: "assets/", is_dir: true, mode: 493
        },
        {
            name: "assets/data.bin", data: "A\0B", mode: 420
        }
    }
    bytes := tar.write(&files)?
    archive := tar.read(&bytes)?
    payload := tar.extract(&archive, 1)?
    assert(payload == "A\0B")
    fmt.println("{archive.entries[1].name}: {payload.len} bytes")
    return ok
}
```

### Editing XML while preserving its original spelling

`xml.parse` reads a single UTF-8 XML 1.0 document. A `Doc` stores integer node indexes, a `root`, child links and attributes. `write` preserves untouched whitespace, the BOM, attribute quotes and order, entity spelling, paired empty tags, comments, CDATA and processing instructions. `attr` and `node_text` return decoded values with XML line endings normalized.

Edit with `set_attr`, `set_text` and `append_element` so the library can update its cached source text.

The parser accepts predefined and numeric references. It rejects DTDs, custom or external entities, XML 1.1 and other encodings. Colons and `xmlns` are literal. The parser does not resolve namespace URIs or check prefix bindings. Default parsing limits are 64 MiB for input and decoded text, 2 million nodes and attributes, a depth of 256 and 1 million references. The application is responsible for checking subsequent edits. See the [XML API](https://aamorous.github.io/Kontur/en/stdlib/XML.html).

```k run
import "std:xml"
import "std:fmt"

fun main() -> void or string {
    source := "<root title='A &amp; B'><!--keep--><item>old</item></root>"
    doc := xml.parse(source)?
    assert(xml.write(&doc) == source)
    assert(xml.attr(&doc, doc.root, "title") == "A & B")
    item := xml.child(&doc, doc.root, "item")
    xml.set_text(*doc, item, "one < two")
    xml.set_attr(*doc, doc.root, "title", "ready")
    fmt.println(xml.write(&doc))
    return ok
}
```

### CBOR with full-width integers

`cbor.Value` has variants `Unsigned`, `Negative`, `Bytes`, `Text`, `Array`, `Map`, `Bool`, `Null` and `Float`. Text must be valid UTF-8. Byte strings can contain arbitrary data. `Unsigned.value` is a `u64`. The `Negative` variant represents `-1-value`, preserving the full CBOR integer range. Use `integer` and `as_integer` for values that fit an `int`. A map holds a list of `Entry{key, value}` pairs. Ordinary mode allows arbitrary keys, preserves order and retains duplicates.

`encode` and `decode` expect a single complete value with definite lengths. Tags, indefinite lengths, undefined and other simple values are unsupported. Set `canonical: true` for RFC 8949 core deterministic encoding. This uses the shortest encodings for numbers, one NaN representation, bytewise ordering of encoded keys and unique keys. The decoder enforces these rules too. Float widths and NaN payloads are lost. Default limits are 128 levels, 1,048,576 values including containers and keys, and 16 MiB each for input and output.

```k run
import "std:cbor"
import "std:crypto"
import "std:fmt"

fun main() -> void or string {
    value: cbor.Value = cbor.Array{items: {
        cbor.integer(-7), cbor.Text{value: "hello"}, cbor.Bytes{value: "A\0B"}
    }}
    wire := cbor.encode(&value, canonical: true)?
    back := cbor.decode(&wire, canonical: true)?
    assert(cbor.encode(&back, canonical: true)? == wire)
    fmt.println(crypto.hex(&wire))
    return ok
}
```

### Streaming JSON

`jsonstream` emits SAX-style events as data arrives. After `feed`, call `next` until `Kind.NeedInput`. After the last chunk, call `finish` and continue to `Kind.End`. Only `End` confirms that the input contained exactly one complete value with no trailing data. Do not supply a new chunk while the previous one has unread bytes, or after `finish`. A parse error persists across calls.

`Event.kind` identifies the start or end of an object or array, a key, a string, a number, a boolean, null, `NeedInput` or `End`. The `text` field holds the decoded key or string, or the exact text of a number without floating-point conversion. A boolean uses `boolean`. The reader validates UTF-8, escapes and surrogate pairs even across chunks.

Default limits are a depth of 128, 1 MiB per token and 64 KiB per chunk. Change them with `create`. Use `depth` to inspect nesting. `buffered_bytes` counts unread bytes in the current chunk plus bytes in the current token. The reader can reuse the chunk buffer on the next `feed`.

```k run
import "std:jsonstream"
import "std:fmt"

fun main() -> void or string {
    reader := jsonstream.create()?
    chunks: list[string] = {"[12345678901234567890,", "\"\\uD83E\\uDD94\"]"}
    for chunk in &chunks {
        jsonstream.feed(*reader, chunk)?
        for {
            event := jsonstream.next(*reader)?
            if event.kind == jsonstream.Kind.NeedInput {
                break
            }
            if event.kind == jsonstream.Kind.Number || event.kind == jsonstream.Kind.String {
                fmt.println(event.text)
            }
        }
    }
    jsonstream.finish(*reader)?
    assert((jsonstream.next(*reader)?).kind == jsonstream.Kind.End)
    return ok
}
```

For a file, replace the list of chunks with repeated calls to `os.read(*file, 65536)?` until the result is empty. The chunk, token and stack limits bound memory usage independently of the document size. To validate the document, read through `End` even if you already found the field you need.

### Markdown to HTML

`markdown.render` creates block HTML and `inline` returns HTML without a wrapper. The supported CommonMark subset includes ATX and setext headings, paragraphs, breaks, fenced and indented code, inline code, emphasis, strong text, nested lists, quotations, horizontal rules, and inline links and images with optional titles. It omits reference links, entities, autolinks, GFM tables and the full delimiter algorithm.

Raw HTML is escaped. Entities remain literal text. Destinations may be relative or use HTTP or HTTPS. Links may also use `mailto`. For other schemes, ASCII spaces or ASCII control characters, only the label survives. Input must be UTF-8. NUL becomes U+FFFD. Defaults are 16 MiB of input, 64 MiB of output and a depth of 64. Adjust them with `max_input`, `max_output` and `max_depth`.

```k run
import "std:markdown"
import "std:fmt"

fun main() -> void or string {
    assert(markdown.inline("<tag>")? == "&lt;tag&gt;")
    assert(markdown.inline("[blocked](javascript:alert)")? == "blocked")
    html := markdown.render("# Title\n\n**bold** [site](https://example.com)")?
    fmt.print(html)
    return ok
}
```

### Priority queues

`heap` rearranges elements of an ordinary list. Use `a < b` for a min-heap and `a > b` for a max-heap. `build` takes O(n). `push` and `pop` take O(log n), excluding list growth. Rebuild after changing elements directly. Equal elements can change order.

```k run
import "std:heap"
import "std:fmt"

fun earlier(a, b: &int) -> bool {
    return a < b
}

fun main() {
    queue: list[int] = {4, 1, 3}
    heap.build(*queue, earlier)
    heap.push(*queue, 2, earlier)
    assert(heap.is_valid(&queue, earlier))
    for {
        value := heap.pop(*queue, earlier) or break
        fmt.println(value)
    }
}
```

### Files and incremental SHA-256

An `os.File` owns an open file and closes it at scope exit. Reads and writes take `*File`. Call `close` explicitly to check for errors from buffered writes. By default, `read` reads up to 64 KiB and returns an empty string at EOF. `read_file` enforces a positive `limit` during the read. Use `limit: 0` for no limit.

`write_atomic` and `copy_file` create a temporary file in the destination directory and then replace the target. On Windows, `write_atomic(durable: true)` uses `MoveFileExW(MOVEFILE_WRITE_THROUGH)` and waits for the rename to reach disk. The web version rejects that option before replacing anything. On POSIX, a directory sync error after the replacement means the new bytes are visible but durability remains unconfirmed.

In Kontur Web with XCC and WASI, `seek` and exclusive creation of a temporary file return explicit errors.

`crypto.sha256_sum` returns 32 bytes. You can still call `sha256_update` afterward. Copying the state lets two hashes share a common prefix. `sha256_file` reads a file in chunks.

A native filesystem with exclusive file creation for atomic writes.

```k run native requires=A native filesystem with exclusive file creation for atomic writes.
import "std:os"
import "std:crypto"
import "std:fmt"

fun main() -> void or string {
    source := "std-demo-source.bin"
    target := "std-demo-copy.bin"
    defer {
        _ = os.remove(source)
        _ = os.remove(target)
    }
    os.write_atomic(source, "abc")?
    os.copy_file(source, target, limit: 1024)?
    file := os.open(target)?
    first := os.read(*file, 1)?
    assert(first == "a")
    _ = os.seek(*file, 0)?
    text := os.read(*file, 1024)?
    os.close(*file)?
    assert(os.read_file(target, limit: 1024)? == text)
    state := crypto.sha256_new()
    crypto.sha256_update(*state, &first)
    crypto.sha256_update(*state, "bc")
    digest := crypto.sha256_sum(state)
    assert(digest == crypto.sha256_file(target)?)
    fmt.println(crypto.hex(&digest))
    return ok
}
```

### Child processes

`process.start(args, cwd: "", log: "", output_limit: 0)` launches a child directly without a shell and returns `Handle or string`. `poll` returns `-1` for a running child, `-2` for an invalid handle or the exit code. `wait(timeout: 0)` waits indefinitely. If a positive timeout expires, it returns `-1` and leaves the child running. `signal` requests termination. Use `force: true` for immediate termination or `checkpoint: true` for a checkpoint signal. On POSIX, signal termination is reported as `128 + signal number`.

Keep the `process.Handle` for as long as you need the child. Dropping the last copy terminates a running child and waits for it. Use `process.wait(child)` to let it finish, or `process.close(child)` to close all copies early. Repeated closes are harmless. Use `process.empty()` for an empty handle. Handles are opaque and cannot be converted to integers. Windows rejects a positive `output_limit`. Browsers cannot start child processes. Use `os.run_list` to wait for completion and capture all of `stdout` and `stderr`.

This example runs another instance of itself as a child process. It demonstrates output capture and a timed wait separately.

Native execution with child processes. Kontur Web cannot start OS processes.

```k run native id=process-self requires=Native execution with child processes. Kontur Web cannot start OS processes.
import "std:fmt"
import "std:os"
import "std:process"
import "std:strings"

fun main(args: list[string]) -> void or string {
    if args.len > 1 && args[1] == "--child-output" {
        fmt.println("ready")
        debug("child message")
        return ok
    }
    if args.len > 1 && args[1] == "--child-quiet" {
        return ok
    }

    switch result_value in os.run_list({args[0].clone(), "--child-output"}) {
    case fail:
        error := result_value
        return fail error.message.clone()
    case ok:
        output := result_value
        assert(output.code == 0 && output.stdout == "ready\n")
        assert(strings.contains(output.stderr, "child message"))
        fmt.println("exit {output.code}, stdout: {strings.trim(output.stdout)}, stderr captured")
    }

    child := process.start({args[0].clone(), "--child-quiet"})?
    status := process.wait(child, timeout: 2)
    if status == -1 {
        return fail "child did not finish within 2 seconds"
    }
    assert(status == 0 && process.poll(child) == 0)
    fmt.println("wait: {status}")
    return ok
}
```

`embed.program(project, paint)` links `@vertex` and `@fragment` functions. For a separate file, use `embed.program("shaders/sprite.k", name: "paint")`. The compiler checks interfaces and constructs an `embed.Program` with static bytes for the applicable `vertex`, `fragment` and `compute` stages. In the engine, `shader.attach(mesh, fragment: paint)?` creates a mesh with a material and `model.draw(mesh)?` queues it for drawing. Run `kontur shader shaders/sprite.k --check` for diagnostics and a list of stages. See [shaders and engine types](https://aamorous.github.io/Kontur/en/graphics/SHADERS.html).

### strings, sort, rand

Use functions from `std:strings` directly on strings. For example, `roster.lines()` calls `strings.lines(roster)`. Other examples are `line.split(";")`, `s.trim()` and `parts[1].parse_int() or 1`. Iterate over characters with `for c in &s`, over a list of lines with `for line in s.lines()` or directly over the original text with `for line in s.each_line()` to avoid building a list.

`strings.parse_int` checks the entire string. It accepts an optional `+` or `-` followed by decimal digits without spaces. The value must fit in `-9223372036854775808` through `9223372036854775807`. An extra digit causing overflow or any trailing letter returns an error.

```k run
import "std:fmt"
import "std:strings"
import "std:sort"
import "std:rand"

fun main() -> void or string {
    line := "  fox, wolf , hedgehog  "
    parts := strings.split(strings.trim(line), ",")
    names: list[string]
    for p in &parts {
        names.push((strings.trim(p)).clone())
    }
    sort.asc(*names)
    fmt.println("{strings.join(&names, " | ")}")
    fmt.println("{strings.to_upper("hedgehog")} {strings.contains(line, "wolf")} {strings.count(line, ",")}")
    n := strings.parse_int("42")?   // propagate the error from int or string
    r := rand.make(7)                        // the same seed gives the same sequence
    a := rand.range(*r, 1, 7)
    b := rand.range(*r, 1, 7)
    fmt.println("{n + 1} {a >= 1 && a < 7} {b >= 1 && b < 7}")

    return ok
}
```

### Files and JSON

```k run
import "std:fmt"
import "std:os"
import "std:json"

enum Kind {
    Melee
    Ranged
}

struct Save {
    level: int
    hero: string
    kind: Kind
    items: list[string]
    best: f64?
    secret: string `json:"-"`
}

fun main() -> void or string {
    s: Save = {level: 3, hero: "Anna", kind: Kind.Ranged}
    s.items.push("bow")
    text := json.encode(s)
    fmt.println("{text}")
    os.write_file("save.json", &text)?
    data := os.read_file("save.json")?
    back: Save
    json.decode(data, *back)?
    fmt.println("{back.hero} {back.level} {back.kind} {back.items.len}")
    switch reason in json.decode("{{\"level\": \"three\"}}", *back) {
    case ok:
        fmt.println("unexpected success")
    case fail:
        fmt.println(reason)
    }

    return ok
}
```

- Enums use their names and an absent `T?` becomes `null`. Write field tags in backticks as in Go, for example `` `json:"name,omitempty"` `` or `` `json:"-"` ``.
- The compiler rejects unsupported JSON types such as `pool` and `map[int, V]`.
- The parser accepts `0`, `-12`, `1.5` and `1e+2`. It rejects `+1`, `01`, `1.`, `1e` and `1e+`. The same checks apply to unknown fields and `json.Raw`.

```k run
import "std:fmt"
import "std:json"

struct Item {
    id: int
}

fun main() {
    item: Item
    switch reason in json.decode("{{\"ignored\":1e,\"id\":42}}", *item) {
    case ok:
        fmt.println("unexpected success")
    case fail:
        fmt.println("invalid JSON rejected")
    }
}
```

If `json.decode` fails, it may have already changed some fields. For an all-or-nothing settings update, decode into a copy and assign it back only on success. Fields missing from the input keep their previous values.

```k run
import (
    "std:fmt"
    "std:json"
)

struct Settings {
    size: int
    name: string
}

fun update(text: &string, settings: *Settings) -> void or string {
    candidate := settings.clone()
    json.decode(text, *candidate)?
    settings = candidate
    return ok
}

fun main() -> void or string {
    settings := Settings{size: 1, name: "old"}
    _ = update("{{\"size\":9,\"name\":12}}", *settings)
    assert(settings.size == 1 && settings.name == "old")
    update("{{\"size\":9}}", *settings)?
    fmt.println("{settings.size} {settings.name}")
    return ok
}
// Output:
// 9 old
```

The input to `json.decode` must not borrow the destination's memory. The decoder could free it while still reading. The compiler checks for overlap as it does for an ordinary function taking `string` and `*T`. When the source and destination are the same value, make an explicit copy. A separate input incurs no hidden copy.

```k run
import "std:fmt"
import "std:json"

fun main() -> void or string {
    text := "\"hello\"  ".clone()
    json.decode(text.clone(), *text)?
    fmt.println(text)
    return ok
}
```

A `json.Raw` owns the text of one validated JSON value. This is useful when the type depends on another field. For example, a Tiled map can store data as an array of numbers or a base64 string. Decode the outer structure now, then call `json.decode` on the fragment once you know which type to expect.

```k run
import "std:fmt"
import "std:json"

struct Packet {
    encoding: string
    data: json.Raw
}

fun main() -> void or string {
    packet: Packet
    json.decode("{{\"encoding\":\"csv\",\"data\":[1,2,3]}}", *packet)?
    tiles: list[int]
    json.decode(packet.data.text, *tiles)?
    fmt.println("{packet.encoding} {tiles.len}")
    fmt.println(json.encode(packet))
    return ok
}
```

Because `Raw.text` is an owned string, you can release the source or reset its arena. The encoder inserts the fragment directly as a value. Number spelling, internal whitespace and escape sequences survive even with `pretty`. An empty `json.Raw{}` encodes as `null`.

If you set `.text` manually, provide exactly one JSON value. Invalid fragments cause an encoder panic. For external data use `json.decode(..., *raw)`, which returns an error. Collections of `list[json.Raw]` and `map[string, json.Raw]` allow deferred parsing of individual parts.

**Graceful shutdown with Ctrl+C and `kill`.** The first call to `os.stopping()` installs handlers for SIGINT and SIGTERM. Either signal then makes `os.stopping()` return `true`. Finish the current operation, save data, close connections and exit. A second Ctrl+C exits immediately with code 130. Before the first call, signals retain the ordinary immediate-exit behavior.

**Check only**
A native terminal with Ctrl+C. Pass a save path as the first argument if needed.

```k check native id=graceful-stop requires=A native terminal with Ctrl+C. Pass a save path as the first argument if needed.
import "std:fmt"
import "std:os"
import "std:time"
import "std:build"

struct Game {
    frames: int
}

fun frame(game: *Game) {
    game.frames += 1
    time.sleep(0.02)
}

fun save_game(path: &string, game: &Game) -> void or string {
    os.write_atomic(path, "frames={game.frames}\n")?
    return ok
}

fun main(args: list[string]) -> void or string {
    directory := os.env("TMPDIR") or (os.env("TEMP") or (build.os == "windows" ? "." : "/tmp"))
    path := args.len > 1 ? args[1].clone() : os.path_join(&directory, "kontur-autosave.dat")
    game: Game
    _ = os.stopping()
    fmt.println("Press Ctrl+C to save to {path}")
    for !os.stopping() {
        frame(*game)
    }
    save_game(&path, game)?
    fmt.println("saved")
    return ok
}
```

Waiting channels and tasks keep working. Check for shutdown in `main` or in the task that distributes work.

### regex, zip, crypto

```k run
import "std:fmt"
import "std:regex"
import "std:strings"
import "std:zip"
import "std:crypto"

fun main() -> void or string {
    r := regex.compile("(\\d+)-(\\d+)")?
    if m := regex.find(&r, "code 12-34") {
        fmt.println("{m.groups[1]} and {m.groups[2]}")
    }
    fmt.println("{regex.replace(&r, "1-2, 30-40", "$2-$1")}")
    pairs := "5-6, 70-80".clone()
    for m in regex.each(&r, &pairs) {
        fmt.print("{m.text} ")
    }
    fmt.println("")
    text := strings.repeat("hello, ", 100)
    packed := zip.gzip(&text)
    back := zip.gunzip(&packed, limit: 1024 * 1024)?
    fmt.println("{text.len} → {packed.len} → {back.len}")
    files: list[zip.File] = {{name: "resources.arsc", data: (text).clone()}}
    archive := zip.write(&files, stored: {"resources.arsc"})
    decoded := zip.read(&archive)?
    assert(decoded[0].data == text)
    fmt.println("{crypto.hex(crypto.sha256("abc"))}")

    return ok
}
```

`regex.each(&r, &text)` returns one match at a time. In a `for` loop the compiler creates a `regex.Matches` iterator to track position. If you declare `it: regex.Matches` yourself, call `r.each(text, *it)`. Advancing the position requires exclusive access to the iterator.

`zip.write(files, stored: {"resources.arsc"})` stores the named files uncompressed. Use it for the APK resource table or files read with mmap. Other files are compressed when that makes them smaller.

`zip.inflate`, `zip.gunzip` and `zip.unzlib` take a `limit` in decompressed bytes. Set it explicitly for external data, for example `zip.unzlib(data, limit: 64 * 1024 * 1024)`. The decoder checks the total across all blocks before emitting a literal, copying a stored block or expanding a back-reference. Zero disables the limit and a negative value is an error. Buffer capacity can exceed the result length.

### XZ

`std:xz` decompresses XZ without an external program or liblzma. The compiler includes the decoder in generated C only when the package is imported. The returned `string` owns the decompressed bytes. Set `limit` for output size and `dictionary_limit` for dictionary size. Each defaults to 64 MiB. Invalid streams, exceeded limits and unsupported integrity checks return `fail message` without a partial result. Decoding allocates memory, so do it at load time.

```k run
import "std:xz"
import "std:fmt"

fun main() -> void or string {
    packed := ("\xfd\x37\x7a\x58\x5a\x00\x00\x04\xe6\xd6\xb4\x46\x02\x00\x21\x01").clone()
    packed.push("\x16\x00\x00\x00\x74\x2f\xe5\xa3\x01\x00\x0b\xd0\x9a\xd0\xbe\xd0")
    packed.push("\xbd\xd1\x82\xd1\x83\xd1\x80\x00\x20\x43\xea\x02\x3d\xa0\xa4\x0b")
    packed.push("\x00\x01\x24\x0c\xa6\x18\xd8\xd8\x1f\xb6\xf3\x7d\x01\x00\x00\x00")
    packed.push("\x00\x04\x59\x5a")
    data := xz.decode(&packed, limit: 1024)?
    fmt.println(data)
    return ok
}
```

The decoder supports LZMA2, BCJ, CRC32, CRC64, no checksum, concatenated XZ streams and zero padding in multiples of four bytes. It rejects SHA-256 checks and unknown filters. This package only decodes. The build tool can still use `xz -9e` for compression. The immutable CRC tables allow independent tasks to decode concurrently.

### Networking and background work

TCP connections, listeners and UDP sockets close when their last owner goes out of scope. This also works on `return` and `?`. A copy in a task or an `rpc.Call` keeps the connection alive. Use `rpc.close(conn)` or `net.close(conn)` to close it early for all owners.

Start a request, then poll for its result each frame or wait in a task so that other work can continue.

HTTP and WebSocket clients run on Linux, macOS, Android, iOS, Windows and the web. Windows uses WinHTTP. Browsers use Fetch and WebSocket. Server `listen` works on POSIX. It returns an explicit unsupported-server error on Windows and the web, where raw `std:net` sockets are also unavailable.

On POSIX, a client can write `user: protocol.User = rpc.request(conn, protocol.GetUser{id: 42})?`. The server uses `call := rpc.receive(conn)?`, selects an operation with `switch call.operation`, reads fields with `rpc.decode(call)?` and sends a response via `rpc.reply(call, user)?`. Put field schemas and numeric operation codes in a shared application package. See [framing and client/server setup](https://aamorous.github.io/Kontur/en/reference/NETWORKING.html#rpc-over-tcp).

For independent requests of one kind, use `users: list[protocol.User] = rpc.pipeline(conn, queries)?`. The client sends ordinary frames in sequence and receives replies in order. The server can use `rpc.receive_ready` and `rpc.reply_many`. If a pipeline fails after sending, the connection closes. Some operations may have already run. See [limits and an example](https://aamorous.github.io/Kontur/en/reference/NETWORKING.html#rpc-pipeline).

Use `rpc.local` to test a protocol without sockets. It also works in the browser. Try the [game that records scores in a table](https://aamorous.github.io/Kontur/en.html#game-rpc-db).

Kontur Web checks HTTP and WebSocket examples, but its XCC/WASI runner lacks a network transport. Running such an example reports that it requires the Emscripten browser runtime. Build with `--os web --cc emcc` for a working Fetch and WebSocket transport.

**Check only**
A native HTTP server with network access. Listens locally on port 8080.

```k check native requires=A native HTTP server with network access. Listens locally on port 8080.
import "std:http"
import "std:fmt"

// Call once per frame. Keep the request in the application's state.
fun poll_request(req: *http.Request) {
    if completed := http.done(*req) {
        switch result_value in completed {
        case ok:
            response := result_value
            fmt.println("HTTP {response.status}: {response.body}")
        case fail:
            reason := result_value
            fmt.println("download: {reason}")
        }
    }
    received, total := http.progress(req)
    fmt.println("received {received} of {total}")
}

// You can also wait for the result in a task.
fun download() -> void or string {
    headers: map[string, string]
    headers["Authorization"] = "Bearer example-token"
    headers["X-Trace"] = "load-top"
    req := http.get("https://example.com/top", headers: &headers,
        timeout: 15, max_bytes: 8 * 1024 * 1024)
    r := http.wait(*req)?
    fmt.println("HTTP {r.status}: {r.body}")
    return ok
}

fun stop_request(req: *http.Request) {
    http.cancel(*req)
}

fun main() -> void or string {
    srv := http.listen(":8080")?
    for q in http.poll(*srv) {                      // poll once without waiting
        body := "path {q.path}"
        http.respond(&q, 200, &body)
    }
    return ok
}
```

`http.done(*req)` returns `(Response or string)?`. It yields `none` until completion, then `ok response` or `fail message` exactly once. Use `done` for per-frame polling or `wait` inside a task. After you collect the result, another `wait` reports it was already collected and `done` keeps returning `none`.

`http.wait` returns `Response or string`. A network or parsing failure yields `fail message`. For a valid response, inspect `Response.status` and `Response.body`. HTTP 4xx and 5xx responses still have a valid transport result. Check the status code yourself.

The default response limit is **16 MiB**. The optional parameters for `request`, `get` and `post` are `headers: map[string, string]`, `timeout: f64 = 30`, `max_bytes: int = 16777216` and `credentials: bool = false`. The request body has a separate 256 MiB limit. Native parsing limits all received bytes, including raw headers and framing, to `max_bytes + 128 KiB`.

Call `http.set_limit(*req, bytes)` before polling to set a limit from 0 to 268435456 bytes. Exceeding it returns an error and closes the connection.

`http.set_timeout(*req, seconds)` sets a new deadline **from now**. Use a finite value greater than zero and at most 600 seconds. The initial `timeout` covers the whole request. It expires even if the server is sending a trickle of bytes.

`http.progress(req)` returns bytes received and the expected length, or zero for an unknown length. On POSIX these correspond to the wire body and Content-Length. The first counter updates during `done` and includes chunk framing. Fetch supplies decoded bytes, so the total may be unknown when Content-Encoding is present. Final counters remain available after completion.

`http.cancel(*req)` starts closing the connection immediately. The next `done` or `wait` returns a cancellation error. Repeated cancellation is safe. The request owns its connection and closes it at scope exit, including early returns. For a separate download, create another request with `get`, `post` or `request`.

Use ASCII HTTP tokens for custom header names. Values may include tabs but cannot contain CR, LF, NUL or other control bytes. Two keys that differ only in case are an error. `Authorization` and `X-*` pass through as supplied. A `Content-Type` in the map overrides the argument or default and is sent once.

The transport sets `Host`, `Content-Length`, `Connection`, `Transfer-Encoding`, `Accept-Encoding` and other framing fields. You cannot override them. Fragments after `#` stay out of the request. The query and existing `%XX` escapes survive. Spaces and UTF-8 are encoded byte by byte. Bracketed IPv6 and nonstandard ports are supported. Supply `Authorization` separately because URL user info is unsupported.

Browser restrictions still apply to CORS, preflight, forbidden headers, methods and bodies. Unsupported headers cause errors. With Fetch, `credentials: false` selects same-origin and `true` selects include. Cookie delivery still depends on SameSite and browser settings. Platforms do not share a cookie jar. The browser client explicitly rejects redirects to avoid silent origin changes.

Browser transport allows up to 64 concurrent HTTP requests. A canceled request counts until its asynchronous operation finishes so rapid creation and cancellation cannot queue unlimited work.

The server caps headers at 64 KB and bodies at 64 MB. Incomplete requests time out after 30 seconds with 408. A malformed request such as a negative `Content-Length` gets 400. The client applies percent encoding in paths and rejects line breaks in a method or content type with `fail message`.

### WebSocket

**Check only**
A WebSocket server reachable over the network.

```k check native requires=A WebSocket server reachable over the network.
import "std:ws"
import "std:fmt"

fun update_socket(socket: *ws.Socket) {
    for message in ws.receive(*socket) {
        fmt.println("binary={message.binary}: {message.text.len} bytes")
    }
    if ws.state(*socket) == ws.State.Failed {
        if reason := ws.error(*socket) {
            fmt.println(reason)
        }
    }
}

fun main() {
    socket := ws.connect("wss://example.com/chat", protocols: {"game.v1"},
        message_limit: 1024 * 1024, queued_limit: 4 * 1024 * 1024, timeout: 15)
    defer ws.close(*socket)
    update_socket(*socket)                 // call this every frame in an app
}
```

`ws.connect` starts a connection. `ws.state(*socket)` returns `Connecting`, `Open`, `Closed` or `Failed`. Use `ws.protocol(*socket)` for the negotiated subprotocol. `ws.send(*socket, text)` sends UTF-8. `ws.send_binary(*socket, bytes)` accepts binary strings, including NUL and empty messages.

A send returning `true` has queued the data. When a full queue causes `false`, retry after `ws.buffered(*socket)` decreases. Check the state too. Oversized messages and invalid UTF-8 put the socket in `Failed`. Use `ws.receive(*socket)` to retrieve complete messages, `ws.poll(*socket)` to advance the connection or `ws.wait(*socket)` to wait for a change inside a task.

`message_limit` and `queued_limit` each default to 16 MiB with a maximum of 256 MiB. The handshake `timeout` defaults to 30 seconds and permits up to 600. The message limit counts all fragments. The queue limit covers unread incoming and pending outgoing data. Ping, pong and close frames are handled automatically. Call `ws.close(*socket, code: 1000, reason: "done")` to start closing. An owned `Socket` releases resources on scope exit. Generation numbers keep stale callbacks from affecting a new connection.

A browser can hold up to 32 client sockets, including those still closing. The receive queue also allows at most 256 messages, counting empty ones. Browsers assemble fragments before delivering messages and control their own internal buffers. The transport checks limits on receipt of each complete message and before sending.

The browser WebSocket API allows an outgoing close code of 1000 or 3000 through 4999. Other codes cause a `Failed` state with a diagnostic even when valid in a server's close frame.

On POSIX and Windows, `headers: map[string, string]` supplies handshake fields. The same token, control character and case-insensitive duplicate checks apply. Browser WebSockets **cannot set custom headers**. A nonempty map is an error. Use permitted cookies and `protocols` and check origin and authorization on the server. CORS and WebSocket origin rules do not override cookie policy.

`ws.listen` and `ws.accept` are available only on POSIX. Windows and web builds support client operations but return an error from `listen`.

### Built-in tables and a leaderboard

A table or query keeps its database session alive. When the last owner goes away, Kontur closes the database file and releases its lock. Call `game.close()?` to close all copies early or report a write error to the caller.

`std:db` works with ordinary structures. Each row needs an `id: int` key. A score index updates in the same transaction as the row. When two players have the same score, the smaller `id` ranks higher.

This example keeps the table in memory for one run. A transaction gives the first player a 30-point bonus. The program prints `1 160`. Change `bonus` to 10 and player two wins with `2 150`. In the browser, a database example may take longer to compile than a list example.

```k run id=db-ranking
import (
    "std:db"
    "std:fmt"
)

struct Player {
    id: int
    score: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -> void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    game.players.index(p -> p.score)?
    rows: list[Player] = {{id: 1, score: 130}, {id: 2, score: 150}}
    game.players.insert_all(&rows)?
    bonus := 30
    game.transaction(tx -> {
        tx.players.update(1, p -> p.score += bonus)?
    })?
    leader := game.players.order_by_desc(p -> p.score).first()?
    fmt.println("{leader.id} {leader.score}")
    game.close()?
    return ok
}
```

For disk storage, open the database with `game: Game = db.open("game.db", cache_mb: 16)?`. A read such as `game.players.get(1)?` populates the cache. Use `db.open_config("game.conf")` to load settings from a file.

For a batch of bonuses, `game.players.update_many(ids, p -> p.score += 1)?` applies the function in key order and commits the group once. A repeated key gives that player two bonuses.

Pass `game.clone()` to each task. All handles share one database. Reads of a player, a group of keys or the leaderboard can proceed concurrently. Writes and transactions require exclusive access. For expensive changes, `saved := game.players.try_update(1, p -> p.score += 10)?` computes the change outside the lock. On conflict it returns `false` and leaves that change unsaved. See [conflicts and retries](https://aamorous.github.io/Kontur/en/reference/DATABASE.html#concurrency).

### Beacon, a game with RPC and a player table

Light the beacon in eight moves. Each `+` increases the charge by one, up to three. Fire with `!` to score the square of the charge and reset it. You need at least 12 points to win. Run the example, then replace `+++!+++!` with `+!+!+!+!`. Two powerful shots score 18 points. Four weak shots score 4.

```k run id=game-rpc-db
import (
    "std:db"
    "std:fmt"
    "std:rpc"
)

fun main() -> void or string {
    // Score 12 points in 8 moves. Use + to charge and ! to fire.
    moves := Moves{first: 1, keys: "+++!+++!"}
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    game.players.insert(Player{id: 1})?
    // In the editor, the client and server communicate without sockets.
    hero: Player = rpc
        .local(&moves, m -> play(game, 1, m), max_bytes: 96, max_alloc: 64)?
    fmt.println("Moves {hero.turn} · charge {hero.charge} · score {hero.score}")
    if hero.turn <= 8 && hero.score >= 12 {
        fmt.println("Beacon lit!")
    } else {
        fmt.println("The beacon went dark")
    }
    return ok
}

// The client sends the first turn number and the moves. The server chooses the player.
struct Moves {
    first: int
    keys: string
}

struct Player {
    id, turn, charge, score: int
}

struct Game {
    players: db.Table[Player]
}

fun rpc_code(request: &Moves) -> u8 = 1

fun advance(p: *Player, moves: &Moves) -> void or string {
    if moves.first != p.turn + 1 {
        return fail "Turns out of order"
    }
    if moves.keys.len < 1 || moves.keys.len > 16 {
        return fail "Send between 1 and 16 moves"
    }
    for key in &moves.keys {
        if key == '+' {
            if p.charge < 3 {
                p.charge += 1
            }
        } else if key == '!' {
            p.score += p.charge * p.charge
            p.charge = 0
        } else {
            return fail "Only + and ! are valid"
        }
        p.turn += 1
    }
    return ok
}

fun play(game: &Game, id: int, moves: &Moves) -> Player or string {
    return game.players
        .update_returning(id, p -> advance(*p, moves))
}
```

In the editor, `rpc.local` encodes and decodes a command, calls the handler and passes the reply back in memory. Each run creates a fresh table. The server obtains the player ID from the session. The client supplies the starting turn and 1 to 16 moves. The server computes the score. A repeated or missing turn or an unknown command rejects the entire batch. Try replacing the last character with `?`.

`update_returning` checks and saves the row under one lock. Its result already contains the new player state, saving a read and preventing a concurrent turn from replacing the result. Inside `transaction`, the change commits only when the entire transaction succeeds.

In Kontur Lab, open the Beacon benchmark under Games. Separate client and server tasks use `rpc.request`, `rpc.receive`, `rpc.decode` and `rpc.reply` over TCP on the device. For live play, send each move immediately. For a replay, batch up to 16 known moves and receive one reply for the whole batch.

### Conditions, distinct values and groups

Combine conditions with `&&`, `||`, `!` and parentheses. The query captures the values on the right of comparisons at creation time. Using an index preserves rows matched by the other branch of `||`. The example matches two rows and groups players by `online` status.

```k run id=db-groups
import (
    "std:db"
    "std:fmt"
)

struct Player { id: int; score: int; online: bool }
struct Game { players: db.Table[Player] }

fun main() -> void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    game.players.insert_all({{id: 1, score: 20, online: true}, {id: 2, score: 5}, {id: 3, score: 30, online: true}})?
    count := game.players
        .where(p -> p.online && (p.score >= 10 || p.id == 2))
        .count()?
    states := game.players
        .select(p -> p.online)
        .distinct()
        .all()?
    groups := game.players
        .group_by(p -> p.online)
        .count()?
    fmt.println("{count} {states.len} {groups.len}")
    game.close()?
    return ok
}
```

Filtering, sorting, `offset` and `limit` select rows before `distinct` and grouping. Each `db.Group[V]` has a `key` and a `count`.

The built-in database uses typed tables. SQLite and PostgreSQL are separate systems and are no longer included in the compiler or standard library. See the [database reference](https://aamorous.github.io/Kontur/en/reference/DATABASE.html).
