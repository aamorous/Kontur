when build.os != "web" {
    struct DocMethod {
        name, kind, note: string
    }

    struct DocType {
        name, description: string
        methods: list[DocMethod]
    }

    struct DocGroup {
        name: string
        types: list[DocType]
    }

    fun doc_groups() -> list[DocGroup] {
        return {
            {
                name: "Строки и коллекции", types: {
                    {
                        name: "string", description: "строка UTF-8", methods: {
                            {
                                name: "len", kind: "look", note: "байты"
                            },
                            {
                                name: "push(x)", kind: "change", note: "дописать"
                            },
                            {
                                name: "clear()", kind: "change", note: "очистить, сохранив ёмкость"
                            },
                            {
                                name: "reserve(n)", kind: "change", note: "подготовить ёмкость в байтах"
                            },
                            {
                                name: "s[a..b]", kind: "look", note: "кусок без копии"
                            },
                        }
                    },
                    {
                        name: "list[T]", description: "список", methods: {
                            {
                                name: "len", kind: "look"
                            },
                            {
                                name: "get(i)", kind: "look", note: "T?"
                            },
                            {
                                name: "push(x)", kind: "change", note: "в конец"
                            },
                            {
                                name: "insert(i,x)", kind: "change", note: "вставка O(n)"
                            },
                            {
                                name: "swap(i,j)", kind: "change", note: "обмен O(1)"
                            },
                            {
                                name: "pop()", kind: "take", note: "T?"
                            },
                            {
                                name: "clear()", kind: "change"
                            },
                            {
                                name: "xs[a..b]", kind: "look", note: "кусок"
                            },
                        }
                    },
                    {
                        name: "map[K, V]", description: "словарь", methods: {
                            {
                                name: "len", kind: "look"
                            },
                            {
                                name: "get(k)", kind: "look", note: "V?"
                            },
                            {
                                name: "has(k)", kind: "look", note: "bool"
                            },
                            {
                                name: "m[k] = v", kind: "change"
                            },
                            {
                                name: "remove(k)", kind: "take", note: "V?"
                            },
                            {
                                name: "clear()", kind: "change"
                            },
                            {
                                name: "reserve(n)", kind: "change", note: "запас записей"
                            },
                        }
                    },
                    {
                        name: "set[E]", description: "набор значений enum", methods: {
                            {
                                name: "len", kind: "look"
                            },
                            {
                                name: "has(x)", kind: "look", note: "bool"
                            },
                            {
                                name: "s += x", kind: "change"
                            },
                            {
                                name: "s -= x", kind: "change"
                            },
                        }
                    },
                    {
                        name: "pool[T]", description: "сущности с ручками", methods: {
                            {
                                name: "len", kind: "look", note: "живые"
                            },
                            {
                                name: "add(x)", kind: "make", note: "→ ручка"
                            },
                            {
                                name: "get(h)", kind: "look", note: "T?"
                            },
                            {
                                name: "has(h)", kind: "look", note: "bool"
                            },
                            {
                                name: "remove(h)", kind: "take", note: "T?"
                            },
                            {
                                name: "clear()", kind: "change"
                            },
                        }
                    },
                    {
                        name: "T[N]", description: "массив", methods: {
                            {
                                name: "len", kind: "look", note: "размер"
                            },
                            {
                                name: "a[i]", kind: "look"
                            },
                        }
                    },
                }
            },
            {
                name: "Задачи и потоки", types: {
                    {
                        name: "chan[T]", description: "канал", methods: {
                            {
                                name: "send(x)", kind: "wait", note: "ждёт места"
                            },
                            {
                                name: "recv()", kind: "wait", note: "T?"
                            },
                            {
                                name: "try_recv()", kind: "look", note: "T?, сразу"
                            },
                            {
                                name: "close()", kind: "change"
                            },
                        }
                    },
                    {
                        name: "task[T]", description: "задача", methods: {
                            {
                                name: "wait()", kind: "wait", note: "результат"
                            },
                            {
                                name: "ready()", kind: "look", note: "bool"
                            },
                        }
                    },
                    {
                        name: "thread[T]", description: "поток", methods: {
                            {
                                name: "wait()", kind: "wait", note: "результат"
                            },
                        }
                    },
                    {
                        name: "atomic[T]", description: "общее число", methods: {
                            {
                                name: "load()", kind: "look"
                            },
                            {
                                name: "store(x)", kind: "change"
                            },
                            {
                                name: "add(n)", kind: "change", note: "→ новое"
                            },
                            {
                                name: "swap(x)", kind: "change", note: "→ старое"
                            },
                            {
                                name: "compare_swap(a, b)", kind: "change", note: "bool"
                            },
                        }
                    },
                }
            },
            {
                name: "Остальное", types: {
                    {
                        name: "T?", description: "значение или none", methods: {
                            {
                                name: "x or y", kind: "look", note: "запасное"
                            },
                            {
                                name: "if v := x", kind: "look", note: "войти, если есть"
                            },
                        }
                    },
                    {
                        name: "T or E", description: "успех или ошибка", methods: {
                            {
                                name: "r or fallback", kind: "take", note: "запасное значение"
                            },
                            {
                                name: "r?", kind: "take", note: "передать ошибку выше"
                            },
                            {
                                name: "switch r", kind: "take", note: "разобрать ok и fail"
                            },
                        }
                    },
                    {
                        name: "arena", description: "память на всё сразу", methods: {
                            {
                                name: "used()", kind: "look", note: "занято"
                            },
                            {
                                name: "reserved()", kind: "look", note: "резерв"
                            },
                            {
                                name: "peak()", kind: "look", note: "пик used"
                            },
                            {
                                name: "growths()", kind: "look", note: "выделено блоков"
                            },
                            {
                                name: "reserve(bytes)", kind: "change", note: "подготовить память"
                            },
                            {
                                name: "reset()", kind: "change", note: "всё сразу"
                            },
                        }
                    },
                    {
                        name: "box[T], shared[T]", description: "значение в своей памяти", methods: {
                            {
                                name: "методы того, что внутри", kind: "look"
                            },
                            {
                                name: "clone() у shared", kind: "make", note: "ещё держатель"
                            },
                        }
                    },
                }
            },
        }
    }
}
