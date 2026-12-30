when build.os != "web" {
    struct LabChapter {
        group, section, anchor, text, source: string
        index: int
        ancestors: int[5]
    }

    fun lab_close_topic(catalog: *LabCatalog, chapter: *LabChapter) {
        if chapter.index >= 0 {
            catalog.topics[chapter.index].text = doc_trim(&chapter.text).clone()
        }
        chapter.text.clear()
    }

    fun lab_topic(catalog: *LabCatalog, chapter: *LabChapter, heading: &DocHeading, line: int) {
        lab_close_topic(*catalog, *chapter)
        if catalog.sections.has(heading.id) {
            cli_fatal((kc_english() ? "{chapter.source}:{line}: duplicate section {heading.id}" : "{chapter.source}:{line}: повторный раздел {heading.id}"))
        }
        parent: string
        level := heading.level - 1
        for level >= 2 {
            index := chapter.ancestors[level] - 1
            if index >= 0 {
                parent = catalog.topics[index].id.clone()
                catalog.topics[index].child = true
                break
            }
            level -= 1
        }
        for i in heading.level..5 {
            chapter.ancestors[i] = 0
        }
        chapter.index = catalog.topics.len
        chapter.ancestors[heading.level] = chapter.index + 1
        chapter.section = heading.title.clone()
        chapter.anchor = heading.id.clone()
        catalog.sections[heading.id.clone()] = chapter.index
        catalog.topics.push({id: heading.id.clone(), group: chapter.group.clone(), title: heading.title.clone(),
            parent: parent, line: line, level: heading.level, source: chapter.source.clone()})
    }

    fun lab_doc_catalog(root: int) -> LabCatalog {
        catalog: LabCatalog
        for page in &doc_book(root) {
            lines := sh_lines(asset_text(development_path(root, page.source)))
            chapter := LabChapter{index: -1, section: (kc_english() ? "Getting started" : "Начало"), anchor: "start", group: page.group.clone(), source: page.source.clone()}
            i := 0
            for i < lines.len {
                line := &lines[i]
                directive := doc_trim(line)
                if sh_starts(directive, "```") {
                    fence := doc_fence(&lines, i, page.source)
                    if fence.language == "k" || fence.language == "kontur" {
                        lab_doc_example(*catalog, &fence, &chapter.group, &chapter.section, &chapter.anchor)
                    }
                    i = fence.end + 1
                    continue
                }
                i += 1
                if sh_starts(line, "@group ") {
                    chapter.group = doc_trim(line[7..]).clone()
                    for level in 2..5 {
                        chapter.ancestors[level] = 0
                    }
                    continue
                }
                heading := doc_heading(line)
                if heading.level == 1 && catalog.topics.len == 0 {
                    heading = doc_intro()
                    if chapter.group.len == 0 {
                        chapter.group = (kc_english() ? "Getting started" : "Начало").clone()
                    }
                }
                if heading.level >= 2 {
                    lab_topic(*catalog, *chapter, &heading, i)
                    continue
                }
                if directive == "@methods" || directive == "@errors" || directive == "@panics" {
                    lab_directive(*catalog, root, directive, &chapter.group, &chapter.section, &chapter.anchor)
                } else if chapter.index >= 0 && !sh_starts(directive, ":::") {
                    chapter.text.push(line)
                    chapter.text.push("\n")
                }
            }
            lab_close_topic(*catalog, *chapter)
        }
        for j in 0..catalog.topics.len {
            t := &catalog.topics[j]
            tags := "{t.group} {t.title} {t.id} {t.text}"
            if !t.child && !catalog.represented.has(&t.id) {
                example := LabExample{group: t.group.clone(), section: t.title.clone(), kind: "reference", availability: "reference",
                    requirements: (kc_english() ? "Reference section." : "Справочный раздел документации."), source: t.source.clone(), anchor: t.id.clone(),
                    tags: tags.clone(), origin: "topic", line: t.line}
                lab_add(*catalog, example)
            }
            catalog.topics[j].tags = tags
        }
        return catalog
    }

    fun lab_directory(root: int) -> int {
        shared := package_child(kc_path_parent(root), "projects/kontur-lab")
        return kc_path_kind(shared) == 2 ? shared : package_child(root, "lab")
    }
}
