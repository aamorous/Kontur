## Archives and compression

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#archives) · [All chapters](../../doc.md)

Choose ZIP for a directory or several files. For a single file, use gzip or XZ. Browsers can decompress gzip quickly. Choose XZ when its smaller size offsets the extra decoding time on the target device.

### An archive in memory

This example turns a list of files into a ZIP archive, reads it back and checks the contents. It then compresses a separate string with gzip. All sizes are in bytes.

```k run id=archive-roundtrip
import "std:fmt"
import "std:zip"

fun main() -> void or string {
    files: list[zip.File] = {
        {name: "map/title.txt", data: "Island"},
        {name: "map/tiles.bin", data: "\x00\x01\x02"},
    }
    archive := zip.write(&files)
    restored := zip.read_tree(&archive, limit: 4096)?
    assert(restored.len == files.len)
    for i, file in &restored {
        assert(file.data == files[i].data)
        fmt.println("{file.name} — {file.data.len} bytes")
    }
    packed := zip.gzip(restored[0].data)
    title := zip.gunzip(&packed, limit: 64)?
    fmt.println(title)
    return ok
}
```

`zip.read` returns files. `zip.read_tree` also keeps directory entries, validates metadata and limits total decompressed data to 64 MiB by default. Check paths separately before writing entries yourself or use the extraction command below. For XZ decoding in a program, see [std:xz](https://aamorous.github.io/Kontur/en.html#std-xz).

### Command-line compression

From the repository root, pack the examples directory and try a single file. Each output path after `-o` must be unused and its parent directory must exist.

```sh
./lang/kontur pack examples -o examples.zip
./lang/kontur unpack examples.zip -o restored
./lang/kontur pack restored/hello.k -o hello.gz
./lang/kontur unpack hello.gz -o hello.k --limit 1048576
./lang/kontur run hello.k
./lang/kontur pack hello.k -o hello.xz
./lang/kontur unpack hello.xz -o copy.k
```

ZIP entries use paths relative to the input directory. The commands refuse to overwrite files, follow archive links or extract paths containing `..`. ZIP extraction first creates a temporary directory. The requested destination appears only after all checks pass.

By default, commands allow 64 MiB of source or decompressed data. `--limit` accepts 1 to 536870912 bytes. The compressed archive and extracted data may both occupy memory at once. To create XZ files, the full compiler calls the external `xz` encoder. It reads XZ, ZIP and gzip with built-in decoders. These commands require the full compiler.
