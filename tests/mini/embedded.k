// Linux integration test. Run from the repository root with
// ./kontur-mini run tests/mini/embedded.k -- ./kontur-mini
import (
    "std:fmt"
    "std:os"
    "std:strings"
)

fun invoke(args: &list[string]) -> os.Output {
    switch result in os.run_list(args) {
    case ok:
        return result
    case fail:
        return result.output.take()
    }
}

fun main(args: list[string]) -> void or string {
    if args.len != 2 {
        return fail "expected the path to kontur-mini"
    }
    created := invoke({"/usr/bin/mktemp", "-d"})
    assert(created.code == 0)
    folder := strings.trim(&created.stdout).clone()
    assert(folder.len > 0)
    file := "{folder}/sample input.k"
    binary := "{folder}/sample output"
    defer {
        _ = os.remove(&binary)
        _ = os.remove(&file)
        _ = os.remove(&folder)
    }
    // Only the test harness uses env and mktemp. The compiler gets an empty
    // executable search directory, no inherited driver and no user cache.
    command: list[string] = {"/usr/bin/env", "-i", "PATH={folder}", "HOME={folder}", "TMPDIR={folder}",
        "KONTUR_FORMAT_ON_BUILD=0", args[1].clone()}
    run := command.clone()
    run.push("run")
    run.push(file.clone())
    run.push("--")
    run.push("two words 'Контур' \"mini\"")
    build := command.clone()
    build.push("build")
    build.push(file.clone())
    build.push("-o")
    build.push(binary.clone())
    os.write_file(&file, "import \"std:fmt\"\nfun square(n: int) -> int = n * n\nfun main(args: list[string]) {{\n    job := task square(5)\n    fmt.println(\"{{args[1]}} {{job.wait()}}\")\n}}\n")?
    sample := invoke(&run)
    if sample.code != 0 {
        return fail sample.stderr.take()
    }
    assert(sample.stdout == "two words 'Контур' \"mini\" 25\n")
    assert(invoke(&build).code == 0)
    os.write_file(&file, "fun main() {{\n    val: int = \"wrong\"\n}}\n")?
    assert(invoke(&build).code != 0)
    os.write_file(&file, "#verify out: result >= 0\nfun positive(n: int) -> int = n > 0 ? n : 0\nfun main() {{}}\n")?
    contract := invoke(&build)
    assert(contract.code != 0 && strings.contains(&contract.stderr, "#verify"))
    os.write_file(&file, "fun main() {{}}\n")?
    for flag in & {"--release", "--verify-ir", "--audit-native", "--asan"} {
        request := build.clone()
        request.push(flag.clone())
        assert(invoke(&request).code != 0)
    }
    saved := invoke({binary.clone(), "still works"})
    assert(saved.code == 0 && saved.stdout == "still works 25\n")
    entries := os.list_dir(&folder)?
    assert(entries.len == 2)
    fmt.println("TinyCC integration passed")
    return ok
}
