// Native server tooling. Child commands use argv and scoped environment values;
// secret values stay in the scoped environment, outside argv and builder logs.
package builder

import "std:os"
import "std:process"
import "std:strings"
import "std:time"
import "std:crypto"
import "std:json"
import "std:zip"
import "std:temp"
import ksrv "./server/native.h"

struct ServerConfig {
    enabled: bool
    language, directory, address: string
    go_version: string
    go_sha256: string
    migrate_args, arguments: list[string]
    commands: map[string, list[string]]
}

struct ServerBackend {
    process: process.Handle
    binary, owner, last_request: string
    heartbeat: i64
    environment: map[string, string]
    arguments, cli_arguments: list[string]
}

struct ServerEnvironment {
    key, value: string
    existed: bool
}

struct ServerToolRecord {
    tool, version, platform, arch, archive_sha256, executable_sha256: string
}

struct ServerGoFile {
    filename, sha256: string
}

struct ServerGoRelease {
    version: string
    files: list[ServerGoFile]
}

file server_generation: int

fun server_manifest_keys() -> list[string] {
    return {
        "server.enabled", "server.language", "server.directory", "server.address", "server.go_version", "server.go_sha256", "server.migrate_args", "server.arguments"
    }
}

file fun server_text(values: *map[string, Value], key, fallback: &string) -> string or string {
    if !values.has(key) {
        return ok fallback.clone()
    }
    value := &values[key]
    if value.atom.kind != AtomKind.Text {
        return fail "{key}: expected a string"
    }
    if strings.contains(value.atom.text, "\0") {
        return fail "{key}: NUL is not allowed"
    }
    return ok value.atom.text.clone()
}

file fun server_flag(values: *map[string, Value], key: &string, fallback: bool = false) -> bool or string {
    if !values.has(key) {
        return ok fallback
    }
    if values[key].atom.kind != AtomKind.Boolean {
        return fail "{key}: expected a boolean"
    }
    return ok values[key].atom.boolean
}

file fun server_argv(value: &Value, key: &string) -> list[string] or string {
    if value.atom.kind != AtomKind.Array {
        return fail "{key}: expected an argv array"
    }
    args: list[string]
    for item in &value.items {
        if item.kind != AtomKind.Text || strings.contains(item.text, "\0") {
            return fail "{key}: expected NUL-free strings"
        }
        args.push((item.text).clone())
    }
    return ok args
}

file fun server_relative(path: &string) -> bool {
    if path == "" || strings.starts(path, "/") || strings.starts(path, "\\") || strings.contains(path, ":") || strings.contains(path, "\0") {
        return false
    }
    for byte in &path {
        if byte < 32 || byte == 127 {
            return false
        }
    }
    for part in &strings.split(strings.replace(path, "\\", "/"), "/") {
        if part == ".." || part == "" {
            return false
        }
    }
    return true
}

file fun server_version_text(version: &string) -> bool {
    if version == "" || version.len > 64 {
        return false
    }
    parts := strings.split(version, ".")
    if parts.len < 2 {
        return false
    }
    for part in &parts {
        if part == "" {
            return false
        }
        for byte in &part {
            if byte < '0' || byte > '9' {
                return false
            }
        }
    }
    return true
}

file fun server_hash_text(hash: &string) -> bool {
    if hash.len != 64 {
        return false
    }
    for byte in &hash {
        if !(byte >= '0' && byte <= '9') && !(byte >= 'a' && byte <= 'f') {
            return false
        }
    }
    return true
}

fun server_parse(values: *map[string, Value]) -> ServerConfig or string {
    c: ServerConfig
    c.enabled = server_flag(*values, "server.enabled")?
    c.language = server_text(*values, "server.language", "auto")?
    c.directory = server_text(*values, "server.directory", "server")?
    c.address = server_text(*values, "server.address", "127.0.0.1:8080")?
    c.go_version = server_text(*values, "server.go_version", "1.27.3")?
    c.go_sha256 = server_text(*values, "server.go_sha256", "")?
    if c.language != "auto" && c.language != "kontur" && c.language != "go" {
        return fail "server.language: auto, kontur or go"
    }
    if !server_relative(c.directory) {
        return fail "server directories must stay inside the project"
    }
    for version in &list[string] {
        (c.go_version).clone()
    } {
        if !server_version_text(version) {
            return fail "server tool versions must contain numbers and dots"
        }
    }
    for hash in &list[string] {
        (c.go_sha256).clone()
    } {
        if hash != "" && !server_hash_text(hash) {
            return fail "server tool SHA-256 must be 64 lowercase hex digits"
        }
    }
    if values.has("server.arguments") {
        c.arguments = server_argv(values["server.arguments"], "server.arguments")?
    }
    if values.has("server.migrate_args") {
        c.migrate_args = server_argv(values["server.migrate_args"], "server.migrate_args")?
    }
    else {
        c.migrate_args = {"-migrate"}
    }
    known := server_manifest_keys()
    for key, _ in &values {
        if strings.starts(key, "server.") && !contains_arg(*known, key) {
            return fail "unknown server option: {key}"
        }
        if strings.starts(key, "commands.") {
            name := key[9..]
            if name == "" || strings.contains(name, ".") || strings.contains(name, "/") || strings.contains(name, "\\") {
                return fail "commands: expected one command name"
            }
            args := server_argv(values[key], key)?
            if args.len == 0 || args[0] == "" {
                return fail "{key}: nonempty executable required"
            }
            c.commands[name] = args
        }
    }
    return ok c
}

file fun server_env_key(key: &string) -> bool {
    if key == "" || (key[0] >= '0' && key[0] <= '9') {
        return false
    }
    for byte in &key {
        if !(byte >= 'A' && byte <= 'Z') && !(byte >= 'a' && byte <= 'z') && !(byte >= '0' && byte <= '9') && byte != '_' {
            return false
        }
    }
    return true
}

file fun server_environment_present(key: &string) -> bool {
    unsafe {
        return ksrv.present(temp.cstr(key)) != 0
    }
}

file fun server_set_environment(key: &string, value: &string) -> void or string {
    unsafe {
        if ksrv.setenv(temp.cstr(key), temp.cstr(value)) != 0 {
            return fail "cannot set server environment variable {key}"
        }
    }
    return ok
}

// KEY=VALUE, optionally export; quotes are literal, never shell expansion.
file fun server_dotenv(path: &string) -> map[string, string] or string {
    result: map[string, string]
    if kind(path) == 0 {
        return ok result
    }
    source := read(path)?
    line_number := 0
    for raw in &strings.split(&source, "\n") {
        line_number += 1
        line := strings.trim(raw)
        if line == "" || strings.starts(line, "#") {
            continue
        }
        if strings.starts(line, "export ") {
            line = strings.trim(line[7..])
        }
        equal := strings.index(line, "=") or -1
        if equal < 1 {
            return fail "server/.env:{line_number}: expected KEY=VALUE"
        }
        key := strings.trim(line[0..equal])
        if !server_env_key(key) {
            return fail "server/.env:{line_number}: invalid environment key"
        }
        value: string = (strings.trim(line[equal + 1..])).clone()
        if value.len > 0 && (value[0] == u8(39) || value[0] == u8(34)) {
            quote := value[0]
            end := 1
            for end < value.len && value[end] != quote {
                end += 1
            }
            if end >= value.len {
                return fail "server/.env:{line_number}: unfinished quote"
            }
            tail := strings.trim(value[end + 1..])
            if tail != "" && !strings.starts(tail, "#") {
                return fail "server/.env:{line_number}: text after quoted value"
            }
            value = value[1..end].clone()
        } else {
            comment := strings.index(&value, " #") or -1
            if comment >= 0 {
                value = strings.trim(value[0..comment]).clone()
            }
        }
        if strings.contains(&value, "\0") {
            return fail "server/.env:{line_number}: NUL in value"
        }
        result[key] = value
    }
    return ok result
}

file fun server_environment(c: &ServerConfig) -> map[string, string] or string {
    variables := server_dotenv("{root}/{c.directory}/.env")?
    names: list[string]
    for key, _ in &variables {
        names.push((key).clone())
    }
    for key in &names {
        if server_environment_present(key) {
            variables[key] = env(key)
        }
    }
    if !variables.has("ADDR") && !server_environment_present("ADDR") {
        variables["ADDR"] = (c.address).clone()
    }
    return ok variables
}

file fun server_env_value(values: *map[string, string], key: &string) -> string {
    if server_environment_present(key) {
        return env(key)
    }
    return values.has(key) ? values[key].clone() : ""
}

file fun server_restore_environment(saved: *list[ServerEnvironment]) {
    for previous in &saved {
        if previous.existed {
            _ = server_set_environment(previous.key, previous.value)
        }
        else {
            unsafe {
                _ = ksrv.unsetenv(temp.cstr(previous.key))
            }
        }
    }
}

file fun server_apply_environment(values: *map[string, string]) -> list[ServerEnvironment] or string {
    saved: list[ServerEnvironment]
    for key, value in &values {
        saved.push({key: (key).clone(), value: env(key), existed: server_environment_present(key)})
        switch failure in server_set_environment(key, value) {
        case fail:

            server_restore_environment(*saved)
            return fail failure

        case ok:
        }
    }
    return ok saved
}

file fun server_stop_process(child: &process.Handle) -> void or string {
    if poll(child) != -1 {
        return ok
    }
    signal(child)?
    if wait(child, 5) == -1 {
        signal(child, force: true)?
        if wait(child, 5) == -1 {
            return fail "server process did not stop after forced termination"
        }
    }
    return ok
}

file fun server_run(args: *list[string], directory: &string, log: &string = "") -> void or string {
    previous := process_directory.clone()
    process_directory = (directory).clone()
    defer {
        process_directory = previous.take()
    }
    child := start(*args, log)?
    defer forget(child)
    if log == "" {
        for poll(child) == -1 && !os.stopping() {
            time.sleep(0.01)
        }
        if os.stopping() {
            server_stop_process(child)?
            exit_status = 130
            return fail "interrupted"
        }
        status := poll(child)
        if status != 0 {
            exit_status = status
            return fail "{os.path_base(args[0])}: exit {status}"
        }
        return ok
    }
    status := wait(child, 30)
    if status == -1 {
        server_stop_process(child)?
        return fail "{os.path_base(args[0])}: timed out; see {log}"
    }
    if status != 0 {
        return fail "{os.path_base(args[0])}: exit {status}; see {log}"
    }
    return ok
}

file fun server_capture(args: *list[string], directory, log: &string, timeout: f64 = 15, limit: int = 1048576) -> string or string {
    previous := process_directory.clone()
    process_directory = (directory).clone()
    defer {
        process_directory = previous.take()
    }
    child := start(*args, log, limit)?
    defer forget(child)
    status := wait(child, timeout)
    if status == -1 {
        server_stop_process(child)?
        return fail "{os.path_base(args[0])}: timed out"
    }
    if status != 0 {
        return fail "{os.path_base(args[0])}: exit {status}"
    }
    return read(log)
}

file fun server_version_at_least(current, required: &string) -> bool {
    a := strings.split(current, ".")
    b := strings.split(required, ".")
    for i in 0..max(a.len, b.len) {
        av := i < a.len ? (strings.parse_int(a[i]) or 0) : 0
        bv := i < b.len ? (strings.parse_int(b[i]) or 0) : 0
        if av != bv {
            return av > bv
        }
    }
    return true
}

file fun server_version_from_output(text: &string) -> string {
    for word in &strings.fields(text) {
        candidate := strings.starts(word, "go") ? word[2..] : strings.starts(word, "v") ? word[1..] : word
        count := 0
        for count < candidate.len && ((candidate[count] >= '0' && candidate[count] <= '9') || candidate[count] == '.') {
            count += 1
        }
        if count > 0 && strings.contains(candidate[0..count], ".") {
            return candidate[0..count].clone()
        }
    }
    return ""
}

file fun server_tool_version(tool, binary: &string) -> string or string {
    mkdir("{build_dir()}/server-tools")?
    flag := tool == "go" ? "version" : tool == "atlas" ? "version" : "version"
    args: list[string] = { (binary).clone(), (flag).clone()}
    text := server_capture(*args, root, "{build_dir()}/server-tools/version-{pid()}.log")?
    version := server_version_from_output(&text)
    if version == "" {
        return fail "{tool}: cannot read tool version"
    }
    return ok version
}

file fun server_download(url, destination: &string) -> void or string {
    if !strings.starts(url, "https://") {
        return fail "tool download requires HTTPS"
    }
    curl := which("curl")
    if curl == "" {
        return fail "curl is required to install optional server tools"
    }
    args: list[string] = {curl, "--fail", "--location", "--retry", "3", "--proto", "=https", "--tlsv1.2", "--silent", "--show-error", "--output", (destination).clone(), (url).clone()}
    return server_run(*args, root)
}

file fun server_checksum(text, name: &string) -> string or string {
    if strings.starts(strings.trim(text), "[") {
        releases: list[ServerGoRelease]
        json.decode(text, *releases)?
        for release in &releases {
            for file in &release.files {
                if file.filename == name && server_hash_text(file.sha256) {
                    return ok file.sha256.clone()
                }
            }
        }
        return fail "Go archive was not found in official release metadata"
    }
    for line in &strings.split(text, "\n") {
        words := strings.fields(line)
        if words.len == 1 && server_hash_text(words[0]) {
            return ok words[0].clone()
        }
        if words.len >= 2 && server_hash_text(words[0]) {
            member := strings.trim_prefix(words[words.len - 1], "*")
            if member == name {
                return ok words[0].clone()
            }
        }
    }
    return fail "no SHA-256 for {name} in official checksum file"
}

file fun server_unpack(archive, folder: &string) -> void or string {
    if strings.ends(archive, ".zip") {
        data := read(archive)?
        files := zip.read(&data)?
        for file in &files {
            name: string = (strings.trim_suffix(strings.replace(file.name, "\\", "/"), "/")).clone()
            if name == "" {
                continue
            }
            if !server_relative(&name) {
                return fail "unsafe path in tool archive"
            }
            destination := "{folder}/{name}"
            if strings.ends(file.name, "/") {
                mkdir(&destination)?
            }
            else {
                mkdir(os.path_dir(&destination))?
                write(&destination, file.data)?
            }
        }
        return ok
    }
    args: list[string] = {"tar", "-tf", (archive).clone()}
    listing := server_capture(*args, root, "{folder}/archive-members.log", limit: 8388608)?
    for name in &strings.split(&listing, "\n") {
        if name == "" {
            continue
        }
        member := strings.trim_suffix(strings.trim_prefix(name, "./"), "/")
        if member != "" && !server_relative(member) {
            return fail "unsafe path in tool archive"
        }
    }
    extract: list[string] = {"tar", "-xf", (archive).clone(), "-C", (folder).clone()}
    return server_run(*extract, root)
}

// Installs only explicitly requested tool versions, verifies the official
// checksum (or manifest pin), then records executable and archive digests.
fun server_tool(c: &ServerConfig, tool: &string, install: bool = false) -> string or string {
    if tool != "go" {
        return fail "server tool: go"
    }
    version := c.go_version.clone()
    pin := c.go_sha256.clone()
    override := env("KONTUR_GO")
    existing := override != "" ? (override).clone() : which("{tool}{suffix()}")
    if existing != "" {
        switch result_value in server_tool_version(tool, &existing) {
        case ok:
            found := result_value
            if server_version_at_least(&found, &version) {
                return ok existing
            }
        case fail:
            {}
        }
        if override != "" {
            return fail "{tool}: configured executable is invalid or older than required {version}"
        }
    }
    platform := (host_os() == "macos" ? "darwin" : host_os()).clone()
    arch := host_arch() == "x64" ? "amd64" : "arm64"
    folder := "{cache_home()}/server-tools/{tool}/{version}/{platform}-{arch}"
    relative := "go/bin/go{suffix()}"
    binary := "{folder}/{relative}"
    marker := "{folder}/kontur-tool.json"
    if kind(&binary) == 1 && kind(&marker) == 1 {
        data := read(&marker)?
        record: ServerToolRecord
        json.decode(data, *record)?
        actual := digest(&binary)?
        if record.tool != tool || record.version != version || record.platform != platform || record.arch != arch || record.executable_sha256 != actual || (pin != "" && record.archive_sha256 != pin) {
            return fail "{tool}: managed tool cache checksum mismatch"
        }
        return ok binary
    }
    if !install {
        return fail "{tool} >= {version} is not installed; run build setup {tool}"
    }
    pending := "{folder}.pending-{pid()}"
    mkdir(&pending)?
    defer {
        _ = remove_tree(&pending)
    }
    name := ""
    url := ""
    checksums := ""
    name = "go{version}.{platform}-{arch}.{platform == "windows" ? "zip" : "tar.gz"}"
    url = "https://go.dev/dl/{name}"
    checksums = "https://go.dev/dl/?mode=json&include=all"
    archive := "{pending}/{name}"
    sha := pin.clone()
    if sha == "" {
        server_download(checksums, "{pending}/checksums.txt")?
        text := read("{pending}/checksums.txt")?
        sha = server_checksum(&text, name)?
    }
    server_download(url, &archive)?
    actual := digest(&archive)?
    if sha != actual {
        return fail "{tool}: downloaded archive SHA-256 mismatch"
    }
    server_unpack(&archive, &pending)?
    staged := "{pending}/{relative}"
    if kind(&staged) != 1 {
        return fail "{tool}: executable missing from verified archive"
    }
    chmod(&staged)?
    record: ServerToolRecord = {tool: (tool).clone(), version: version, platform: (platform).clone(), arch: (arch).clone(), archive_sha256: sha, executable_sha256: digest(&staged)?}
    write("{pending}/kontur-tool.json", json.encode(record))?
    // Keep the verified extracted tool, not a second copy of its archive.
    remove(&archive)?
    remove("{pending}/checksums.txt")?
    remove("{pending}/archive-members.log")?
    mkdir(os.path_dir(&folder))?
    rename(&pending, &folder)?
    return ok binary
}

file fun server_source(c: &ServerConfig) -> string or string {
    directory := "{root}/{c.directory}"
    if kind(&directory) != 2 || is_link(&directory) {
        return fail "server source directory is missing or is a symlink"
    }
    resolved := real(&directory)
    if !strings.starts(&resolved, "{real(root)}/") {
        return fail "server source directory leaves the project"
    }
    return ok directory
}

fun server_build(c: &ServerConfig, destination: &string) -> void or string {
    directory := server_source(c)?
    mkdir(os.path_dir(destination))?
    language := c.language == "auto" ? (kind("{directory}/go.mod") == 1 ? "go" : "kontur") : c.language
    if language == "go" {
        tool := server_tool(c, "go")?
        args: list[string] = {tool, "build", "-C", directory, "-o", (destination).clone(), "."}
        return server_run(*args, root)
    }
    compiler := options.compiler == "" ? default_compiler() : options.compiler.clone()
    args: list[string] = { (compiler).clone(), "build", directory, "--jobs", options.jobs == "" ? "auto" : (options.jobs).clone(), "-o", (destination).clone()}
    if options.cc != "" {
        args.push("--cc")
        args.push((options.cc).clone())
    }
    if options.debug {
        args.push("--dev")
    }
    return server_run(*args, root)
}

fun server_backend_start(c: &ServerConfig, arguments: &list[string] = {}) -> ServerBackend or string {
    backend: ServerBackend
    if !c.enabled {
        return ok backend
    }
    server_generation += 1
    binary := "{build_dir()}/server/server-{pid()}-{server_generation}{suffix()}"
    kept := false
    defer {
        if !kept {
            _ = remove(&binary)
            _ = remove("{binary}.c")
        }
    }
    server_build(c, &binary)?
    variables := server_environment(c)?
    saved := server_apply_environment(*variables)?
    defer {
        server_restore_environment(*saved)
    }
    previous := process_directory.clone()
    process_directory = "{root}/{c.directory}"
    defer {
        process_directory = previous.take()
    }
    args: list[string] = { (binary).clone()}
    for arg in &c.arguments {
        args.push((arg).clone())
    }
    for arg in &arguments {
        args.push((arg).clone())
    }
    switch result_value_2 in start(*args) {
    case fail:
        failure := result_value_2

        return fail failure

    case ok:
        child := result_value_2

        kept = true
        return ok {process: child, binary: binary.clone(), owner: "{pid()}-{server_generation}", environment: variables, arguments: args, cli_arguments: arguments.clone()}
    }
}

fun server_backend_stop(backend: *ServerBackend) -> void or string {
    if backend.process != process.empty() {
        server_stop_process(backend.process)?
        forget(backend.process)
        backend.process = process.empty()
    }
    alive := read("{root}/.kontur-state/server-watch.alive") or ""
    if backend.owner != "" && strings.starts(&alive, "{backend.owner}\n") {
        _ = remove("{root}/.kontur-state/server-watch.alive")
    }
    if backend.binary != "" {
        _ = remove(backend.binary)
        _ = remove("{backend.binary}.c")
        backend.binary = ""
    }
    backend.environment = {}
    backend.arguments = {}
    backend.cli_arguments = {}
    backend.owner = ""
    backend.last_request = ""
    return ok
}

// Compile a replacement beside the old executable before interrupting it.
fun server_backend_restart(c: &ServerConfig, backend: *ServerBackend) -> void or string {
    server_generation += 1
    binary := "{build_dir()}/server/server-{pid()}-{server_generation}{suffix()}"
    kept := false
    defer {
        if !kept {
            _ = remove(&binary)
            _ = remove("{binary}.c")
        }
    }
    server_build(c, &binary)?
    variables := server_environment(c)?
    saved := server_apply_environment(*variables)?
    defer {
        server_restore_environment(*saved)
    }
    previous := process_directory.clone()
    process_directory = "{root}/{c.directory}"
    defer {
        process_directory = previous.take()
    }
    old_binary := backend.binary.clone()
    if backend.process != process.empty() {
        server_stop_process(backend.process)?
        forget(backend.process)
        backend.process = process.empty()
    }
    args: list[string] = { (binary).clone()}
    for arg in &c.arguments {
        args.push((arg).clone())
    }
    for arg in &backend.cli_arguments {
        args.push((arg).clone())
    }
    switch result_value_3 in start(*args) {
    case fail:
        failure := result_value_3

        rollback := server_apply_environment(*backend.environment)?
        defer {
            server_restore_environment(*rollback)
        }
        old_args := backend.arguments.clone()
        backend.process = start(*old_args) or process.empty()
        if backend.process == process.empty() {
            return fail "replacement could not start and the previous server could not be restarted"
        }
        return fail failure

    case ok:
        replacement := result_value_3

        backend.process = replacement
        backend.environment = variables
        backend.arguments = args
        backend.binary = binary.take()
        kept = true
        if old_binary != "" {
            _ = remove(&old_binary)
            _ = remove("{old_binary}.c")
        }
        return ok
    }

    return ok
}

file fun server_run_once(c: &ServerConfig, args: *list[string]) -> void or string {
    variables := server_environment(c)?
    saved := server_apply_environment(*variables)?
    defer {
        server_restore_environment(*saved)
    }
    return server_run(*args, "{root}/{c.directory}")
}

fun server_dispatch(c: &ServerConfig, command: &string, name: &string = "", arguments: &list[string] = {}) -> void or string {
    if command == "command" {
        if !c.commands.has(name) {
            return fail "unknown named command: {name}"
        }
        args := c.commands[name].clone()
        for arg in &arguments {
            args.push((arg).clone())
        }
        return server_run(*args, root)
    }
    if command == "setup" {
        _ = server_tool(c, name, true)?
        return ok
    }
    if command == "server-restart" {
        return server_restart_request()
    }
    directory := server_source(c)?
    if command == "server-build" {
        binary := options.out == "" ? "{build_dir()}/server/server{suffix()}" : "{options.out}/server{suffix()}"
        return server_build(c, binary)
    }
    if command == "server" {
        enabled := c.clone()
        enabled.enabled = true
        backend := server_backend_start(&enabled, arguments)?
        defer {
            _ = server_backend_stop(*backend)
        }
        for poll(backend.process) == -1 && !os.stopping() {
            if options.watch {
                server_watch_tick(&enabled, *backend)?
            }
            time.sleep(0.05)
        }
        if os.stopping() {
            return ok
        }
        code := poll(backend.process)
        if code != 0 {
            exit_status = code
            return fail "server exited with status {code}"
        }
        return ok
    }
    if command == "migrate" {
        binary := "{build_dir()}/server/migrate-{pid()}{suffix()}"
        server_build(c, &binary)?
        defer {
            _ = remove(&binary)
            _ = remove("{binary}.c")
        }
        args: list[string] = {binary.clone()}
        for arg in &c.migrate_args {
            args.push((arg).clone())
        }
        for arg in &arguments {
            args.push((arg).clone())
        }
        return server_run_once(c, *args)
    }
    return fail "unknown server command: {command}"
}

// The native game watcher calls this at most once per polling cycle. A failed
// replacement build is acknowledged while the previous server keeps serving.
fun server_watch_tick(c: &ServerConfig, backend: *ServerBackend) -> void or string {
    if !c.enabled || backend.owner == "" {
        return ok
    }
    folder := "{root}/.kontur-state"
    mkdir(&folder)?
    if time.since(backend.heartbeat) >= 1 {
        atomic_write("{folder}/server-watch.alive", "{backend.owner}\n{time.now()}\n")?
        backend.heartbeat = time.now()
    }
    if kind("{folder}/server-restart.request") != 1 {
        return ok
    }
    request := read("{folder}/server-restart.request") or ""
    if request == "" || request == backend.last_request {
        return ok
    }
    // An old watcher's request must not trigger another compilation on launch.
    if !strings.starts(&request, "{backend.owner}:") {
        return ok
    }
    // One request line is an opaque token, never an executable command.
    if request.len > 256 || strings.contains(&request, "\n") {
        return fail "invalid server restart request"
    }
    backend.last_request = request.clone()
    switch failure in server_backend_restart(c, *backend) {
    case fail:

        atomic_write("{folder}/server-restart.result", "{request}\nerror\n{failure}\n")?
        warn(backend.process != process.empty() && poll(backend.process) == -1 ? "server replacement failed; previous server retained" : "server replacement failed; server is unavailable")

    case ok:

        atomic_write("{folder}/server-restart.result", "{request}\nok\n")?
    }

    return ok
}

file fun server_restart_request() -> void or string {
    folder := "{root}/.kontur-state"
    alive := read("{folder}/server-watch.alive") or ""
    lines := strings.split(&alive, "\n")
    if lines.len < 2 {
        return fail "no build watch is supervising a server"
    }
    heartbeat := strings.parse_int(lines[1]) or 0
    if time.since(heartbeat) > 5 {
        return fail "no active server watcher"
    }
    token := "{lines[0]}:{pid()}-{time.now()}"
    atomic_write("{folder}/server-restart.request", &token)?
    start := time.now()
    for time.since(start) < 120 && !os.stopping() {
        result := read("{folder}/server-restart.result") or ""
        if strings.starts(&result, "{token}\nok\n") {
            return ok
        }
        if strings.starts(&result, "{token}\nerror\n") {
            return fail "server rebuild failed; see watcher output"
        }
        time.sleep(0.05)
    }
    return fail "server watcher did not acknowledge the restart"
}

@test fun server_manifest_defaults_and_named_argv_are_typed() -> void or string {
    values := parse_toml("server.enabled=true\nserver.language='kontur'\nserver.directory='server space'\ncommands.check=['printf','one two','literal $()']\nserver.arguments=['--port','9000']\n")?
    config := server_parse(*values)?
    assert(config.enabled && config.language == "kontur")
    assert(config.directory == "server space" && config.commands["check"][1] == "one two")
    assert(config.commands["check"][2] == "literal $()" && config.arguments[1] == "9000")
    empty: map[string, Value]
    defaults := server_parse(*empty)?
    assert(!defaults.enabled && defaults.directory == "server" && defaults.migrate_args[0] == "-migrate")
    return ok
}

@test fun server_manifest_rejects_traversal_types_and_unpinned_versions() -> void or string {
    for source in &list[string] {
        "server.enabled=1", "server.language='python'", "server.directory='../private'", "server.directory='/tmp'",
        "server.go_version='latest'", "server.local_database=true",
        "server.go_sha256='bad'", "server.migrate_args=[1]", "commands.empty=[]", "commands.bad='sh -c'"
    } {
        values := parse_toml(source)?
        switch result_value_4 in server_parse(*values) {
        case fail:
            failure := result_value_4

        case ok:
            assert(false)
        }
    }
    return ok
}

@test fun server_dotenv_is_literal_and_restores_unset_and_empty_environment() -> void or string {
    discover_root()?
    folder := "{build_dir()}/server-env-test-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    path := "{folder}/.env"
    write(&path, "# ignored\nA='literal # $(not executed)' # comment\nexport B=two words # tail\nC=\"quoted\"\n")?
    values := server_dotenv(&path)?
    assert(values["A"] == "literal # $(not executed)" && values["B"] == "two words" && values["C"] == "quoted")
    key := "KONTUR_SERVER_ENV_TEST_{pid()}"
    original: list[ServerEnvironment] = {{key: (key).clone(), value: env(&key), existed: server_environment_present(&key)}}
    defer {
        server_restore_environment(*original)
    }
    unsafe {
        assert(ksrv.unsetenv(temp.cstr(key)) == 0)
    }
    variables: map[string, string]
    variables[key] = "changed"
    saved := server_apply_environment(*variables)?
    assert(env(&key) == "changed")
    server_restore_environment(*saved)
    assert(!server_environment_present(&key))
    server_set_environment(&key, "")?
    saved = server_apply_environment(*variables)?
    server_restore_environment(*saved)
    assert(server_environment_present(&key) && env(&key) == "")
    write(&path, "PASSWORD='unfinished\n")?
    switch result_value_5 in server_dotenv(&path) {
    case fail:
        failure := result_value_5

    case ok:
        assert(false)
    }

    return ok
}

@test fun server_tool_checksum_and_archive_paths_fail_closed() -> void or string {
    sha := strings.repeat("a", 64)
    assert((server_checksum("{sha}  expected.tar.gz\n", "expected.tar.gz")?) == sha)
    switch result_value_7 in server_checksum("{sha}  other.tar.gz\n", "expected.tar.gz") {
    case fail:
        bad := result_value_7

    case ok:
        assert(false)
    }

    releases: list[ServerGoRelease] = {{version: "go1.27.3", files: {{filename: "go.tar.gz", sha256: (sha).clone()}}}}
    assert((server_checksum(json.encode(releases), "go.tar.gz")?) == sha)
    assert(server_relative("go/bin/go") && !server_relative("../go") && !server_relative("/go") && !server_relative("C:/go") && !server_relative("x\0y"))
    return ok
}
