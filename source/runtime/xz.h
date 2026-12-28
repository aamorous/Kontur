/* Appended after the decoder inside generated C, only for import std:xz. */
static K_UNUSED k_Error k_xz_decode(k_str input, k_int limit, k_int k_xz_emb_dictionary, k_String *out) {
    if (limit < 0 || k_xz_emb_dictionary < 4096 || k_xz_emb_dictionary > 1073741824 ||
        (uint64_t)limit > SIZE_MAX || (uint64_t)input.len > SIZE_MAX)
        return k_error_from_str(K_STR("xz: invalid output or k_xz_emb_dictionary limit"));
    if (input.len < 12) return k_error_from_str(K_STR("xz: truncated stream"));
    struct k_xz_emb_xz_dec *decoder = k_xz_emb_xz_dec_init(k_xz_emb_XZ_DYNALLOC, (uint32_t)k_xz_emb_dictionary);
    if (!decoder) return k_error_from_str(K_STR("xz: decoder allocation failed"));
    struct k_xz_emb_xz_buf buffer = {input.ptr, 0, (size_t)input.len, NULL, 0, 0};
    k_String result = {0};
    u8 scratch[16384];
    enum k_xz_emb_xz_ret status = k_xz_emb_XZ_OK;
    const char *failure = NULL;
    for (;;) {
        size_t before = buffer.in_pos;
        buffer.out = scratch; buffer.out_pos = 0; buffer.out_size = sizeof scratch;
        status = k_xz_emb_xz_dec_run(decoder, &buffer);
        if ((uint64_t)buffer.out_pos > (uint64_t)(limit - result.len)) {
            failure = "xz: output limit exceeded"; break;
        }
        k_String_push(&result, (k_str){scratch, (k_int)buffer.out_pos});
        if (status == k_xz_emb_XZ_STREAM_END) {
            size_t padding = 0;
            while (buffer.in_pos < buffer.in_size && buffer.in[buffer.in_pos] == 0) { buffer.in_pos++; padding++; }
            if (padding % 4) { failure = "xz: invalid stream padding"; break; }
            if (buffer.in_pos == buffer.in_size) break;
            k_xz_emb_xz_dec_reset(decoder); continue;
        }
        if (status != k_xz_emb_XZ_OK || (before == buffer.in_pos && buffer.out_pos == 0)) {
            failure = status == k_xz_emb_XZ_MEMLIMIT_ERROR ? "xz: k_xz_emb_dictionary limit exceeded" :
                      status == k_xz_emb_XZ_MEM_ERROR ? "xz: decoder allocation failed" :
                      status == k_xz_emb_XZ_OPTIONS_ERROR || status == k_xz_emb_XZ_UNSUPPORTED_CHECK ? "xz: unsupported filter or integrity check" :
                      "xz: corrupt or truncated stream";
            break;
        }
    }
    k_xz_emb_xz_dec_end(decoder);
    if (failure) { k_String_drop(&result); return k_error_from_str(k_str_from_c((const u8 *)failure)); }
    k_String_drop(out); *out = result;
    return (k_Error){0};
}

/* The language API uses a tagged result; keep the native decoder status private. */
static K_UNUSED bool k_xz_decode_result(k_str input, k_int limit, k_int k_xz_emb_dictionary, k_String *out, k_String *failure) {
    return k_result_status(k_xz_decode(input, limit, k_xz_emb_dictionary, out), failure);
}

#undef k_xz_emb_ALIGN_BITS
#undef k_xz_emb_ALIGN_MASK
#undef k_xz_emb_ALIGN_SIZE
#undef k_xz_emb_BCJ_ARM
#undef k_xz_emb_BCJ_ARM64
#undef k_xz_emb_BCJ_ARMTHUMB
#undef k_xz_emb_BCJ_IA64
#undef k_xz_emb_BCJ_POWERPC
#undef k_xz_emb_BCJ_RISCV
#undef k_xz_emb_BCJ_SPARC
#undef k_xz_emb_BCJ_X86
#undef k_xz_emb_DEC_IS_DYNALLOC
#undef k_xz_emb_DEC_IS_MULTI
#undef k_xz_emb_DEC_IS_PREALLOC
#undef k_xz_emb_DEC_IS_SINGLE
#undef k_xz_emb_DICT_FLUSH_SUPPORTS_SKIPPING
#undef k_xz_emb_DIST_MODEL_END
#undef k_xz_emb_DIST_MODEL_START
#undef k_xz_emb_DIST_SLOTS
#undef k_xz_emb_DIST_SLOT_BITS
#undef k_xz_emb_DIST_STATES
#undef k_xz_emb_FOOTER_MAGIC
#undef k_xz_emb_FOOTER_MAGIC_SIZE
#undef k_xz_emb_FULL_DISTANCES
#undef k_xz_emb_FULL_DISTANCES_BITS
#undef k_xz_emb_HEADER_MAGIC
#undef k_xz_emb_HEADER_MAGIC_SIZE
#undef k_xz_emb_IS_CRC64
#undef k_xz_emb_LEN_HIGH_BITS
#undef k_xz_emb_LEN_HIGH_SYMBOLS
#undef k_xz_emb_LEN_LOW_BITS
#undef k_xz_emb_LEN_LOW_SYMBOLS
#undef k_xz_emb_LEN_MID_BITS
#undef k_xz_emb_LEN_MID_SYMBOLS
#undef k_xz_emb_LEN_SYMBOLS
#undef k_xz_emb_LITERAL_CODERS_MAX
#undef k_xz_emb_LITERAL_CODER_SIZE
#undef k_xz_emb_LIT_STATES
#undef k_xz_emb_LZMA_IN_REQUIRED
#undef k_xz_emb_MATCH_LEN_MAX
#undef k_xz_emb_MATCH_LEN_MIN
#undef k_xz_emb_POS_STATES_MAX
#undef k_xz_emb_PROBS_TOTAL
#undef k_xz_emb_RC_BIT_MODEL_TOTAL
#undef k_xz_emb_RC_BIT_MODEL_TOTAL_BITS
#undef k_xz_emb_RC_INIT_BYTES
#undef k_xz_emb_RC_MOVE_BITS
#undef k_xz_emb_RC_SHIFT_BITS
#undef k_xz_emb_RC_TOP_BITS
#undef k_xz_emb_RC_TOP_VALUE
#undef k_xz_emb_REPS
#undef k_xz_emb_SEQ_BLOCK_CHECK
#undef k_xz_emb_SEQ_BLOCK_HEADER
#undef k_xz_emb_SEQ_BLOCK_PADDING
#undef k_xz_emb_SEQ_BLOCK_START
#undef k_xz_emb_SEQ_BLOCK_UNCOMPRESS
#undef k_xz_emb_SEQ_COMPRESSED_0
#undef k_xz_emb_SEQ_COMPRESSED_1
#undef k_xz_emb_SEQ_CONTROL
#undef k_xz_emb_SEQ_COPY
#undef k_xz_emb_SEQ_INDEX
#undef k_xz_emb_SEQ_INDEX_COUNT
#undef k_xz_emb_SEQ_INDEX_CRC32
#undef k_xz_emb_SEQ_INDEX_PADDING
#undef k_xz_emb_SEQ_INDEX_UNCOMPRESSED
#undef k_xz_emb_SEQ_INDEX_UNPADDED
#undef k_xz_emb_SEQ_LZMA_PREPARE
#undef k_xz_emb_SEQ_LZMA_RUN
#undef k_xz_emb_SEQ_PROPERTIES
#undef k_xz_emb_SEQ_STREAM_FOOTER
#undef k_xz_emb_SEQ_STREAM_HEADER
#undef k_xz_emb_SEQ_STREAM_PADDING
#undef k_xz_emb_SEQ_UNCOMPRESSED_1
#undef k_xz_emb_SEQ_UNCOMPRESSED_2
#undef k_xz_emb_STATES
#undef k_xz_emb_STATE_LIT_LIT
#undef k_xz_emb_STATE_LIT_LONGREP
#undef k_xz_emb_STATE_LIT_MATCH
#undef k_xz_emb_STATE_LIT_SHORTREP
#undef k_xz_emb_STATE_MATCH_LIT
#undef k_xz_emb_STATE_MATCH_LIT_LIT
#undef k_xz_emb_STATE_NONLIT_MATCH
#undef k_xz_emb_STATE_NONLIT_REP
#undef k_xz_emb_STATE_REP_LIT
#undef k_xz_emb_STATE_REP_LIT_LIT
#undef k_xz_emb_STATE_SHORTREP_LIT
#undef k_xz_emb_STATE_SHORTREP_LIT_LIT
#undef k_xz_emb_STATIC_RW_DATA
#undef k_xz_emb_STREAM_HEADER_SIZE
#undef k_xz_emb_VLI_BYTES_MAX
#undef k_xz_emb_VLI_MAX
#undef k_xz_emb_VLI_UNKNOWN
#undef k_xz_emb_XZ_BUF_ERROR
#undef k_xz_emb_XZ_CHECK_CRC32
#undef k_xz_emb_XZ_CHECK_CRC64
#undef k_xz_emb_XZ_CHECK_MAX
#undef k_xz_emb_XZ_CHECK_NONE
#undef k_xz_emb_XZ_CHECK_SHA256
#undef k_xz_emb_XZ_CONFIG_H
#undef k_xz_emb_XZ_DATA_ERROR
#undef k_xz_emb_XZ_DEC_ANY_CHECK
#undef k_xz_emb_XZ_DEC_ARM
#undef k_xz_emb_XZ_DEC_ARM64
#undef k_xz_emb_XZ_DEC_ARMTHUMB
#undef k_xz_emb_XZ_DEC_BCJ
#undef k_xz_emb_XZ_DEC_CONCATENATED
#undef k_xz_emb_XZ_DEC_DYNALLOC
#undef k_xz_emb_XZ_DEC_IA64
#undef k_xz_emb_XZ_DEC_MICROLZMA
#undef k_xz_emb_XZ_DEC_POWERPC
#undef k_xz_emb_XZ_DEC_PREALLOC
#undef k_xz_emb_XZ_DEC_RISCV
#undef k_xz_emb_XZ_DEC_SINGLE
#undef k_xz_emb_XZ_DEC_SPARC
#undef k_xz_emb_XZ_DEC_X86
#undef k_xz_emb_XZ_DYNALLOC
#undef k_xz_emb_XZ_EXTERN
#undef k_xz_emb_XZ_FORMAT_ERROR
#undef k_xz_emb_XZ_H
#undef k_xz_emb_XZ_INTERNAL_CRC32
#undef k_xz_emb_XZ_INTERNAL_CRC64
#undef k_xz_emb_XZ_LZMA2_H
#undef k_xz_emb_XZ_MEMLIMIT_ERROR
#undef k_xz_emb_XZ_MEM_ERROR
#undef k_xz_emb_XZ_OK
#undef k_xz_emb_XZ_OPTIONS_ERROR
#undef k_xz_emb_XZ_PREALLOC
#undef k_xz_emb_XZ_PREBOOT
#undef k_xz_emb_XZ_PRIVATE_H
#undef k_xz_emb_XZ_SINGLE
#undef k_xz_emb_XZ_STREAM_END
#undef k_xz_emb_XZ_STREAM_H
#undef k_xz_emb_XZ_UNSUPPORTED_CHECK
#undef k_xz_emb_XZ_USE_CRC64
#undef k_xz_emb___always_inline
#undef k_xz_emb_bcj_apply
#undef k_xz_emb_bcj_arm
#undef k_xz_emb_bcj_arm64
#undef k_xz_emb_bcj_armthumb
#undef k_xz_emb_bcj_flush
#undef k_xz_emb_bcj_ia64
#undef k_xz_emb_bcj_powerpc
#undef k_xz_emb_bcj_riscv
#undef k_xz_emb_bcj_sparc
#undef k_xz_emb_bcj_x86
#undef k_xz_emb_bcj_x86_test_msbyte
#undef k_xz_emb_check_skip
#undef k_xz_emb_crc_validate
#undef k_xz_emb_dec_block
#undef k_xz_emb_dec_block_header
#undef k_xz_emb_dec_index
#undef k_xz_emb_dec_main
#undef k_xz_emb_dec_stream_footer
#undef k_xz_emb_dec_stream_header
#undef k_xz_emb_dec_vli
#undef k_xz_emb_dict_flush
#undef k_xz_emb_dict_get
#undef k_xz_emb_dict_has_space
#undef k_xz_emb_dict_limit
#undef k_xz_emb_dict_put
#undef k_xz_emb_dict_repeat
#undef k_xz_emb_dict_reset
#undef k_xz_emb_dict_uncompressed
#undef k_xz_emb_dictionary
#undef k_xz_emb_fallthrough
#undef k_xz_emb_fill_temp
#undef k_xz_emb_get_le32
#undef k_xz_emb_get_unaligned_be32
#undef k_xz_emb_get_unaligned_le32
#undef k_xz_emb_index_update
#undef k_xz_emb_is
#undef k_xz_emb_kfree
#undef k_xz_emb_kmalloc
#undef k_xz_emb_lzma2_dec
#undef k_xz_emb_lzma2_lzma
#undef k_xz_emb_lzma2_seq
#undef k_xz_emb_lzma_dec
#undef k_xz_emb_lzma_get_dist_state
#undef k_xz_emb_lzma_len
#undef k_xz_emb_lzma_len_dec
#undef k_xz_emb_lzma_literal
#undef k_xz_emb_lzma_literal_probs
#undef k_xz_emb_lzma_main
#undef k_xz_emb_lzma_match
#undef k_xz_emb_lzma_props
#undef k_xz_emb_lzma_rep_match
#undef k_xz_emb_lzma_reset
#undef k_xz_emb_lzma_state
#undef k_xz_emb_lzma_state_is_literal
#undef k_xz_emb_lzma_state_literal
#undef k_xz_emb_lzma_state_long_rep
#undef k_xz_emb_lzma_state_match
#undef k_xz_emb_lzma_state_short_rep
#undef k_xz_emb_memeq
#undef k_xz_emb_memzero
#undef k_xz_emb_min
#undef k_xz_emb_min_t
#undef k_xz_emb_name
#undef k_xz_emb_put_unaligned_be32
#undef k_xz_emb_put_unaligned_le32
#undef k_xz_emb_rc_bit
#undef k_xz_emb_rc_bittree
#undef k_xz_emb_rc_bittree_reverse
#undef k_xz_emb_rc_dec
#undef k_xz_emb_rc_direct
#undef k_xz_emb_rc_is_finished
#undef k_xz_emb_rc_limit_exceeded
#undef k_xz_emb_rc_normalize
#undef k_xz_emb_rc_read_init
#undef k_xz_emb_rc_reset
#undef k_xz_emb_to
#undef k_xz_emb_vfree
#undef k_xz_emb_vli_type
#undef k_xz_emb_vmalloc
#undef k_xz_emb_xz_buf
#undef k_xz_emb_xz_check
#undef k_xz_emb_xz_crc32
#undef k_xz_emb_xz_crc32_init
#undef k_xz_emb_xz_crc32_table
#undef k_xz_emb_xz_crc64
#undef k_xz_emb_xz_crc64_init
#undef k_xz_emb_xz_crc64_table
#undef k_xz_emb_xz_dec
#undef k_xz_emb_xz_dec_bcj
#undef k_xz_emb_xz_dec_bcj_create
#undef k_xz_emb_xz_dec_bcj_end
#undef k_xz_emb_xz_dec_bcj_reset
#undef k_xz_emb_xz_dec_bcj_run
#undef k_xz_emb_xz_dec_catrun
#undef k_xz_emb_xz_dec_end
#undef k_xz_emb_xz_dec_hash
#undef k_xz_emb_xz_dec_init
#undef k_xz_emb_xz_dec_lzma2
#undef k_xz_emb_xz_dec_lzma2_create
#undef k_xz_emb_xz_dec_lzma2_end
#undef k_xz_emb_xz_dec_lzma2_reset
#undef k_xz_emb_xz_dec_lzma2_run
#undef k_xz_emb_xz_dec_microlzma
#undef k_xz_emb_xz_dec_microlzma_alloc
#undef k_xz_emb_xz_dec_microlzma_end
#undef k_xz_emb_xz_dec_microlzma_reset
#undef k_xz_emb_xz_dec_microlzma_run
#undef k_xz_emb_xz_dec_reset
#undef k_xz_emb_xz_dec_run
#undef k_xz_emb_xz_mode
#undef k_xz_emb_xz_private
#undef k_xz_emb_xz_ret
