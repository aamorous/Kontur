when build.os != "web" {
    struct LabExample {
        key, group, section, title, code, kind, availability: string
        requirements, source, anchor, tags, origin, identity: string
        line, legacy: int
    }

    struct LabTopic {
        id, group, title, parent, text, tags, source: string
        line, level: int
        child: bool
    }

    struct LabCatalog {
        examples: list[LabExample]
        topics: list[LabTopic]
        keys, sections, ordinals: map[string, int]
        represented: map[string, bool]
        aliases, targets: list[string]
    }

    fun lab_requirements(e: &LabExample) -> string {
        if e.availability == "native" {
            return (kc_english() ? "Requires the native compiler and the specified environment." : "Нужен нативный компилятор и указанное окружение.").clone()
        }
        switch e.kind {
        case "reference":
            return (kc_english() ? "Reference snippet for reading only." : "Справочный фрагмент; самостоятельный запуск не предусмотрен.").clone()
        case "error":
            return (kc_english() ? "This example is expected to fail compilation." : "Пример должен вызвать ошибку компиляции.").clone()
        case "panic":
            return (kc_english() ? "This example deliberately triggers a panic." : "Пример намеренно завершается паникой.").clone()
        case "check":
            return (kc_english() ? "Build checked. Running the example requires the stated environment." : "Проверяется сборка; выполнение требует указанной среды.").clone()
        }
        return ""
    }

    // Moving a book chapter must not disconnect saved examples or drafts.
    // Keep real file:line provenance in the catalog, and use the original
    // logical book name for identities and legacy matching.
    fun lab_identity_source(e: &LabExample) -> &string {
        if e.origin == "doc" || e.origin == "topic" {
            return "docs/doc.md"
        }
        return e.source
    }

    fun lab_key(catalog: &LabCatalog, e: &LabExample) -> string {
        if e.key.len != 0 {
            if catalog.keys.has(e.key) {
                cli_fatal((kc_english() ? "kontur self lab: duplicate identifier {e.key}" : "kontur self lab: повторный идентификатор {e.key}"))
            }
            return e.key.clone()
        }
        payload := "{lab_identity_source(e)}\n{e.anchor}\n{e.identity}\n{e.code}"
        base := "{e.origin}-{sh_hash(&payload):016x}"
        key := base.clone()
        count := 1
        for {
            i := catalog.keys.get(&key) or -1
            if i < 0 {
                break
            }
            previous := &catalog.examples[i]
            if previous.source != e.source || previous.anchor != e.anchor || previous.identity != e.identity || previous.code != e.code {
                cli_fatal((kc_english() ? "kontur self lab: duplicate identifier {key}" : "kontur self lab: повторный идентификатор {key}"))
            }
            count += 1
            key = "{base}-{count}"
        }
        return key
    }

    fun lab_add(catalog: *LabCatalog, e: LabExample) {
        if e.title.len == 0 {
            e.title = e.section.clone()
        }
        if e.kind.len == 0 {
            e.kind = "reference"
        }
        if e.availability.len == 0 {
            e.availability = e.kind == "reference" ? "reference" : "web"
        }
        if e.requirements.len == 0 {
            e.requirements = lab_requirements(&e)
        }
        if e.origin.len == 0 {
            e.origin = "doc"
        }
        e.key = lab_key(&catalog, &e)
        e.legacy = -1
        if e.tags.len == 0 {
            e.tags = lab_tags(&e.code, &e.group, &e.section, &e.anchor, &e.source, &e.identity)
        }
        catalog.keys[e.key.clone()] = catalog.examples.len
        catalog.represented[e.anchor.clone()] = true
        catalog.examples.push(e)
    }

    fun lab_directive(catalog: *LabCatalog, root: int, directive, group, section, anchor: &string) {
        if directive == "@methods" {
            methods := doc_methods(root)
            for i in 0..kc_jv_key(methods, -1) {
                key := tr_text(kc_jv_key(methods, i))
                code := tr_text(kc_jv_text(kc_jv_at(methods, i)))
                lab_add(*catalog, {group: group.clone(), section: section.clone(), title: key.clone(), code: code, kind: "run",
                    source: "docs/methods/examples.json", anchor: anchor.clone(), origin: "method", identity: key, line: 1})
            }
            return
        }
        errors := directive == "@errors"
        for fixture in doc_fixtures(root, errors ? u8('e') : u8('p')) {
            title := fixture.name.clone()
            if fixture.description.len > 0 {
                title.push(" — {fixture.description}")
            }
            lab_add(*catalog, {group: group.clone(), section: section.clone(), title: title,
                code: fixture.code.take(), kind: errors ? "error" : "panic", source: "tests/{fixture.name}",
                anchor: anchor.clone(), origin: "test", line: fixture.line, availability: fixture.availability.take(),
                requirements: fixture.requirements.take()})
        }
    }

    fun lab_doc_example(catalog: *LabCatalog, fence: &DocFence, group, section, anchor: &string) {
        ordinal := (catalog.ordinals.get(anchor) or 0) + 1
        catalog.ordinals[anchor.clone()] = ordinal
        title := section.clone()
        if ordinal > 1 {
            title.push(" ({ordinal})")
        }
        e := LabExample{group: group.clone(), section: section.clone(), title: title, code: "{fence.code}\n", kind: fence.mode.clone(),
            availability: fence.availability.clone(), requirements: fence.requirements.clone(), source: fence.source.clone(),
            anchor: anchor.clone(), origin: "doc", line: fence.line + 1}
        if fence.id.len > 0 {
            e.identity = fence.id.clone()
            e.key = "doc-id-{fence.id}"
        }
        lab_add(*catalog, e)
    }
}
