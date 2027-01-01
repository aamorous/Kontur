package fuzzy

import "std:strings"

pub fun normalize(value: &string) -> string {
    result: string
    for code in &value {
        n := int(code)
        if n >= 65 && n <= 90 {
            n += 32
        }
        if n >= 0x410 && n <= 0x42f {
            n += 32
        }
        if n == 0x401 {
            n = 0x451
        }
        if n == 0xe9 || n == 0xc9 || n == 0xe8 {
            n = 101
        }
        if n == 0xe0 || n == 0xe1 || n == 0xe4 {
            n = 97
        }
        if n == 0xf6 || n == 0xf3 {
            n = 111
        }
        if n == 0xfc || n == 0xfa {
            n = 117
        }
        result.push(rune(n))
    }
    return result
}

pub struct Candidate {
    text, initials: string
    letters: list[rune]
}

pub struct Query {
    text: string
    terms: list[string]
}

pub fun candidate(value: &string) -> Candidate {
    result: Candidate
    result.text = normalize(value)
    boundary := true
    for code in &result.text {
        result.letters.push(code)
        word := code != ' ' && code != '-' && code != '_' && code != '.'
        if word && boundary {
            result.initials.push(code)
        }
        boundary = !word
    }
    return result
}

pub fun prepare_query(value: &string) -> Query {
    result: Query
    result.text = normalize(strings.trim(value))
    result.terms = strings.fields(result.text)
    return result
}

pub fun rank(name: &Candidate, query: &Query) -> int {
    if query.text.len == 0 {
        return 0
    }
    if name.text == query.text {
        return 10000
    }
    result := 0
    for term in &query.terms {
        if strings.starts(name.text, term) {
            result += 2000 - name.text.len
            continue
        }
        if strings.starts(name.initials, term) {
            result += 1800 - name.text.len
            continue
        }
        if at := strings.index(name.text, term) {
            result += 1000 - at
            continue
        }
        cursor := 0
        last := -1
        rank := 0
        for code in &term {
            found := false
            for cursor < name.letters.len {
                if name.letters[cursor] == code {
                    rank += cursor == last + 1 ? 12 : 2
                    last = cursor
                    cursor += 1
                    found = true
                    break
                }
                cursor += 1
            }
            if !found {
                return -1000000
            }
        }
        result += rank - name.text.len
    }
    return result
}

pub fun score(name, query: &string) -> int {
    return rank(candidate(name), prepare_query(query))
}
