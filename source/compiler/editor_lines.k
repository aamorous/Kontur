// LSP lines and UTF-16 offsets start at zero. Compiler columns count
// Unicode scalars from one. A sparse line index caps memory on blank files.
struct LsText {
    text: string
    blocks: list[int]
}

struct LsPoint {
    row, units, column, offset: int
}

fun ls_index(text: string) -> LsText {
    blocks: list[int]
    blocks.push(0)
    row := 0
    for i in 0..text.len {
        if text[i] == '\n' {
            row += 1
            if row % 16 == 0 {
                blocks.push(i + 1)
            }
        }
    }
    return LsText{text: text, blocks: blocks}
}

fun ls_start(source: &LsText, row: int) -> int {
    if row < 0 || row / 16 >= source.blocks.len {
        return -1
    }
    at := source.blocks[row / 16]
    for _ in 0..(row % 16) {
        for at < source.text.len && source.text[at] != '\n' {
            at += 1
        }
        if at == source.text.len {
            return -1
        }
        at += 1
    }
    return at
}

