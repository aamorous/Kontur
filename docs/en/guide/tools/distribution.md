## Minimal builds and Kontur Web

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#distribution) · [All chapters](../../doc.md)

The full `kontur` compiler builds applications and includes the engine and its asset tools. You can also distribute just the language or a browser compiler. Run these commands from the repository root.

### A minimal desktop compiler

Build a native executable containing the language and standard library.

```sh
clang -O2 -pthread kontur.c -lm -o kontur
./kontur self build --cc clang --minimal -o kontur-mini
./kontur-mini check examples/hello.k
./kontur-mini run examples/hello.k
```

The self-build checks that the resulting compiler regenerates the same C. `kontur-mini` excludes the engine and project builder. This build uses Clang to run native programs. The compiler alone can type-check an ordinary Kontur file.

On Linux x86-64, `./kontur self build --minimal --with-tcc` embeds TinyCC. The first build downloads pinned sources and verifies SHA-256. Copy `kontur-mini` to a compatible machine with glibc and its development headers. `run` and `build` work there without an external compiler. Use `--release --cc clang` for optimized releases and `#verify`. Run untrusted code in an OS sandbox with separate restrictions for compilation and execution.

### The browser compiler

Reading this book only requires a browser. To rebuild the package from source, prepare Git, make, llvm-ar and the WebAssembly toolchain described below.

Kontur Web checks, formats and runs example programs in a Web Worker. The package includes the Kontur compiler, the XCC C compiler in WebAssembly, its headers and a library. The sandbox does not provide ordinary native libraries, the engine or raw TCP sockets.

```sh
./kontur self web --refresh
./kontur self web -o site
./kontur self web --single -o offline
./kontur self web --xz -o compact
```

| Option | Files to serve alongside the page | Best use |
|---|---|---|
| Default | `kontur-web.js` and `kontur-web-…bin` | A website. The browser fetches the archive on the first check, format or run. |
| `--single` | One `kontur-web.js` | Local HTML and offline applications. |
| `--xz` | A loader and a smaller archive | Reducing data transfer. A worker handles decompression. |

For a split build, serve both files from one directory over HTTP or HTTPS. Publish the file with the hash in its name first, followed by the loader. The archive URL resolves relative to the script. Retain old archives while cached pages might still refer to them. You can combine `--single` and `--xz`.

For an offline English copy, place `docs/en.html` alongside the compiler file in `offline`. To keep the extra references and the language switcher working, copy the complete `docs` directory with its contents instead.

```k run id=web-greeting
import "std:fmt"

fun main() {
    values: list[int] = {4, 8, 15, 16, 23, 42}
    total := 0
    for value in &values {
        total += value
    }
    fmt.println("Sum {total}")
}
```

The editor passes the source to `KonturWeb.run` and receives program output and a completion message. The [embedding guide](https://aamorous.github.io/Kontur/en/web/README.html) covers loading, diagnostics, formatting and cancellation.

### WASD maze

Press **Run**. Use **W** and **S** to move forward and back, and **A** and **D** to turn. Follow the map on the right to find the exit marked **X**. On a phone, use the buttons below the game. Press **Esc** to stop.

`main` draws the first frame. The sandbox calls `export fun kontur_on_key(key: i32) -> bool` for each character key. Return `true` to keep playing or `false` to finish. The WebAssembly instance retains the player's position while it waits for input. Output from `fmt.print` and `fmt.println` forms each frame.

```k run web id=web-maze
import "std:fmt"

const columns = 49
const rows = 17
const map_width = 13
const map_height = 9

struct Player {
    x, y, heading, steps: int
}

player: Player = {x: 1, y: 1}

fun map_row(y: int) -> string {
    switch y {
    case 1:
        return "#.....#.....#"
    case 2:
        return "#.###.#.###.#"
    case 3:
        return "#...#.#.#...#"
    case 4:
        return "###.#.#.#.#.#"
    case 5:
        return "#...#...#.#X#"
    case 6:
        return "#.#######.#.#"
    case 7:
        return "#...........#"
    default:
        return "#############"
    }
}

fun tile(x, y: int) -> u8 {
    if x < 0 || x >= map_width || y < 0 || y >= map_height {
        return '#'
    }
    row := map_row(y)
    return row[x]
}

fun show() {
    dx: int[4] = {1, 0, -1, 0}
    dy: int[4] = {0, 1, 0, -1}
    arrows := ">v<^"
    dir_x := dx[player.heading]
    dir_y := dy[player.heading]
    half_height: int[columns]
    walls: u8[columns]
    for col in 0..columns {
        camera := (2.0 * f64(col) / f64(columns - 1) - 1.0) * 0.78
        ray_x := f64(dir_x) - f64(dir_y) * camera
        ray_y := f64(dir_y) + f64(dir_x) * camera
        for step in 1..300 {
            distance := f64(step) / 20.0
            x := int(f64(player.x) + 0.5 + ray_x * distance)
            y := int(f64(player.y) + 0.5 + ray_y * distance)
            cell := tile(x, y)
            if cell == '#' || cell == 'X' {
                half_height[col] = int(4.0 / distance)
                if cell == 'X' {
                    walls[col] = 'X'
                }
                else if distance < 1.5 {
                    walls[col] = '#'
                }
                else {
                    walls[col] = distance < 3.5 ? '+' : ':'
                }
                break
            }
        }
    }

    frame: string
    frame.reserve(1200)
    for row in 0..rows {
        from_center := row - rows / 2
        for col in 0..columns {
            if from_center >= -half_height[col] && from_center <= half_height[col] {
                frame.push(walls[col])
            }
            else {
                frame.push(from_center > 0 ? u8('.') : u8(' '))
            }
        }
        if row >= 4 && row < 4 + map_height {
            frame.push("   ")
            y := row - 4
            for x in 0..map_width {
                frame.push(x == player.x && y == player.y ? arrows[player.heading] : tile(x, y))
            }
        }
        frame.push('\n')
    }
    fmt.print(frame)
    fmt.println("Cell {player.x}, {player.y} · steps {player.steps} · X marks the exit")
}

fun main() {
    show()
}

export fun kontur_on_key(key: i32) -> bool {
    switch key {
    case 'a':
        player.heading = (player.heading + 3) % 4
    case 'd':
        player.heading = (player.heading + 1) % 4
    case 'w', 's':
        dx: int[4] = {1, 0, -1, 0}
        dy: int[4] = {0, 1, 0, -1}
        direction := key == 'w' ? 1 : -1
        x := player.x + dx[player.heading] * direction
        y := player.y + dy[player.heading] * direction
        if tile(x, y) != '#' {
            player.x = x
            player.y = y
            player.steps += 1
        }
    default:
        return true
    }
    show()
    if tile(player.x, player.y) == 'X' {
        fmt.println("Exit found!")
        return false
    }
    return true
}
```

### A portable export tool

By default the export command reads the current package from `docs/kontur-web.js`. After refreshing it, build a full compiler with an embedded copy to export the browser compiler from a machine without the repository.

```sh
./kontur self build --cc clang --with-web --check -o kontur-portable
./kontur-portable self web -o browser
```

The portable executable supports all four export combinations. To use `--xz` you need an XZ encoder as with `kontur pack`. The browser decoder is included. An export neither runs XCC nor downloads source. The embedded package is the one from the build date. Use `--minimal` and `--with-web` for separate distributions.

Run `./kontur self web --refresh` to rebuild the wasm32 compiler and update the file in `docs/`. This requires the source tree, Git, make, a C compiler, `llvm-ar` and the pinned version of XCC. Initial setup may require network access. When available, `wasm-opt` further optimizes the WebAssembly.
