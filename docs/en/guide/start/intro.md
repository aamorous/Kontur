# The Kontur language

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#top) · [All chapters](../../doc.md)

> Kontur is a compiled language for apps, games and servers. The compiler checks types and ownership, then translates your code to C.

How long does this animation last? Change the frame count and press **Run**. The program runs in your browser.

```k run id=first-animation
import "std:fmt"

fun main() {
    frames := 180
    fps := 60
    seconds := f64(frames) / f64(fps)
    fmt.println("{seconds} s")
}
```

Start with [your first program](https://aamorous.github.io/Kontur/en.html#start) or [pick an example](https://aamorous.github.io/Kontur/en.html#examples). For graphics, try [player controls](https://aamorous.github.io/Kontur/en.html#player) and [shaders](https://aamorous.github.io/Kontur/en.html#mobile-scene).
