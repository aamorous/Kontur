when build.os != "web" {
    struct IrArtifact {
        certificate, hir, mir, optimized, code: int
    }

    fun ir_artifact(record: &CacheRecord) -> IrArtifact {
        // A build needs the certificate and generated C. Copy the other
        // fields only when a user has requested a textual IR dump.
        entry := IrArtifact{certificate: cache_copy(record.parts[0]), code: cache_copy(record.parts[4])}
        if ir_settings.stage != IrStage.None {
            entry.hir = cache_copy(record.parts[1])
            entry.mir = cache_copy(record.parts[2])
            entry.optimized = cache_copy(record.parts[3])
        }
        return entry
    }

    fun ir_load(key: int, region: bool = false) -> IrArtifact {
        if key == 0 {
            return IrArtifact{}
        }
        record: CacheRecord
        if !region && ir_pack.file != 0 {
            bytes := ir_pack.entries.get(tr_text(key)) or CachePart{}
            if bytes.size > 0 &&
            cache_decode(key, bytes, CacheLayout.Scalar, *record) {
                build_metrics.pack_hits += 1
                return ir_artifact(&record)
            }
        }
        path := cache_record_path(region ? "regions" : "functions", key)
        input := cache_open_text(path, region ? plan_limit : record_limit)
        if input == 0 {
            return IrArtifact{}
        }
        defer kc_drop_input(input)
        if !cache_decode(key, cache_bytes(input), region ? CacheLayout.Region : CacheLayout.Scalar, *record) {
            return IrArtifact{}
        }
        if region {
            return IrArtifact{certificate: cache_copy(record.parts[0]), code: cache_copy(record.parts[1])}
        }
        return ir_artifact(&record)
    }

    // A structured region is only restored for compilation. Text dumps
    // always traverse a fresh graph, so keep only the proof and rewrite
    // plan, bound to the typed HIR key in a separate record format.
    fun ir_save_plan(key, cert, code: int) {
        if key == 0 || cert == 0 || code == 0 {
            return
        }
        proof, size := kc_cv_text_size(cert), kc_cv_text_size(code)
        if proof == 0 || proof > cache_part_limit || size == 0 || size > cache_part_limit {
            return
        }
        record: CacheRecord
        record.parts[0] = CachePart{data: cert, size: proof}
        record.parts[1] = CachePart{data: code, size: size}
        header := cache_header(key, &record, CacheLayout.Region)
        cache_save_record(cache_record_path("regions", key), &header, &record, 2)
    }

    fun ir_save(key, cert, hir, raw, optimized, code: int) {
        if key == 0 {
            return
        }
        parts: int[5] = {cert, hir, raw, optimized, code}
        record: CacheRecord
        for i in 0..5 {
            size := kc_cv_text_size(parts[i])
            if size > cache_part_limit || (size == 0 && i != 0) {
                return
            }
            record.parts[i] = CachePart{data: parts[i], size: size}
        }
        header := cache_header(key, &record, CacheLayout.Scalar)
        if cache_pack_write(key, &header, &record) {
            return
        }
        cache_save_record(cache_record_path("functions", key), &header, &record, 5)
    }

    @safe extern fun kc_ir_fragments(procedure, key, helpers, body: int)

    fun ir_fragment_load(procedure, key: int) -> bool {
        kc_ir_fragments(procedure, key, 0, 0)
        input := cache_open_text(cache_record_path("fragments", key), fragment_limit + 128)
        if input == 0 {
            return false
        }
        defer kc_drop_input(input)
        record: CacheRecord
        if !cache_decode(key, cache_bytes(input), CacheLayout.Fragment, *record) {
            return false
        }
        kc_ir_fragments(procedure, key, cache_copy(record.parts[0]), cache_copy(record.parts[1]))
        return true
    }

    // A worker must publish the complete pair together. Read the two suffixes
    // only while the emitter buffers are stable, before appending more C.
    fun ir_fragment_save(key, output, first, helpers: int) {
        functions := kc_cp_helpers()
        body := kc_cp_length(output) - first
        size := kc_cp_length(functions) - helpers
        if first < 0 || helpers < 0 || size < 0 || body < 0 {
            cli_fatal("kontur: invalid fragment offset")
        }
        if body == 0 || body > fragment_limit || size > fragment_limit - body {
            return
        }
        record: CacheRecord
        record.parts[0] = CachePart{data: kc_ir_buffer_text(functions) + helpers, size: size}
        record.parts[1] = CachePart{data: kc_ir_buffer_text(output) + first, size: body}
        header := cache_header(key, &record, CacheLayout.Fragment)
        cache_save_record(cache_record_path("fragments", key), &header, &record, 2)
    }
}
