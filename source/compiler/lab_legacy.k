when build.os != "web" {
    // Keep draft links stable across moves between documentation sections.
    // Index matching source texts once, then resolve ties by their anchor.
    fun lab_legacy(root: int, catalog: *LabCatalog) {
        raw := asset_text(package_child(lab_directory(root), "assets/catalog-legacy.json"))
        entries := jv_get(jv_parse(&raw), "entries")
        if kc_jv_kind(entries) != 'a' {
            cli_fatal((kc_english() ? "lab/assets/catalog-legacy.json: expected an entries list" : "lab/assets/catalog-legacy.json: нужен список entries"))
        }
        index: map[string, int]
        next: list[int]
        for i in 0..catalog.examples.len {
            e := &catalog.examples[i]
            signature := "{e.origin}\n{lab_identity_source(e)}\n{e.code.len}\n{sh_hash(e.code):016x}"
            next.push(index.get(&signature) or -1)
            index[signature] = i
        }
        for i in 0..kc_jv_count(entries) {
            old := kc_jv_at(entries, i)
            hash := jv_text(old, "codeHash")
            origin := jv_text(old, "origin")
            source := jv_text(old, "source")
            anchor := jv_text(old, "anchor")
            bytes := jv_int(old, "codeBytes")
            signature := "{origin}\n{source}\n{bytes}\n{hash}"
            chosen, fallback, matches := -1, -1, 0
            j := index.get(&signature) or -1
            for j >= 0 {
                e := &catalog.examples[j]
                if e.legacy < 0 {
                    fallback = j
                    matches += 1
                    if e.anchor == anchor {
                        if chosen >= 0 {
                            key := jv_text(old, "legacyKey")
                            cli_fatal((kc_english() ? "lab/assets/catalog-legacy.json: ambiguous example {key}" : "lab/assets/catalog-legacy.json: неоднозначный пример {key}"))
                        }
                        chosen = j
                    }
                }
                j = next[j]
            }
            if chosen < 0 && matches == 1 {
                chosen = fallback
            }
            if chosen >= 0 {
                catalog.examples[chosen].legacy = jv_int(old, "legacyIndex")
                catalog.aliases.push(jv_text(old, "legacyKey"))
                catalog.targets.push(catalog.examples[chosen].key.clone())
            }
        }
    }

    struct LabLinks {
        first, second: map[string, int]
    }

    fun lab_links(catalog: &LabCatalog) -> LabLinks {
        links: LabLinks
        for i in 0..catalog.examples.len {
            e := &catalog.examples[i]
            if e.kind == "run" || e.kind == "check" {
                if !links.first.has(e.anchor) {
                    links.first[e.anchor.clone()] = i
                } else if !links.second.has(e.anchor) {
                    links.second[e.anchor.clone()] = i
                }
            }
        }
        return links
    }
}
