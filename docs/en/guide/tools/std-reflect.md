## Compile-time reflection

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#std-reflect) · [All chapters](../../doc.md)

`reflect.fields[T]()` returns a constant array of structure fields in declaration order. Each descriptor has `name`, `type_name`, `offset`, `size` and `align`. Fields private to another package are hidden. The descriptors are immutable, contain no owned data and use strings that live for the lifetime of the program.

```k run
import "std:reflect"
import "std:fmt"

struct Player {
    health: int
    speed: f32
}

const FIELDS = reflect.fields[Player]()

fun main() {
    for field in &FIELDS {
        fmt.println("{field.name}: {field.type_name}, offset={field.offset}")
    }
    fmt.println("{reflect.size[Player]()} {reflect.align[Player]()}")
}
```

`reflect.name[T]()` gives the type name. `size` and `align` reflect the target layout, including `@packed` and `@align`. A structure with no accessible fields yields an empty array. This special intrinsic result does not allow user-defined zero-length arrays. You cannot yet look up arbitrary fields by a string or generate your own declarations automatically.
