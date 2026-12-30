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
                name: (kc_english() ? "Strings and collections" : "Строки и коллекции"), types: {
                    {
                        name: "string", description: (kc_english() ? "UTF-8 string" : "строка UTF-8"), methods: {
                            {
                                name: "len", kind: "look", note: (kc_english() ? "bytes" : "байты")
                            },
                            {
                                name: "push(x)", kind: "change", note: (kc_english() ? "append" : "дописать")
                            },
                            {
                                name: "clear()", kind: "change", note: (kc_english() ? "clear, keep capacity" : "очистить, сохранив ёмкость")
                            },
                            {
                                name: "reserve(n)", kind: "change", note: (kc_english() ? "reserve bytes" : "подготовить ёмкость в байтах")
                            },
                            {
                                name: "s[a..b]", kind: "look", note: (kc_english() ? "borrow slice" : "кусок без копии")
                            },
                        }
                    },
                    {
                        name: "list[T]", description: (kc_english() ? "list" : "список"), methods: {
                            {
                                name: "len", kind: "look"
                            },
                            {
                                name: "get(i)", kind: "look", note: "T?"
                            },
                            {
                                name: "push(x)", kind: "change", note: (kc_english() ? "append" : "в конец")
                            },
                            {
                                name: "insert(i,x)", kind: "change", note: (kc_english() ? "insert O(n)" : "вставка O(n)")
                            },
                            {
                                name: "swap(i,j)", kind: "change", note: (kc_english() ? "swap O(1)" : "обмен O(1)")
                            },
                            {
                                name: "pop()", kind: "take", note: "T?"
                            },
                            {
                                name: "clear()", kind: "change"
                            },
                            {
                                name: "xs[a..b]", kind: "look", note: (kc_english() ? "slice" : "кусок")
                            },
                        }
                    },
                    {
                        name: "map[K, V]", description: (kc_english() ? "map" : "словарь"), methods: {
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
                                name: "reserve(n)", kind: "change", note: (kc_english() ? "reserve entries" : "запас записей")
                            },
                        }
                    },
                    {
                        name: "set[E]", description: (kc_english() ? "set of enum values" : "набор значений enum"), methods: {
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
                        name: "pool[T]", description: (kc_english() ? "objects with handles" : "сущности с ручками"), methods: {
                            {
                                name: "len", kind: "look", note: (kc_english() ? "live items" : "живые")
                            },
                            {
                                name: "add(x)", kind: "make", note: (kc_english() ? "→ handle" : "→ ручка")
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
                        name: "T[N]", description: (kc_english() ? "array" : "массив"), methods: {
                            {
                                name: "len", kind: "look", note: (kc_english() ? "size" : "размер")
                            },
                            {
                                name: "a[i]", kind: "look"
                            },
                        }
                    },
                }
            },
            {
                name: (kc_english() ? "Tasks and threads" : "Задачи и потоки"), types: {
                    {
                        name: "chan[T]", description: (kc_english() ? "channel" : "канал"), methods: {
                            {
                                name: "send(x)", kind: "wait", note: (kc_english() ? "wait for space" : "ждёт места")
                            },
                            {
                                name: "recv()", kind: "wait", note: "T?"
                            },
                            {
                                name: "try_recv()", kind: "look", note: (kc_english() ? "T?, nonblocking" : "T?, сразу")
                            },
                            {
                                name: "close()", kind: "change"
                            },
                        }
                    },
                    {
                        name: "task[T]", description: (kc_english() ? "task" : "задача"), methods: {
                            {
                                name: "wait()", kind: "wait", note: (kc_english() ? "result" : "результат")
                            },
                            {
                                name: "ready()", kind: "look", note: "bool"
                            },
                        }
                    },
                    {
                        name: "thread[T]", description: (kc_english() ? "thread" : "поток"), methods: {
                            {
                                name: "wait()", kind: "wait", note: (kc_english() ? "result" : "результат")
                            },
                        }
                    },
                    {
                        name: "atomic[T]", description: (kc_english() ? "shared number" : "общее число"), methods: {
                            {
                                name: "load()", kind: "look"
                            },
                            {
                                name: "store(x)", kind: "change"
                            },
                            {
                                name: "add(n)", kind: "change", note: (kc_english() ? "→ new" : "→ новое")
                            },
                            {
                                name: "swap(x)", kind: "change", note: (kc_english() ? "→ old" : "→ старое")
                            },
                            {
                                name: "compare_swap(a, b)", kind: "change", note: "bool"
                            },
                        }
                    },
                }
            },
            {
                name: (kc_english() ? "Other types" : "Остальное"), types: {
                    {
                        name: "T?", description: (kc_english() ? "value or none" : "значение или none"), methods: {
                            {
                                name: "x or y", kind: "look", note: (kc_english() ? "fallback" : "запасное")
                            },
                            {
                                name: "if v := x", kind: "look", note: (kc_english() ? "enter if present" : "войти, если есть")
                            },
                        }
                    },
                    {
                        name: "T or E", description: (kc_english() ? "success or error" : "успех или ошибка"), methods: {
                            {
                                name: "r or fallback", kind: "take", note: (kc_english() ? "fallback value" : "запасное значение")
                            },
                            {
                                name: "r?", kind: "take", note: (kc_english() ? "propagate error" : "передать ошибку выше")
                            },
                            {
                                name: "switch r", kind: "take", note: (kc_english() ? "match ok and fail" : "разобрать ok и fail")
                            },
                        }
                    },
                    {
                        name: "arena", description: (kc_english() ? "bulk storage" : "память на всё сразу"), methods: {
                            {
                                name: "used()", kind: "look", note: (kc_english() ? "in use" : "занято")
                            },
                            {
                                name: "reserved()", kind: "look", note: (kc_english() ? "reserved" : "резерв")
                            },
                            {
                                name: "peak()", kind: "look", note: (kc_english() ? "peak usage" : "пик used")
                            },
                            {
                                name: "growths()", kind: "look", note: (kc_english() ? "allocated blocks" : "выделено блоков")
                            },
                            {
                                name: "reserve(bytes)", kind: "change", note: (kc_english() ? "reserve memory" : "подготовить память")
                            },
                            {
                                name: "reset()", kind: "change", note: (kc_english() ? "reset all" : "всё сразу")
                            },
                        }
                    },
                    {
                        name: "box[T], shared[T]", description: (kc_english() ? "owned value" : "значение в своей памяти"), methods: {
                            {
                                name: (kc_english() ? "inner methods" : "методы того, что внутри"), kind: "look"
                            },
                            {
                                name: (kc_english() ? "clone() on shared" : "clone() у shared"), kind: "make", note: (kc_english() ? "another holder" : "ещё держатель")
                            },
                        }
                    },
                }
            },
        }
    }
}
