when build.os != "web" {
    // The formatter indents the sections inside a conditional compilation block.
    // Select complete marker lines and preserve the section text verbatim.
    fun compiler_section(source, name: &string) -> int {
        marker := "//@file {name}"
        at, begin, end := 0, -1, -1
        for at < source.len {
            first := at
            for at < source.len && (source[at] == ' ' || source[at] == '\t') {
                at += 1
            }
            start := at
            for at < source.len && source[at] != '\n' {
                at += 1
            }
            limit := at
            if at < source.len {
                at += 1
            }
            if limit - start == marker.len && kf_prefix(source, start, &marker) {
                if begin >= 0 {
                    return 0
                }
                begin = at
            } else if begin >= 0 && end < 0 {
                if kf_prefix(source, start, "//@file ") {
                    return 0
                }
                if limit - start == 6 && kf_prefix(source, start, "//@end") {
                    end = first
                }
            }
        }
        if begin < 0 || end < begin {
            return 0
        }
        section := source[begin..end].clone()
        return tc_native_text(&section)
    }
}
