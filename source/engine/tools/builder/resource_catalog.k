// Resource metadata is generated from the staged bytes that will be delivered.
package builder

import "std:strings"
import "std:json"

const RESOURCE_CATALOG = "generated/assets.json"

struct CatalogEntry {
    name, sha256: string
    size: int
    late: bool
}

struct CatalogDocument {
    format: string
    version: int
    entries: list[CatalogEntry]
}

struct CatalogPlan {
    startup, late: list[string]
    catalog: string
}

file fun catalog_no_links(base, name: &string) -> bool {
    if is_link(base) {
        return false
    }
    path := base.clone()
    for part in &strings.split(name, "/") {
        path.push("/{part}")
        if is_link(&path) {
            return false
        }
    }
    return true
}

file fun catalog_late(pattern, name: &string) -> bool {
    parts := strings.split(pattern, "/")
    prefixes: list[string]
    for part in &strings.split(name, "/") {
        prefixes.push((part).clone())
        if glob_parts(*parts, *prefixes, 0, 0) {
            return true
        }
    }
    return false
}

// root_assets and out_assets are the asset directories themselves, not their
// parents. Call after stage_assets. startup includes the generated catalog;
// entries exclude it to avoid a self-referential checksum. Never move/remove
// late files: publish them beside the web output under assets/<name>.
fun catalog_build(root_assets, out_assets: &string, selected, late_patterns: &list[string]) -> CatalogPlan or string {
    source := real(root_assets)
    destination := real(out_assets)
    if source == "" || destination == "" || source == destination || strings.starts(&destination, "{source}/") || strings.starts(&source, "{destination}/") {
        return fail "asset catalog: source/output directories overlap"
    }
    document: CatalogDocument = {format: "kontur-assets-v1", version: 1}
    plan: CatalogPlan = {catalog: (RESOURCE_CATALOG).clone()}
    sorted := selected.clone()
    sort_strings(*sorted)
    seen: map[string, bool]
    pattern_matches: list[bool]
    for pattern in &late_patterns {
        if !safe_asset_pattern(pattern) {
            return fail "assets.late: unsafe pattern {pattern}"
        }
        pattern_matches.push(false)
    }
    for name in &sorted {
        if !safe_asset_pattern(name) || name == RESOURCE_CATALOG {
            return fail "asset catalog: unsafe or reserved name {name}"
        }
        if seen.has(name) {
            continue
        }
        seen[name] = true
        source_folder := root_assets.clone()
        if project_engine != "" && root_assets == app_assets_dir() && kind("{root_assets}/{name}") == 0 {
            source_folder = "{engine_dir()}/assets"
        }
        if prepared != "" && root_assets == app_assets_dir() && kind("{prepared}/assets/{name}") != 0 {
            source_folder = "{prepared}/assets"
        }
        original := "{source_folder}/{name}"
        staged := "{out_assets}/{name}"
        if kind(&staged) != 1 || !catalog_no_links(out_assets, name) || !strings.starts(real(&staged), "{destination}/") {
            return fail "asset catalog: missing, linked or escaping staged asset {name}"
        }
        if kind(&original) != 0 {
            if kind(&original) != 1 || !catalog_no_links(&source_folder, name) || !strings.starts(real(&original), "{real(&source_folder)}/") {
                return fail "asset catalog: linked or escaping source asset {name}"
            }
        } else if !strings.starts(name, "generated/") {
            return fail "asset catalog: missing source asset {name}"
        }
        size := file_size(&staged)
        if size < 0 {
            return fail "asset catalog: cannot stat {name}"
        }
        hash := digest(&staged)?
        late := false
        for i in 0..late_patterns.len {
            if catalog_late(late_patterns[i], name) {
                late = true
                pattern_matches[i] = true
            }
        }
        document.entries.push({name: name.clone(), sha256: hash, size: size, late: late})
        if late {
            plan.late.push(name.clone())
        } else {
            plan.startup.push(name.clone())
        }
    }
    for i in 0..late_patterns.len {
        if !pattern_matches[i] {
            return fail "assets.late: pattern matched no selected files: {late_patterns[i]}"
        }
    }
    text := json.encode(document)
    if text.len > 16777216 || document.entries.len > 100000 {
        return fail "asset catalog: metadata exceeds runtime limits"
    }
    if !catalog_no_links(out_assets, RESOURCE_CATALOG) || !catalog_no_links(out_assets, "{RESOURCE_CATALOG}.{pid()}.next") {
        return fail "asset catalog: linked catalog publication path"
    }
    mkdir("{out_assets}/generated")?
    atomic_write("{out_assets}/{RESOURCE_CATALOG}", &text)?
    plan.startup.push((RESOURCE_CATALOG).clone())
    sort_strings(*plan.startup)
    return ok plan
}

@test fun catalog_partitions_staged_assets_and_hashes_binary_payloads() -> void or string {
    discover_root()?
    folder := "{build_dir()}/resource-catalog-test-{pid()}"
    defer {
        _ = remove_tree(&folder)
    }
    mkdir("{folder}/source/late/глава")?
    mkdir("{folder}/staged/late/глава")?
    data := "bytes\0\xff"
    for base in &list[string] {
        "source", "staged"
    } {
        write("{folder}/{base}/start.txt", "start")?
        write("{folder}/{base}/late/глава/a b.bin", data)?
    }
    selected: list[string] = {"late/глава/a b.bin", "start.txt", "start.txt"}
    plan := catalog_build("{folder}/source", "{folder}/staged", &selected, {"late"})?
    assert(plan.catalog == RESOURCE_CATALOG && plan.startup.len == 2 && plan.late.len == 1)
    assert(plan.late[0] == "late/глава/a b.bin")
    document: CatalogDocument
    metadata := read("{folder}/staged/{plan.catalog}")?
    json.decode(metadata, *document)?
    assert(document.format == "kontur-assets-v1" && document.entries.len == 2)
    assert(document.entries[0].late && document.entries[0].size == data.len)
    expected := digest("{folder}/staged/late/глава/a b.bin")?
    assert(document.entries[0].sha256 == expected)
    assert(kind("{folder}/staged/late/глава/a b.bin") == 1)
    catalog_expect_failure(catalog_build("{folder}/source", "{folder}/staged", &selected, {"absent/**"}))
    catalog_expect_failure(catalog_build("{folder}/source", "{folder}/staged", {"../outside"}, {}))
    catalog_expect_failure(catalog_build("{folder}/source", "{folder}/staged", { (RESOURCE_CATALOG).clone()}, {}))
    mkdir("{folder}/staged/generated/atlas")?
    write("{folder}/staged/generated/atlas/page.png", "staged generated output")?
    selected.push("generated/atlas/page.png")
    generated := catalog_build("{folder}/source", "{folder}/staged", &selected, {"generated/atlas"})?
    assert(generated.late.len == 1 && generated.late[0] == "generated/atlas/page.png")
    empty := catalog_build("{folder}/source", "{folder}/staged", {}, {})?
    assert(empty.startup.len == 1 && empty.startup[0] == RESOURCE_CATALOG && empty.late.len == 0)
    when build.os != "windows" {
        linked := "{folder}/staged/generated/linked.bin"
        link: list[string] = {"ln", "-s", "{folder}/staged/start.txt", linked}
        run(*link, false)?
        catalog_expect_failure(catalog_build("{folder}/source", "{folder}/staged", {"generated/linked.bin"}, {}))
        pending := "{folder}/staged/{RESOURCE_CATALOG}.{pid()}.next"
        publication: list[string] = {"ln", "-s", "{folder}/staged/start.txt", (pending).clone()}
        run(*publication, false)?
        catalog_expect_failure(catalog_build("{folder}/source", "{folder}/staged", {"start.txt"}, {}))
        remove(&pending)?
    }
    return ok
}

fun catalog_expect_failure[T](result: T or string) {
    switch result_value in result {
    case ok:
        panic("invalid resource catalog unexpectedly succeeded")
    case fail:
        reason := result_value
        assert(reason.len > 0)
    }
}
