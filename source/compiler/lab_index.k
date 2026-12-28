when build.os != "web" {
    fun lab_member(json: *string, key, text: &string) {
        json.push(", \"{key}\": ")
        json.push(jv_quote(text, false))
    }

    fun lab_example_json(json, identity: *string, catalog: &LabCatalog, links: &LabLinks, i: int) {
        e := &catalog.examples[i]
        if i != 0 {
            json.push(", ")
        }
        json.push("{{\"key\": ")
        json.push(jv_quote(e.key, false))
        lab_member(*json, "group", e.group)
        lab_member(*json, "section", e.section)
        lab_member(*json, "title", e.title)
        lab_member(*json, "code", e.code)
        lab_member(*json, "kind", e.kind)
        lab_member(*json, "availability", e.availability)
        lab_member(*json, "requirements", e.requirements)
        lab_member(*json, "source", e.source)
        lab_member(*json, "anchor", e.anchor)
        lab_member(*json, "tags", e.tags)
        lab_member(*json, "origin", e.origin)
        related := links.first.get(e.anchor) or -1
        if related == i {
            related = links.second.get(e.anchor) or -1
        }
        if related >= 0 {
            lab_member(*json, "relatedKey", catalog.examples[related].key)
        } else {
            lab_member(*json, "relatedKey", "")
        }
        json.push(", \"line\": {e.line}, \"legacyIndex\": {e.legacy}}}")
        identity.push("{e.key}\n{e.code}\n{e.kind}\n{e.availability}\n{e.requirements}\n")
    }

    fun lab_index(catalog: &LabCatalog) -> string {
        identity, json: string
        json.push("// made by kontur self lab: not to be edited\nvar KONTUR_EXAMPLES = [")
        links := lab_links(catalog)
        for i in 0..catalog.examples.len {
            lab_example_json(*json, *identity, catalog, &links, i)
        }
        json.push("];\nvar KONTUR_EXAMPLE_ALIASES = {{")
        emitted: map[string, bool]
        for i in 0..catalog.aliases.len {
            alias := &catalog.aliases[i]
            if emitted.has(alias) {
                continue
            }
            if emitted.len != 0 {
                json.push(", ")
            }
            emitted[alias.clone()] = true
            json.push(jv_quote(alias, false))
            json.push(": ")
            json.push(jv_quote(catalog.targets[i], false))
        }
        json.push("}};\nvar KONTUR_TOPICS = [")
        for i in 0..catalog.topics.len {
            t := &catalog.topics[i]
            if i != 0 {
                json.push(", ")
            }
            json.push("{{\"id\": ")
            json.push(jv_quote(t.id, false))
            lab_member(*json, "group", t.group)
            lab_member(*json, "title", t.title)
            lab_member(*json, "parent", t.parent)
            lab_member(*json, "source", t.source)
            lab_member(*json, "text", t.text)
            lab_member(*json, "tags", t.tags)
            json.push(", \"line\": {t.line}}}")
            identity.push("{t.id}\n{t.text}\n")
        }
        json.push("];\nvar KONTUR_CATALOG_HASH = \"{sh_hash(&identity):016x}\";\n")
        return json
    }
}
