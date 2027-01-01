package font

import "std:embed"
import "std:math"
import "std:strings"
import "textgrid"

@test fun vector_fonts_require_the_glyph_locations_table() {
    data := embed.file("../../../assets/fonts/Inter-Medium.ttf")
    assert(vector_valid(&data))
    assert(!vector_valid(strings.replace(&data, "loca", "----")))
}

@test fun technical_glyphs_append_without_renumbering_earlier_atlases() -> void or string {
    basic := atlas_codes(false)
    extended := atlas_codes(true, false)
    technical := atlas_codes()
    assert(extended.len > basic.len && technical.len == extended.len + 5)
    for i, code in &basic {
        assert(code == extended[i])
    }
    legacy := "font 48 38 48 1024 1024 sdf extras extended\n".clone()
    for i, code in &extended {
        assert(code == technical[i])
        legacy.push("0 0 0 0 0 0 0\n")
    }
    old := atlas_glyphs(&legacy, 48, 1024, 1024)?
    for code in &"Δπν‑↻" {
        assert(!old.has(code))
    }
    for code in &"Ø≥≤←↓" {
        assert(old.has(code))
    }
    return ok
}

@test fun runtime_atlas_can_request_additional_scalars_without_outlines() -> void or string {
    data := embed.file("../../../assets/fonts/Inter-Medium.ttf")
    base := bake_data(data, 32, outlines: false)?
    extended := bake_data(data, 32, outlines: false, extra_glyphs: "©á©")?
    for code in &"©á" {
        assert(!base.glyphs.has(code))
        g := extended.glyphs.get(code) or return fail "missing requested glyph"
        assert(g.size.x > 0 && g.size.y > 0 && g.advance > 0)
    }
    assert(extended.glyphs.len == base.glyphs.len + 2)
    return ok
}

@test fun symbol_face_only_bakes_the_requested_alphabet_at_em_size() -> void or string {
    data := embed.file("../../../assets/fonts/Inter-Medium.ttf")
    face := bake_symbols_data(data, "A0A→", 88)?
    assert(face.glyphs.len == 3 && !face.glyphs.has('B') && face.glyphs.has('→'))
    assert(face.pixel_height / face.em_scale > 87.99 && face.pixel_height / face.em_scale < 88.01)
    assert(face.width == 1024 && face.height == 1024)
    return ok
}

@test fun sampled_distance_transform_matches_the_packed_inter_fields() -> void or string {
    // Runtime additions to a packed face must have the same coverage as
    // glyphs baked offline, including the outermost pixels and inner holes.
    packed := bake_inter_medium()?
    runtime := bake_data(embed.file("../../../assets/fonts/Inter-Medium.ttf"), 48)?
    for code in &"АБЖОёйцыЯaAgj8%#@—Ø≥√" {
        a := packed.glyphs.get(code) or return fail "missing packed glyph"
        b := runtime.glyphs.get(code) or return fail "missing runtime glyph"
        assert(a.size == b.size && a.offset == b.offset)
        ax, ay := int(a.uv.x * f32(packed.width)), int(a.uv.y * f32(packed.height))
        bx, by := int(b.uv.x * f32(runtime.width)), int(b.uv.y * f32(runtime.height))
        for y in 0..int(a.size.y) {
            for x in 0..int(a.size.x) {
                assert(packed.pixels[(ay + y) * packed.width + ax + x] == runtime.pixels[(by + y) * runtime.width + bx + x])
            }
        }
    }
    return ok
}

@test fun inter_faces_keep_physical_engineering_glyphs_in_the_runtime_atlas() -> void or string {
    for bytes in &list[string] {
        embed.file("../../../assets/fonts/Inter-Regular.ttf").clone(),
        embed.file("../../../assets/fonts/Inter-Medium.ttf").clone()
    } {
        f := bake_data(bytes, 48)?
        assert(f.width == 1024 && f.height == 1024)
        for code in &"Øø±°≤≥≠Ωμτφ←→↔√∞≈⁰⁴⁵⁶⁷⁸⁹⁻Δπν‑↻αβ₂₄‹›Éé÷↑↓" {
            g := f.glyphs.get(code) or return fail "missing physical Inter engineering glyph"
            assert(g.size.x > 0 && g.size.y > 0 && g.advance > 0)
            assert(g.uv.x + g.uv.w <= 1 && g.uv.y + g.uv.h <= 1)
        }
    }
    return ok
}

@test fun inter_interface_atlases_cover_every_runtime_glyph_at_launch() -> void or string {
    for medium in &{
        false, true
    } {
        source := medium ? embed.file("../../../assets/fonts/Inter-Medium.ttf") : embed.file("../../../assets/fonts/Inter-Regular.ttf")
        metrics := medium ? embed.file("../../../assets/fonts/Inter-Medium-atlas.txt") : embed.file("../../../assets/fonts/Inter-Regular-atlas.txt")
        png := medium ? embed.file("../../../assets/fonts/Inter-Medium-atlas.png") : embed.file("../../../assets/fonts/Inter-Regular-atlas.png")
        cached := bake_atlas_data(source, 48, png, metrics)?
        entries := atlas_glyphs(metrics, 48, cached.width, cached.height)?
        actual := bake_data(source, 48)?
        for code, g in &actual.glyphs {
            assert(entries.has(code))
            p := cached.glyphs.get(code) or return fail "missing interface glyph"
            assert(g.size == p.size && g.offset == p.offset && g.advance == p.advance && g.uv == p.uv)
        }
        assert(actual.pixels.len == cached.pixels.len)
        for i in 0..actual.pixels.len {
            assert(actual.pixels[i] == cached.pixels[i])
        }
    }
    return ok
}

@test fun extra_characters_keep_the_existing_atlas_and_ignore_duplicates() -> void or string {
    base := bake_inter_default()?
    face := bake_atlas_data(embed.file("../../../assets/fonts/Inter-Regular.ttf"), 48,
        embed.file("../../../assets/fonts/Inter-Regular-atlas.png"), embed.file("../../../assets/fonts/Inter-Regular-atlas.txt"), extra_glyphs: "©áłAł")?
    assert(face.width == base.width && face.height == base.height)
    assert(face.glyphs['A'].uv == base.glyphs['A'].uv)
    for code in &"©áł" {
        g := face.glyphs.get(code) or return fail "missing extra Inter glyph"
        assert(g.size.x > 0 && g.size.y > 0 && g.advance > 0)
        assert(g.uv != face.glyphs['?'].uv)
    }
    return ok
}

@test fun tall_gost_atlas_grows_only_as_needed_without_losing_existing_glyphs() -> void or string {
    f := bake_data(embed.file("../../../assets/fonts/opengost-type-a.ttf"), 64)?
    assert(f.width == 1024 && f.height == 2048)
    assert(f.pixels.len == f.width * f.height)
    for code in &"АЯМØ±⁴φτΩμ∞≤≥αβ₂₄⌀" {
        g := f.glyphs.get(code) or return fail "missing physical GOST glyph after atlas growth"
        assert(g.size.x > 0 && g.size.y > 0)
        assert(g.uv.x >= 0 && g.uv.y >= 0 && g.uv.x + g.uv.w <= 1 && g.uv.y + g.uv.h <= 1)
        assert(math.abs(g.uv.w * f32(f.width) - g.size.x) < 0.0001)
        assert(math.abs(g.uv.h * f32(f.height) - g.size.y) < 0.0001)
        x, y := int(g.uv.x * f32(f.width)), int(g.uv.y * f32(f.height))
        ink := false
        for yy in 0..int(g.size.y) {
            for xx in 0..int(g.size.x) {
                if f.pixels[(y + yy) * f.width + x + xx] > 128 {
                    ink = true
                }
            }
        }
        assert(ink)
    }
    return ok
}

@test fun real_fira_font_has_terminal_metrics_and_physical_glyphs() -> void or string {
    bytes := embed.file("../../../assets/fonts/FiraMono-Regular.otf")
    for dpi in &list[f32] {
        1, 1.25, 1.5, 2
    } {
        f := bake_bitmap_data(bytes, 18 * 1.2 * dpi)?
        g := textgrid.make(measure_em(&f, "M", 18).x, f.ascent / dpi, f.descent / dpi, f.line_height / dpi, f.underline_position / dpi, f.underline_thickness / dpi, dpi)
        assert(f.bitmap && math.abs(f.em_scale - 1.2) < 0.001)
        assert(math.abs(measure_em(&f, "error", 18).x - 54) < 0.001)
        for code in &"errorёж" {
            glyph := glyph(&f, code) or return fail "missing Fira glyph"
            assert(glyph.size.x > 0 && glyph.size.y > 0)
            assert(glyph.offset.x == math.round(glyph.offset.x) && glyph.offset.y == math.round(glyph.offset.y))
            assert(glyph.uv.x + glyph.uv.w <= 1 && glyph.uv.y + glyph.uv.h <= 1)
        }
        assert(math.abs(g.underline * dpi - math.round(g.underline * dpi)) < 0.001 && g.underline + g.thickness <= g.row)
        if dpi == 1 {
            assert(g.cell == 11 && g.row == 22 && g.baseline == 17 && g.underline == 18)
        }
        ink := false
        for coverage in &f.pixels {
            if coverage > 0 {
                ink = true
                break
            }
        }
        assert(ink)
    }
    return ok
}

@test fun terminal_atlas_matches_offline_sdf_and_grid_metrics() -> void or string {
    source := embed.file("../../../assets/fonts/FiraMono-Regular.otf")
    f := bake_atlas_data(source, 32, embed.file("../../../assets/fonts/FiraMono-Regular-atlas.png"),
        embed.file("../../../assets/fonts/FiraMono-Regular-atlas.txt"))?
    reference := bake_data(source, 32)?
    assert(f.pixels.len == reference.pixels.len)
    for i in 0..f.pixels.len {
        assert(f.pixels[i] == reference.pixels[i])
    }
    for code in &"ёжAÉé↑↓№╩" {
        a := glyph(&f, code) or return fail "missing packed glyph"
        b := glyph(&reference, code) or return fail "missing source glyph"
        assert(a.uv == b.uv && a.size == b.size && a.offset == b.offset && a.advance == b.advance)
    }
    return ok
}

@test fun fira_interface_atlas_contains_accented_names_and_both_tab_arrows() -> void or string {
    f := bake_data(embed.file("../../../assets/fonts/FiraMono-Regular.otf"), 32)?
    for code in &"Éé‹›" {
        g := f.glyphs.get(code) or return fail "missing Fira interface glyph"
        assert(g.size.x > 0 && g.size.y > 0 && g.advance > 0)
    }
    return ok
}

@test fun small_weight_increases_coverage_without_changing_text_metrics() {
    base: Face = {
        pixel_height: 64, em_scale: 1, width: 5, height: 1,
        pixels: {0, 125, 128, 252, 255}
    }
    base.glyphs['A'] = {advance: 32}
    heavier := weighted(&base, 0.01)
    assert(base.pixels[0] == 0 && base.pixels[2] == 128)
    assert(heavier.pixels[0] == 2 && heavier.pixels[2] == 130 && heavier.pixels[4] == 255)
    assert(heavier.width == base.width && heavier.height == base.height)
    assert(measure_em(&heavier, "AA", 12) == measure_em(&base, "AA", 12))
}

@test fun mixed_sizes_share_utf8_wrap_and_hit_positions() {
    face := Face{pixel_height: 20}
    face.glyphs['а'] = {advance: 10}
    face.glyphs['б'] = {advance: 10}
    face.glyphs['в'] = {advance: 10}
    sizes: list[SizeSpan] = {{first: 2, last: 4, height: 34}}
    plain, _ := wrap_line(&face, "абв", 0, 20, 25)
    end, next := wrap_line(&face, "абв", 0, 20, 25, &sizes)
    assert(plain == 4 && end == 2 && next == 2)
    assert(sized_line(&face, "абв", 0, 6, 20, &sizes) == vec2{37, 34})
    assert(sized_hit(&face, "абв", 0, 6, 20, 18, &sizes) == 2)
    assert(sized_hit(&face, "абв", 0, 6, 20, 19, &sizes) == 4)
}
