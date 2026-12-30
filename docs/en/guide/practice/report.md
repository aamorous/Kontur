## Finding slow frames

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#frame-report) · [All chapters](../../doc.md)

Suppose a profiler recorded GPU times in microseconds. At 60 frames per second, each frame has about 16,667 microseconds. Parse the log, count the frames that missed this budget and record the longest time.

```k run id=frame-report
import "std:fmt"
import "std:strings"

struct Report {
    late: int
    peak: int
}

fun analyze(lines: &list[string], fps: int) -> Report or string {
    if fps < 1 || fps > 240 {
        return fail "frame rate out of range"
    }
    budget := 1000000 / fps
    report: Report
    for i, line in &lines {
        us := strings.parse_int(line) or return fail "missing time on line {i + 1}"
        if us < 0 {
            return fail "negative time on line {i + 1}"
        }
        if us > budget {
            report.late += 1
        }
        if us > report.peak {
            report.peak = us
        }
    }
    return ok report
}

fun main() {
    frames: list[string] = {"16000", "17880", "14000", "19000"}
    switch value in analyze(&frames, 60) {
    case ok:
        fmt.println("Late frames: {value.late} of {frames.len}")
        fmt.println("Slowest frame: {value.peak} microseconds")
    case fail:
        fmt.println(value)
    }
}
```

The function borrows the list through `&list[string]`, so `main` can still read its length. In the success branch `value` is a `Report`. In the failure branch it is a `string`. The code uses each number as it is parsed, without allocating a second list.

Change the rate to 30. All frames should fit within the new budget. Replace the second number with `"?"` and check which line the program reports.

Measure CPU and GPU time separately on a real device. Loading an asset can cause an occasional slow frame. [Dynamic resolution](https://aamorous.github.io/Kontur/en.html#mobile-scene) uses a series of recent measurements.
