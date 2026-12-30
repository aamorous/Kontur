// Path globs use / separators, Unicode characters and bounded dynamic
// programming for **. Matching does not inspect or normalise the filesystem.
package glob

import "std:strings"

// Case conversion does not preserve code point order (for example, І..Я).
// Check the candidate and its case partner against the original endpoints.
fun in_range(c, lo, hi: rune, sensitive: bool) -> bool {
    if c >= lo && c <= hi {
        return true
    }
    if sensitive {
        return false
    }
    lower := strings.lower_rune(c)
    other := lower == c ? strings.upper_rune(c) : lower
    return other >= lo && other <= hi
}

pub fun match_segment(pattern, name: &string, case_sensitive: bool = true, char_classes: bool = true) -> bool {
    p, n: list[rune]
    for value in &pattern {
        p.push(value)
    }
    for value in &name {
        n.push(value)
    }
    a, b, star, resume := 0, 0, -1, 0
    for b < n.len {
        matched := a < p.len && (p[a] == '?' || in_range(n[b], p[a], p[a], case_sensitive))
        next := a + 1
        if char_classes && a < p.len && p[a] == '[' {
            end := a + 1
            if end < p.len && (p[end] == '!' || p[end] == '^') {
                end += 1
            }
            if end < p.len && p[end] == ']' {
                end += 1
            }
            for end < p.len && p[end] != ']' {
                end += 1
            }
            if end < p.len {
                at := a + 1
                negative := false
                found := false
                if p[at] == '!' || p[at] == '^' {
                    negative = true
                    at += 1
                }
                for at < end {
                    if at + 2 < end && p[at + 1] == '-' {
                        if in_range(n[b], p[at], p[at + 2], case_sensitive) {
                            found = true
                        }
                        at += 3
                    } else {
                        if in_range(n[b], p[at], p[at], case_sensitive) {
                            found = true
                        }
                        at += 1
                    }
                }
                matched = negative ? !found : found
                next = end + 1
            }
        }
        if a < p.len && p[a] == '*' {
            star = a
            a += 1
            resume = b
        }
        else if matched {
            a = next
            b += 1
        }
        else if star >= 0 {
            a = star + 1
            resume += 1
            b = resume
        }
        else {
            return false
        }
    }
    for a < p.len && p[a] == '*' {
        a += 1
    }
    return a == p.len
}

// * and ? stay inside a segment. A whole segment ** matches zero or more
// segments. Character classes support ranges and leading ! or ^ negation;
// an unmatched [ is literal. Set char_classes=false to match brackets literally.
pub fun match(pattern, path: &string, case_sensitive: bool = true, char_classes: bool = true) -> bool {
    parts := strings.split(pattern, "/")
    names := strings.split(path, "/")
    row: list[bool]
    row.reserve(names.len + 1)
    for i in 0..names.len + 1 {
        row.push(i == 0)
    }
    for part in &parts {
        next: list[bool]
        next.reserve(names.len + 1)
        for _ in 0..names.len + 1 {
            next.push(false)
        }
        if part == "**" {
            next[0] = row[0]
            for i in 1..names.len + 1 {
                next[i] = row[i] || next[i - 1]
            }
        } else {
            for i in 1..names.len + 1 {
                next[i] = row[i - 1] && match_segment(part, names[i - 1], case_sensitive, char_classes)
            }
        }
        row = next.take()
    }
    return row[names.len]
}
