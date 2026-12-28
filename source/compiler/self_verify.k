    fun fixture_count() -> int {
        checks := fixture_scalars()
        checks += fixture_phi()
        checks += fixture_calls()
        checks += fixture_inline()
        checks += fixture_headers()
        checks += fixture_owners()
        checks += fixture_maps()
        checks += fixture_views()
        checks += fixture_view_loops()
        checks += kc_verify_memory_records()
        checks += kc_verify_record_text()
        checks += kc_verify_record_lists()
        checks += kc_verify_local_records()
        checks += kc_verify_record_transfers()
        checks += kc_verify_record_returns()
        checks += kc_verify_tagged_owners()
        checks += kc_verify_procedure_calls()
        checks += kc_verify_channel_views()
        checks += kc_verify_channel_owners()
        checks += kc_verify_task_owners()
        checks += kc_verify_detached_tasks()
        return checks
    }

    fun self_verify_ir() -> int {
        checks := fixture_count()
        cli_write("SSA verifier: {checks} checks passed\n")
        folds := verify_scalar_folds()
        cli_write("scalar folding: {folds} cases passed\n")
        guards := verify_guard_facts()
        cli_write("guard facts: {guards} graphs passed\n")
        kc_verify_shader_kernel()
        kc_verify_json_input()
        kc_verify_formatter()
        kc_verify_lsp_text()
        verify_toolchain()
        return 0
    }
