fun main() {
    debug("prefix\npanic: first")
    panic("real problem\nsecond line")
}

// panic: second line
