## Слова языка

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#keywords)

| слово | где |
|---|---|
| `fun struct enum union distinct const` | объявления: `fun имя(...)`, `struct Имя { }` |
| `import package pub` | пакеты; `pub` — перед объявлением: видно снаружи пакета |
| `if else for in switch case default part` | управление; `part switch` — не все значения нарочно |
| `return break continue defer errdefer or` | выход; `f()?`, `x or break`, `break метка` |
| `&` | читающий параметр `part: &T`, локальное заимствование `part := &source`; тип возвращаемого вида `-> &T`, источник выводится из тела |
| `task select parallel lock` | задачи, `select`, `parallel for`, `lock *m { }` (`group` — блок задач) |
| `when` | ветка под платформу при сборке |
| `unsafe extern export` | C |
| `true false none` | значения |
| `ok value fail error` | варианты результата `T or E` |
| `is` | контекстная проверка типа: `value is Type`; обычные имена `is` сохраняются |
