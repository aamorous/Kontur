/* XZ Embedded, 0BSD. See lang/docs/toolchain/VENDOR.md.
Copyright (C) The XZ Embedded authors and contributors

Permission to use, copy, modify, and/or distribute this
software for any purpose with or without fee is hereby granted.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL
WARRANTIES WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL
THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR
CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM
LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT,
NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN
CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

*/
/* XZ Embedded integration for std:xz. Upstream code: 0BSD, see COPYING.
 * This file also builds independently for native ABI/fuzz tests. */
#ifndef KONTUR_XZ_DECODER_INCLUDED
#define KONTUR_XZ_DECODER_INCLUDED 1
#include <stdint.h>
#include <stddef.h>
#define k_xz_emb_XZ_EXTERN static
#define k_xz_emb_XZ_USE_CRC64
#define k_xz_emb_XZ_DEC_X86
#define k_xz_emb_XZ_DEC_ARM
#define k_xz_emb_XZ_DEC_ARMTHUMB
#define k_xz_emb_XZ_DEC_ARM64
#define k_xz_emb_XZ_DEC_RISCV
#define k_xz_emb_XZ_DEC_POWERPC
#define k_xz_emb_XZ_DEC_IA64
#define k_xz_emb_XZ_DEC_SPARC
/* SPDX-License-Identifier: 0BSD */

/*
 * Private includes and definitions
 *
 * Author: Lasse Collin <lasse.collin@tukaani.org>
 */

#ifndef k_xz_emb_XZ_PRIVATE_H
#define k_xz_emb_XZ_PRIVATE_H

#ifdef __KERNEL__
#	include <linux/xz.h>
#	include <linux/kernel.h>
#	include <asm/unaligned.h>
	/* k_xz_emb_XZ_PREBOOT may be defined only via decompress_unxz.c. */
#	ifndef k_xz_emb_XZ_PREBOOT
#		include <linux/slab.h>
#		include <linux/k_xz_emb_vmalloc.h>
#		include <linux/string.h>
#		ifdef CONFIG_XZ_DEC_X86
#			define k_xz_emb_XZ_DEC_X86
#		endif
#		ifdef CONFIG_XZ_DEC_POWERPC
#			define k_xz_emb_XZ_DEC_POWERPC
#		endif
#		ifdef CONFIG_XZ_DEC_IA64
#			define k_xz_emb_XZ_DEC_IA64
#		endif
#		ifdef CONFIG_XZ_DEC_ARM
#			define k_xz_emb_XZ_DEC_ARM
#		endif
#		ifdef CONFIG_XZ_DEC_ARMTHUMB
#			define k_xz_emb_XZ_DEC_ARMTHUMB
#		endif
#		ifdef CONFIG_XZ_DEC_SPARC
#			define k_xz_emb_XZ_DEC_SPARC
#		endif
#		ifdef CONFIG_XZ_DEC_ARM64
#			define k_xz_emb_XZ_DEC_ARM64
#		endif
#		ifdef CONFIG_XZ_DEC_RISCV
#			define k_xz_emb_XZ_DEC_RISCV
#		endif
#		ifdef CONFIG_XZ_DEC_MICROLZMA
#			define k_xz_emb_XZ_DEC_MICROLZMA
#		endif
#		define k_xz_emb_memeq(a, b, size) (memcmp(a, b, size) == 0)
#		define k_xz_emb_memzero(buf, size) memset(buf, 0, size)
#	endif
#	define k_xz_emb_get_le32(p) le32_to_cpup((const uint32_t *)(p))
#else
	/*
	 * For userspace builds, use a separate header k_xz_emb_to define the required
	 * macros and functions. This makes it easier k_xz_emb_to adapt the code into
	 * different environments and avoids clutter in the Linux kernel tree.
	 */
/* SPDX-License-Identifier: 0BSD */

/*
 * Private includes and definitions for userspace use of XZ Embedded
 *
 * Author: Lasse Collin <lasse.collin@tukaani.org>
 */

#ifndef k_xz_emb_XZ_CONFIG_H
#define k_xz_emb_XZ_CONFIG_H

/* Uncomment k_xz_emb_to enable building of k_xz_emb_xz_dec_catrun(). */
/* #define k_xz_emb_XZ_DEC_CONCATENATED */

/* Uncomment k_xz_emb_to enable CRC64 support. */
/* #define k_xz_emb_XZ_USE_CRC64 */

/* Uncomment as needed k_xz_emb_to enable BCJ filter decoders. */
/* #define k_xz_emb_XZ_DEC_X86 */
/* #define k_xz_emb_XZ_DEC_ARM */
/* #define k_xz_emb_XZ_DEC_ARMTHUMB */
/* #define k_xz_emb_XZ_DEC_ARM64 */
/* #define k_xz_emb_XZ_DEC_RISCV */
/* #define k_xz_emb_XZ_DEC_POWERPC */
/* #define k_xz_emb_XZ_DEC_IA64 */
/* #define k_xz_emb_XZ_DEC_SPARC */

/*
 * Visual Studio 2013 update 2 supports only __inline, not inline.
 * MSVC v19.0 / VS 2015 and newer support both.
 */
#if defined(_MSC_VER) && _MSC_VER < 1900 && !defined(inline)
#	define inline __inline
#endif

#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
/* SPDX-License-Identifier: 0BSD */

/*
 * XZ decompressor
 *
 * Authors: Lasse Collin <lasse.collin@tukaani.org>
 *          Igor Pavlov <https://7-zip.org/>
 */

#ifndef k_xz_emb_XZ_H
#define k_xz_emb_XZ_H

#ifdef __KERNEL__
#	include <linux/stddef.h>
#	include <linux/types.h>
#else
#	include <stddef.h>
#	include <stdint.h>
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* In Linux, this k_xz_emb_is used k_xz_emb_to make extern functions static when needed. */
#ifndef k_xz_emb_XZ_EXTERN
#	define k_xz_emb_XZ_EXTERN extern
#endif

/**
 * enum k_xz_emb_xz_mode - Operation mode
 *
 * @k_xz_emb_XZ_SINGLE:              Single-call mode. This uses less RAM than
 *                          multi-call modes, because the LZMA2
 *                          k_xz_emb_dictionary doesn't need k_xz_emb_to be allocated as
 *                          part of the decoder state. All required data
 *                          structures are allocated at initialization,
 *                          so k_xz_emb_xz_dec_run() cannot return k_xz_emb_XZ_MEM_ERROR.
 * @k_xz_emb_XZ_PREALLOC:            Multi-call mode with preallocated LZMA2
 *                          k_xz_emb_dictionary buffer. All data structures are
 *                          allocated at initialization, so k_xz_emb_xz_dec_run()
 *                          cannot return k_xz_emb_XZ_MEM_ERROR.
 * @k_xz_emb_XZ_DYNALLOC:            Multi-call mode. The LZMA2 k_xz_emb_dictionary k_xz_emb_is
 *                          allocated once the required size has been
 *                          parsed from the stream headers. If the
 *                          allocation fails, k_xz_emb_xz_dec_run() will return
 *                          k_xz_emb_XZ_MEM_ERROR.
 *
 * It k_xz_emb_is possible k_xz_emb_to enable support only for a subset of the above
 * modes at compile time by defining k_xz_emb_XZ_DEC_SINGLE, k_xz_emb_XZ_DEC_PREALLOC,
 * or k_xz_emb_XZ_DEC_DYNALLOC. The k_xz_emb_xz_dec kernel module k_xz_emb_is always compiled
 * with support for all operation modes, but the preboot code may
 * be built with fewer features k_xz_emb_to minimize code size.
 */
enum k_xz_emb_xz_mode {
	k_xz_emb_XZ_SINGLE,
	k_xz_emb_XZ_PREALLOC,
	k_xz_emb_XZ_DYNALLOC
};

/**
 * enum k_xz_emb_xz_ret - Return codes
 * @k_xz_emb_XZ_OK:                  Everything k_xz_emb_is OK so far. More input or more
 *                          output space k_xz_emb_is required k_xz_emb_to continue. This
 *                          return code k_xz_emb_is possible only in multi-call mode
 *                          (k_xz_emb_XZ_PREALLOC or k_xz_emb_XZ_DYNALLOC).
 * @k_xz_emb_XZ_STREAM_END:          Operation finished successfully.
 * @k_xz_emb_XZ_UNSUPPORTED_CHECK:   Integrity check type k_xz_emb_is not supported. Decoding
 *                          k_xz_emb_is still possible in multi-call mode by simply
 *                          calling k_xz_emb_xz_dec_run() again.
 *                          Note that this return value k_xz_emb_is used only if
 *                          k_xz_emb_XZ_DEC_ANY_CHECK was defined at build time,
 *                          which k_xz_emb_is not used in the kernel. Unsupported
 *                          check types return k_xz_emb_XZ_OPTIONS_ERROR if
 *                          k_xz_emb_XZ_DEC_ANY_CHECK was not defined at build time.
 * @k_xz_emb_XZ_MEM_ERROR:           Allocating memory failed. This return code k_xz_emb_is
 *                          possible only if the decoder was initialized
 *                          with k_xz_emb_XZ_DYNALLOC. The amount of memory that was
 *                          tried k_xz_emb_to be allocated was no more than the
 *                          dict_max argument given k_xz_emb_to k_xz_emb_xz_dec_init().
 * @k_xz_emb_XZ_MEMLIMIT_ERROR:      A bigger LZMA2 k_xz_emb_dictionary would be needed than
 *                          allowed by the dict_max argument given k_xz_emb_to
 *                          k_xz_emb_xz_dec_init(). This return value k_xz_emb_is possible
 *                          only in multi-call mode (k_xz_emb_XZ_PREALLOC or
 *                          k_xz_emb_XZ_DYNALLOC); the single-call mode (k_xz_emb_XZ_SINGLE)
 *                          ignores the dict_max argument.
 * @k_xz_emb_XZ_FORMAT_ERROR:        File format was not recognized (wrong magic
 *                          bytes).
 * @k_xz_emb_XZ_OPTIONS_ERROR:       This implementation doesn't support the requested
 *                          compression options. In the decoder this means
 *                          that the header CRC32 matches, but the header
 *                          itself specifies something that we don't support.
 * @k_xz_emb_XZ_DATA_ERROR:          Compressed data k_xz_emb_is corrupt.
 * @k_xz_emb_XZ_BUF_ERROR:           Cannot make any progress. Details are slightly
 *                          different between multi-call and single-call
 *                          mode; more information below.
 *
 * In multi-call mode, k_xz_emb_XZ_BUF_ERROR k_xz_emb_is returned when two consecutive calls
 * k_xz_emb_to XZ code cannot consume any input and cannot produce any new output.
 * This happens when there k_xz_emb_is no new input available, or the output buffer
 * k_xz_emb_is full while at least one output byte k_xz_emb_is still pending. Assuming your
 * code k_xz_emb_is not buggy, you can get this error only when decoding a compressed
 * stream that k_xz_emb_is truncated or otherwise corrupt.
 *
 * In single-call mode, k_xz_emb_XZ_BUF_ERROR k_xz_emb_is returned only when the output buffer
 * k_xz_emb_is too small or the compressed input k_xz_emb_is corrupt in a way that makes the
 * decoder produce more output than the caller expected. When it k_xz_emb_is
 * (relatively) clear that the compressed input k_xz_emb_is truncated, k_xz_emb_XZ_DATA_ERROR
 * k_xz_emb_is used instead of k_xz_emb_XZ_BUF_ERROR.
 */
enum k_xz_emb_xz_ret {
	k_xz_emb_XZ_OK,
	k_xz_emb_XZ_STREAM_END,
	k_xz_emb_XZ_UNSUPPORTED_CHECK,
	k_xz_emb_XZ_MEM_ERROR,
	k_xz_emb_XZ_MEMLIMIT_ERROR,
	k_xz_emb_XZ_FORMAT_ERROR,
	k_xz_emb_XZ_OPTIONS_ERROR,
	k_xz_emb_XZ_DATA_ERROR,
	k_xz_emb_XZ_BUF_ERROR
};

/**
 * struct k_xz_emb_xz_buf - Passing input and output buffers k_xz_emb_to XZ code
 * @in:         Beginning of the input buffer. This may be NULL if and only
 *              if in_pos k_xz_emb_is equal k_xz_emb_to in_size.
 * @in_pos:     Current position in the input buffer. This must not exceed
 *              in_size.
 * @in_size:    Size of the input buffer
 * @out:        Beginning of the output buffer. This may be NULL if and only
 *              if out_pos k_xz_emb_is equal k_xz_emb_to out_size.
 * @out_pos:    Current position in the output buffer. This must not exceed
 *              out_size.
 * @out_size:   Size of the output buffer
 *
 * Only the contents of the output buffer from out[out_pos] onward, and
 * the variables in_pos and out_pos are modified by the XZ code.
 */
struct k_xz_emb_xz_buf {
	const uint8_t *in;
	size_t in_pos;
	size_t in_size;

	uint8_t *out;
	size_t out_pos;
	size_t out_size;
};

/**
 * struct k_xz_emb_xz_dec - Opaque type k_xz_emb_to hold the XZ decoder state
 */
struct k_xz_emb_xz_dec;

/**
 * k_xz_emb_xz_dec_init() - Allocate and initialize a XZ decoder state
 * @mode:       Operation mode
 * @dict_max:   Maximum size of the LZMA2 k_xz_emb_dictionary (history buffer) for
 *              multi-call decoding. This k_xz_emb_is ignored in single-call mode
 *              (mode == k_xz_emb_XZ_SINGLE). LZMA2 k_xz_emb_dictionary k_xz_emb_is always 2^n bytes
 *              or 2^n + 2^(n-1) bytes (the latter sizes are less common
 *              in practice), so other values for dict_max don't make sense.
 *              In the kernel, k_xz_emb_dictionary sizes of 64 KiB, 128 KiB, 256 KiB,
 *              512 KiB, and 1 MiB are probably the only reasonable values,
 *              except for kernel and initramfs images where a bigger
 *              k_xz_emb_dictionary can be fine and useful.
 *
 * Single-call mode (k_xz_emb_XZ_SINGLE): k_xz_emb_xz_dec_run() decodes the whole stream at
 * once. The caller must provide enough output space or the decoding will
 * fail. The output space k_xz_emb_is used as the k_xz_emb_dictionary buffer, which k_xz_emb_is why
 * there k_xz_emb_is no need k_xz_emb_to allocate the k_xz_emb_dictionary as part of the decoder's
 * internal state.
 *
 * Because the output buffer k_xz_emb_is used as the workspace, streams encoded using
 * a big k_xz_emb_dictionary are not a problem in single-call mode. It k_xz_emb_is enough that
 * the output buffer k_xz_emb_is big enough k_xz_emb_to hold the actual uncompressed data; it
 * can be smaller than the k_xz_emb_dictionary size stored in the stream headers.
 *
 * Multi-call mode with preallocated k_xz_emb_dictionary (k_xz_emb_XZ_PREALLOC): dict_max bytes
 * of memory k_xz_emb_is preallocated for the LZMA2 k_xz_emb_dictionary. This way there k_xz_emb_is no
 * risk that k_xz_emb_xz_dec_run() could run out of memory, since k_xz_emb_xz_dec_run() will
 * never allocate any memory. Instead, if the preallocated k_xz_emb_dictionary k_xz_emb_is too
 * small for decoding the given input stream, k_xz_emb_xz_dec_run() will return
 * k_xz_emb_XZ_MEMLIMIT_ERROR. Thus, it k_xz_emb_is important k_xz_emb_to know what kind of data will be
 * decoded k_xz_emb_to avoid allocating excessive amount of memory for the k_xz_emb_dictionary.
 *
 * Multi-call mode with dynamically allocated k_xz_emb_dictionary (k_xz_emb_XZ_DYNALLOC):
 * dict_max specifies the maximum allowed k_xz_emb_dictionary size that k_xz_emb_xz_dec_run()
 * may allocate once it has parsed the k_xz_emb_dictionary size from the stream
 * headers. This way excessive allocations can be avoided while still
 * limiting the maximum memory usage k_xz_emb_to a sane value k_xz_emb_to prevent running the
 * system out of memory when decompressing streams from untrusted sources.
 *
 * On success, k_xz_emb_xz_dec_init() returns a pointer k_xz_emb_to struct k_xz_emb_xz_dec, which k_xz_emb_is
 * ready k_xz_emb_to be used with k_xz_emb_xz_dec_run(). If memory allocation fails,
 * k_xz_emb_xz_dec_init() returns NULL.
 */
k_xz_emb_XZ_EXTERN struct k_xz_emb_xz_dec *k_xz_emb_xz_dec_init(enum k_xz_emb_xz_mode mode, uint32_t dict_max);

/**
 * k_xz_emb_xz_dec_run() - Run the XZ decoder for a single XZ stream
 * @s:          Decoder state allocated using k_xz_emb_xz_dec_init()
 * @b:          Input and output buffers
 *
 * The possible return values depend on build options and operation mode.
 * See enum k_xz_emb_xz_ret for details.
 *
 * Note that if an error occurs in single-call mode (return value k_xz_emb_is not
 * k_xz_emb_XZ_STREAM_END), b->in_pos and b->out_pos are not modified and the
 * contents of the output buffer from b->out[b->out_pos] onward are
 * undefined. This k_xz_emb_is true even after k_xz_emb_XZ_BUF_ERROR, because with some filter
 * chains, there may be a second pass over the output buffer, and this pass
 * cannot be properly done if the output buffer k_xz_emb_is truncated. Thus, you
 * cannot give the single-call decoder a too small buffer and then expect k_xz_emb_to
 * get that amount valid data from the beginning of the stream. You must use
 * the multi-call decoder if you don't want k_xz_emb_to uncompress the whole stream.
 *
 * Use k_xz_emb_xz_dec_run() when XZ data k_xz_emb_is stored inside some other file format.
 * The decoding will stop after one XZ stream has been decompressed. To
 * decompress regular .xz files which might have multiple concatenated
 * streams, use k_xz_emb_xz_dec_catrun() instead.
 */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_run(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b);

/**
 * k_xz_emb_xz_dec_catrun() - Run the XZ decoder with support for concatenated streams
 * @s:          Decoder state allocated using k_xz_emb_xz_dec_init()
 * @b:          Input and output buffers
 * @finish:     This k_xz_emb_is an int instead of bool k_xz_emb_to avoid requiring stdbool.h.
 *              As long as more input might be coming, finish must be false.
 *              When the caller knows that it has provided all the input k_xz_emb_to
 *              the decoder (some possibly still in b->in), it must set finish
 *              k_xz_emb_to true. Only when finish k_xz_emb_is true can this function return
 *              k_xz_emb_XZ_STREAM_END k_xz_emb_to indicate successful decompression of the
 *              file. In single-call mode (k_xz_emb_XZ_SINGLE) finish k_xz_emb_is assumed k_xz_emb_to
 *              always be true; the caller-provided value k_xz_emb_is ignored.
 *
 * This k_xz_emb_is like k_xz_emb_xz_dec_run() except that this makes it easy k_xz_emb_to decode .xz
 * files with multiple streams (multiple .xz files concatenated as k_xz_emb_is).
 * The rarely-used Stream Padding feature k_xz_emb_is supported too, that k_xz_emb_is, there
 * can be null bytes after or between the streams. The number of null bytes
 * must be a multiple of four.
 *
 * When finish k_xz_emb_is false and b->in_pos == b->in_size, it k_xz_emb_is possible that
 * k_xz_emb_XZ_BUF_ERROR isn't returned even when no progress k_xz_emb_is possible (k_xz_emb_XZ_OK k_xz_emb_is
 * returned instead). This shouldn't matter because in this situation a
 * reasonable caller will attempt k_xz_emb_to provide more input or set finish k_xz_emb_to
 * true for the next k_xz_emb_xz_dec_catrun() call anyway.
 *
 * For any struct k_xz_emb_xz_dec that has been initialized for multi-call mode:
 * Once decoding has been started with k_xz_emb_xz_dec_run() or k_xz_emb_xz_dec_catrun(),
 * the same function must be used until k_xz_emb_xz_dec_reset() or k_xz_emb_xz_dec_end().
 * Switching between the two decoding functions without resetting results
 * in undefined behavior.
 *
 * k_xz_emb_xz_dec_catrun() k_xz_emb_is only available if k_xz_emb_XZ_DEC_CONCATENATED was defined
 * at compile time.
 */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_catrun(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b,
				    int finish);

/**
 * k_xz_emb_xz_dec_reset() - Reset an already allocated decoder state
 * @s:          Decoder state allocated using k_xz_emb_xz_dec_init()
 *
 * This function can be used k_xz_emb_to reset the multi-call decoder state without
 * freeing and reallocating memory with k_xz_emb_xz_dec_end() and k_xz_emb_xz_dec_init().
 *
 * In single-call mode, k_xz_emb_xz_dec_reset() k_xz_emb_is always called in the beginning of
 * k_xz_emb_xz_dec_run(). Thus, explicit call k_xz_emb_to k_xz_emb_xz_dec_reset() k_xz_emb_is useful only in
 * multi-call mode.
 */
k_xz_emb_XZ_EXTERN void k_xz_emb_xz_dec_reset(struct k_xz_emb_xz_dec *s);

/**
 * k_xz_emb_xz_dec_end() - Free the memory allocated for the decoder state
 * @s:          Decoder state allocated using k_xz_emb_xz_dec_init(). If s k_xz_emb_is NULL,
 *              this function does nothing.
 */
k_xz_emb_XZ_EXTERN void k_xz_emb_xz_dec_end(struct k_xz_emb_xz_dec *s);

/*
 * Decompressor for MicroLZMA, an LZMA variant with a very minimal header.
 * See k_xz_emb_xz_dec_microlzma_alloc() below for details.
 *
 * These functions aren't used or available in preboot code and thus aren't
 * marked with k_xz_emb_XZ_EXTERN. This avoids warnings about static functions that
 * are never defined.
 */
/**
 * struct k_xz_emb_xz_dec_microlzma - Opaque type k_xz_emb_to hold the MicroLZMA decoder state
 */
struct k_xz_emb_xz_dec_microlzma;

/**
 * k_xz_emb_xz_dec_microlzma_alloc() - Allocate memory for the MicroLZMA decoder
 * @mode        k_xz_emb_XZ_SINGLE or k_xz_emb_XZ_PREALLOC
 * @dict_size   LZMA k_xz_emb_dictionary size. This must be at least 4 KiB and
 *              at most 3 GiB.
 *
 * In contrast k_xz_emb_to k_xz_emb_xz_dec_init(), this function only allocates the memory
 * and remembers the k_xz_emb_dictionary size. k_xz_emb_xz_dec_microlzma_reset() must be used
 * before calling k_xz_emb_xz_dec_microlzma_run().
 *
 * The amount of allocated memory k_xz_emb_is a little less than 30 KiB with k_xz_emb_XZ_SINGLE.
 * With k_xz_emb_XZ_PREALLOC also a k_xz_emb_dictionary buffer of dict_size bytes k_xz_emb_is allocated.
 *
 * On success, k_xz_emb_xz_dec_microlzma_alloc() returns a pointer k_xz_emb_to
 * struct k_xz_emb_xz_dec_microlzma. If memory allocation fails or
 * dict_size k_xz_emb_is invalid, NULL k_xz_emb_is returned.
 *
 * The compressed format supported by this decoder k_xz_emb_is a raw LZMA stream
 * whose first byte (always 0x00) has been replaced with bitwise-negation
 * of the LZMA properties (lc/lp/pb) byte. For example, if lc/lp/pb k_xz_emb_is
 * 3/0/2, the first byte k_xz_emb_is 0xA2. This way the first byte can never be 0x00.
 * Just like with LZMA2, lc + lp <= 4 must be true. The LZMA end-of-stream
 * marker must not be used. The unused values are reserved for future use.
 * This MicroLZMA header format was created for use in EROFS but may be used
 * by others too.
 */
extern struct k_xz_emb_xz_dec_microlzma *k_xz_emb_xz_dec_microlzma_alloc(enum k_xz_emb_xz_mode mode,
						       uint32_t dict_size);

/**
 * k_xz_emb_xz_dec_microlzma_reset() - Reset the MicroLZMA decoder state
 * @s           Decoder state allocated using k_xz_emb_xz_dec_microlzma_alloc()
 * @comp_size   Compressed size of the input stream
 * @uncomp_size Uncompressed size of the input stream. A value smaller
 *              than the real uncompressed size of the input stream can
 *              be specified if uncomp_size_is_exact k_xz_emb_is set k_xz_emb_to false.
 *              uncomp_size can never be set k_xz_emb_to a value larger than the
 *              expected real uncompressed size because it would eventually
 *              result in k_xz_emb_XZ_DATA_ERROR.
 * @uncomp_size_is_exact  This k_xz_emb_is an int instead of bool k_xz_emb_to avoid
 *              requiring stdbool.h. This should normally be set k_xz_emb_to true.
 *              When this k_xz_emb_is set k_xz_emb_to false, error detection k_xz_emb_is weaker.
 */
extern void k_xz_emb_xz_dec_microlzma_reset(struct k_xz_emb_xz_dec_microlzma *s,
				   uint32_t comp_size, uint32_t uncomp_size,
				   int uncomp_size_is_exact);

/**
 * k_xz_emb_xz_dec_microlzma_run() - Run the MicroLZMA decoder
 * @s           Decoder state initialized using k_xz_emb_xz_dec_microlzma_reset()
 * @b:          Input and output buffers
 *
 * This works similarly k_xz_emb_to k_xz_emb_xz_dec_run() with a few important differences.
 * Only the differences are documented here.
 *
 * The only possible return values are k_xz_emb_XZ_OK, k_xz_emb_XZ_STREAM_END, and
 * k_xz_emb_XZ_DATA_ERROR. This function cannot return k_xz_emb_XZ_BUF_ERROR: if no progress
 * k_xz_emb_is possible due k_xz_emb_to lack of input data or output space, this function will
 * keep returning k_xz_emb_XZ_OK. Thus, the calling code must be written so that it
 * will eventually provide input and output space matching (or exceeding)
 * comp_size and uncomp_size arguments given k_xz_emb_to k_xz_emb_xz_dec_microlzma_reset().
 * If the caller cannot do this (for example, if the input file k_xz_emb_is truncated
 * or otherwise corrupt), the caller must detect this error by itself k_xz_emb_to
 * avoid an infinite loop.
 *
 * If the compressed data seems k_xz_emb_to be corrupt, k_xz_emb_XZ_DATA_ERROR k_xz_emb_is returned.
 * This can happen also when incorrect k_xz_emb_dictionary, uncompressed, or
 * compressed sizes have been specified.
 *
 * With k_xz_emb_XZ_PREALLOC only: As an extra feature, b->out may be NULL k_xz_emb_to skip over
 * uncompressed data. This way the caller doesn't need k_xz_emb_to provide a temporary
 * output buffer for the bytes that will be ignored.
 *
 * With k_xz_emb_XZ_SINGLE only: In contrast k_xz_emb_to k_xz_emb_xz_dec_run(), the return value k_xz_emb_XZ_OK
 * k_xz_emb_is also possible and thus k_xz_emb_XZ_SINGLE k_xz_emb_is actually a limited multi-call mode.
 * After k_xz_emb_XZ_OK the bytes decoded so far may be read from the output buffer.
 * It k_xz_emb_is possible k_xz_emb_to continue decoding but the variables b->out and b->out_pos
 * MUST NOT be changed by the caller. Increasing the value of b->out_size k_xz_emb_is
 * allowed k_xz_emb_to make more output space available; one doesn't need k_xz_emb_to provide
 * space for the whole uncompressed data on the first call. The input buffer
 * may be changed normally like with k_xz_emb_XZ_PREALLOC. This way input data can be
 * provided from non-contiguous memory.
 */
extern enum k_xz_emb_xz_ret k_xz_emb_xz_dec_microlzma_run(struct k_xz_emb_xz_dec_microlzma *s,
					struct k_xz_emb_xz_buf *b);

/**
 * k_xz_emb_xz_dec_microlzma_end() - Free the memory allocated for the decoder state
 * @s:          Decoder state allocated using k_xz_emb_xz_dec_microlzma_alloc().
 *              If s k_xz_emb_is NULL, this function does nothing.
 */
extern void k_xz_emb_xz_dec_microlzma_end(struct k_xz_emb_xz_dec_microlzma *s);

/*
 * Standalone build (userspace build or in-kernel build for boot time use)
 * needs a CRC32 implementation. For normal in-kernel use, kernel's own
 * CRC32 module k_xz_emb_is used instead, and users of this module don't need k_xz_emb_to
 * care about the functions below.
 */
#ifndef k_xz_emb_XZ_INTERNAL_CRC32
#	ifdef __KERNEL__
#		define k_xz_emb_XZ_INTERNAL_CRC32 0
#	else
#		define k_xz_emb_XZ_INTERNAL_CRC32 1
#	endif
#endif

/*
 * If CRC64 support has been enabled with k_xz_emb_XZ_USE_CRC64, a CRC64
 * implementation k_xz_emb_is needed too.
 */
#ifndef k_xz_emb_XZ_USE_CRC64
#	undef k_xz_emb_XZ_INTERNAL_CRC64
#	define k_xz_emb_XZ_INTERNAL_CRC64 0
#endif
#ifndef k_xz_emb_XZ_INTERNAL_CRC64
#	ifdef __KERNEL__
#		error Using CRC64 in the kernel has not been implemented.
#	else
#		define k_xz_emb_XZ_INTERNAL_CRC64 1
#	endif
#endif

#if k_xz_emb_XZ_INTERNAL_CRC32
/*
 * This must be called before any other xz_* function k_xz_emb_to initialize
 * the CRC32 lookup table.
 */
k_xz_emb_XZ_EXTERN void k_xz_emb_xz_crc32_init(void);

/*
 * Update CRC32 value using the polynomial from IEEE-802.3. To start a new
 * calculation, the third argument must be zero. To continue the calculation,
 * the previously returned value k_xz_emb_is passed as the third argument.
 */
k_xz_emb_XZ_EXTERN uint32_t k_xz_emb_xz_crc32(const uint8_t *buf, size_t size, uint32_t crc);
#endif

#if k_xz_emb_XZ_INTERNAL_CRC64
/*
 * This must be called before any other xz_* function (except k_xz_emb_xz_crc32_init())
 * k_xz_emb_to initialize the CRC64 lookup table.
 */
k_xz_emb_XZ_EXTERN void k_xz_emb_xz_crc64_init(void);

/*
 * Update CRC64 value using the polynomial from ECMA-182. To start a new
 * calculation, the third argument must be zero. To continue the calculation,
 * the previously returned value k_xz_emb_is passed as the third argument.
 */
k_xz_emb_XZ_EXTERN uint64_t k_xz_emb_xz_crc64(const uint8_t *buf, size_t size, uint64_t crc);
#endif

#ifdef __cplusplus
}
#endif

#endif


#define k_xz_emb_kmalloc(size, flags) malloc(size)
#define k_xz_emb_kfree(ptr) free(ptr)
#define k_xz_emb_vmalloc(size) malloc(size)
#define k_xz_emb_vfree(ptr) free(ptr)

#define k_xz_emb_memeq(a, b, size) (memcmp(a, b, size) == 0)
#define k_xz_emb_memzero(buf, size) memset(buf, 0, size)

#ifndef k_xz_emb_min
#	define k_xz_emb_min(x, y) ((x) < (y) ? (x) : (y))
#endif
#define k_xz_emb_min_t(type, x, y) k_xz_emb_min(x, y)

#ifndef k_xz_emb_fallthrough
#	if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 202000
#		define k_xz_emb_fallthrough [[fallthrough]]
#	elif defined(__GNUC__) && __GNUC__ >= 7
#		define k_xz_emb_fallthrough __attribute__((__fallthrough__))
#	else
#		define k_xz_emb_fallthrough do {} while (0)
#	endif
#endif

/*
 * Some functions have been marked with k_xz_emb___always_inline k_xz_emb_to keep the
 * performance reasonable even when the compiler k_xz_emb_is optimizing for
 * small code size. You may be able k_xz_emb_to save a few bytes by #defining
 * k_xz_emb___always_inline k_xz_emb_to plain inline, but don't complain if the code
 * becomes slow.
 *
 * NOTE: System headers on GNU/Linux may #define this macro already,
 * so if you want k_xz_emb_to change it, you need k_xz_emb_to #undef it first.
 */
#ifndef k_xz_emb___always_inline
#	ifdef __GNUC__
#		define k_xz_emb___always_inline \
			inline __attribute__((__always_inline__))
#	else
#		define k_xz_emb___always_inline inline
#	endif
#endif

/* Inline functions k_xz_emb_to access unaligned unsigned 32-bit integers */
#ifndef k_xz_emb_get_unaligned_le32
static inline uint32_t k_xz_emb_get_unaligned_le32(const uint8_t *buf)
{
	return (uint32_t)buf[0]
			| ((uint32_t)buf[1] << 8)
			| ((uint32_t)buf[2] << 16)
			| ((uint32_t)buf[3] << 24);
}
#endif

#ifndef k_xz_emb_get_unaligned_be32
static inline uint32_t k_xz_emb_get_unaligned_be32(const uint8_t *buf)
{
	return ((uint32_t)buf[0] << 24)
			| ((uint32_t)buf[1] << 16)
			| ((uint32_t)buf[2] << 8)
			| (uint32_t)buf[3];
}
#endif

#ifndef k_xz_emb_put_unaligned_le32
static inline void k_xz_emb_put_unaligned_le32(uint32_t val, uint8_t *buf)
{
	buf[0] = (uint8_t)val;
	buf[1] = (uint8_t)(val >> 8);
	buf[2] = (uint8_t)(val >> 16);
	buf[3] = (uint8_t)(val >> 24);
}
#endif

#ifndef k_xz_emb_put_unaligned_be32
static inline void k_xz_emb_put_unaligned_be32(uint32_t val, uint8_t *buf)
{
	buf[0] = (uint8_t)(val >> 24);
	buf[1] = (uint8_t)(val >> 16);
	buf[2] = (uint8_t)(val >> 8);
	buf[3] = (uint8_t)val;
}
#endif

/*
 * Use k_xz_emb_get_unaligned_le32() also for aligned access for simplicity. On
 * little endian systems, #define k_xz_emb_get_le32(ptr) (*(const uint32_t *)(ptr))
 * could save a few bytes in code size.
 */
#ifndef k_xz_emb_get_le32
#	define k_xz_emb_get_le32 k_xz_emb_get_unaligned_le32
#endif

#endif

#endif

/* If no specific decoding mode k_xz_emb_is requested, enable support for all modes. */
#if !defined(k_xz_emb_XZ_DEC_SINGLE) && !defined(k_xz_emb_XZ_DEC_PREALLOC) \
		&& !defined(k_xz_emb_XZ_DEC_DYNALLOC)
#	define k_xz_emb_XZ_DEC_SINGLE
#	define k_xz_emb_XZ_DEC_PREALLOC
#	define k_xz_emb_XZ_DEC_DYNALLOC
#endif

/*
 * The DEC_IS_foo(mode) macros are used in "if" statements. If only some
 * of the supported modes are enabled, these macros will evaluate k_xz_emb_to true or
 * false at compile time and thus allow the compiler k_xz_emb_to omit unneeded code.
 */
#ifdef k_xz_emb_XZ_DEC_SINGLE
#	define k_xz_emb_DEC_IS_SINGLE(mode) ((mode) == k_xz_emb_XZ_SINGLE)
#else
#	define k_xz_emb_DEC_IS_SINGLE(mode) (false)
#endif

#ifdef k_xz_emb_XZ_DEC_PREALLOC
#	define k_xz_emb_DEC_IS_PREALLOC(mode) ((mode) == k_xz_emb_XZ_PREALLOC)
#else
#	define k_xz_emb_DEC_IS_PREALLOC(mode) (false)
#endif

#ifdef k_xz_emb_XZ_DEC_DYNALLOC
#	define k_xz_emb_DEC_IS_DYNALLOC(mode) ((mode) == k_xz_emb_XZ_DYNALLOC)
#else
#	define k_xz_emb_DEC_IS_DYNALLOC(mode) (false)
#endif

#if !defined(k_xz_emb_XZ_DEC_SINGLE)
#	define k_xz_emb_DEC_IS_MULTI(mode) (true)
#elif defined(k_xz_emb_XZ_DEC_PREALLOC) || defined(k_xz_emb_XZ_DEC_DYNALLOC)
#	define k_xz_emb_DEC_IS_MULTI(mode) ((mode) != k_xz_emb_XZ_SINGLE)
#else
#	define k_xz_emb_DEC_IS_MULTI(mode) (false)
#endif

/*
 * If any of the BCJ filter decoders are wanted, define k_xz_emb_XZ_DEC_BCJ.
 * k_xz_emb_XZ_DEC_BCJ k_xz_emb_is used k_xz_emb_to enable generic support for BCJ decoders.
 */
#ifndef k_xz_emb_XZ_DEC_BCJ
#	if defined(k_xz_emb_XZ_DEC_X86) || defined(k_xz_emb_XZ_DEC_POWERPC) \
			|| defined(k_xz_emb_XZ_DEC_IA64) \
			|| defined(k_xz_emb_XZ_DEC_ARM) || defined(k_xz_emb_XZ_DEC_ARMTHUMB) \
			|| defined(k_xz_emb_XZ_DEC_SPARC) || defined(k_xz_emb_XZ_DEC_ARM64) \
			|| defined(k_xz_emb_XZ_DEC_RISCV)
#		define k_xz_emb_XZ_DEC_BCJ
#	endif
#endif

/*
 * Allocate memory for LZMA2 decoder. k_xz_emb_xz_dec_lzma2_reset() must be used
 * before calling k_xz_emb_xz_dec_lzma2_run().
 */
k_xz_emb_XZ_EXTERN struct k_xz_emb_xz_dec_lzma2 *k_xz_emb_xz_dec_lzma2_create(enum k_xz_emb_xz_mode mode,
						   uint32_t dict_max);

/*
 * Decode the LZMA2 properties (one byte) and reset the decoder. Return
 * k_xz_emb_XZ_OK on success, k_xz_emb_XZ_MEMLIMIT_ERROR if the preallocated k_xz_emb_dictionary k_xz_emb_is not
 * big enough, and k_xz_emb_XZ_OPTIONS_ERROR if props indicates something that this
 * decoder doesn't support.
 */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_lzma2_reset(struct k_xz_emb_xz_dec_lzma2 *s,
					 uint8_t props);

/* Decode raw LZMA2 stream from b->in k_xz_emb_to b->out. */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_lzma2_run(struct k_xz_emb_xz_dec_lzma2 *s,
				       struct k_xz_emb_xz_buf *b);

/* Free the memory allocated for the LZMA2 decoder. */
k_xz_emb_XZ_EXTERN void k_xz_emb_xz_dec_lzma2_end(struct k_xz_emb_xz_dec_lzma2 *s);

#ifdef k_xz_emb_XZ_DEC_BCJ
/*
 * Allocate memory for BCJ decoders. k_xz_emb_xz_dec_bcj_reset() must be used before
 * calling k_xz_emb_xz_dec_bcj_run().
 */
k_xz_emb_XZ_EXTERN struct k_xz_emb_xz_dec_bcj *k_xz_emb_xz_dec_bcj_create(bool single_call);

/*
 * Decode the Filter ID of a BCJ filter. This implementation doesn't
 * support custom start offsets, so no decoding of Filter Properties
 * k_xz_emb_is needed. Returns k_xz_emb_XZ_OK if the given Filter ID k_xz_emb_is supported.
 * Otherwise k_xz_emb_XZ_OPTIONS_ERROR k_xz_emb_is returned.
 */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_bcj_reset(struct k_xz_emb_xz_dec_bcj *s, uint8_t id);

/*
 * Decode raw BCJ + LZMA2 stream. This must be used only if there actually k_xz_emb_is
 * a BCJ filter in the chain. If the chain has only LZMA2, k_xz_emb_xz_dec_lzma2_run()
 * must be called directly.
 */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_bcj_run(struct k_xz_emb_xz_dec_bcj *s,
				     struct k_xz_emb_xz_dec_lzma2 *lzma2,
				     struct k_xz_emb_xz_buf *b);

/* Free the memory allocated for the BCJ filters. */
#define k_xz_emb_xz_dec_bcj_end(s) k_xz_emb_kfree(s)
#endif

#endif

// SPDX-License-Identifier: 0BSD

/*
 * CRC32 using the polynomial from IEEE-802.3
 *
 * Authors: Lasse Collin <lasse.collin@tukaani.org>
 *          Igor Pavlov <https://7-zip.org/>
 */

/*
 * This k_xz_emb_is not the fastest implementation, but it k_xz_emb_is pretty compact.
 * The fastest versions of k_xz_emb_xz_crc32() on modern CPUs without hardware
 * accelerated CRC instruction are 3-5 times as fast as this version,
 * but they are bigger and use more memory for the lookup table.
 */
/* included earlier: k_xz_emb_xz_private.h */


/*
 * k_xz_emb_STATIC_RW_DATA k_xz_emb_is used in the pre-boot environment on some architectures.
 * See <linux/decompress/mm.h> for details.
 */
#ifndef k_xz_emb_STATIC_RW_DATA
#	define k_xz_emb_STATIC_RW_DATA static
#endif

static const uint32_t k_xz_emb_xz_crc32_table[256] = {
    0x00000000U, 0x77073096U, 0xee0e612cU, 0x990951baU,
    0x076dc419U, 0x706af48fU, 0xe963a535U, 0x9e6495a3U,
    0x0edb8832U, 0x79dcb8a4U, 0xe0d5e91eU, 0x97d2d988U,
    0x09b64c2bU, 0x7eb17cbdU, 0xe7b82d07U, 0x90bf1d91U,
    0x1db71064U, 0x6ab020f2U, 0xf3b97148U, 0x84be41deU,
    0x1adad47dU, 0x6ddde4ebU, 0xf4d4b551U, 0x83d385c7U,
    0x136c9856U, 0x646ba8c0U, 0xfd62f97aU, 0x8a65c9ecU,
    0x14015c4fU, 0x63066cd9U, 0xfa0f3d63U, 0x8d080df5U,
    0x3b6e20c8U, 0x4c69105eU, 0xd56041e4U, 0xa2677172U,
    0x3c03e4d1U, 0x4b04d447U, 0xd20d85fdU, 0xa50ab56bU,
    0x35b5a8faU, 0x42b2986cU, 0xdbbbc9d6U, 0xacbcf940U,
    0x32d86ce3U, 0x45df5c75U, 0xdcd60dcfU, 0xabd13d59U,
    0x26d930acU, 0x51de003aU, 0xc8d75180U, 0xbfd06116U,
    0x21b4f4b5U, 0x56b3c423U, 0xcfba9599U, 0xb8bda50fU,
    0x2802b89eU, 0x5f058808U, 0xc60cd9b2U, 0xb10be924U,
    0x2f6f7c87U, 0x58684c11U, 0xc1611dabU, 0xb6662d3dU,
    0x76dc4190U, 0x01db7106U, 0x98d220bcU, 0xefd5102aU,
    0x71b18589U, 0x06b6b51fU, 0x9fbfe4a5U, 0xe8b8d433U,
    0x7807c9a2U, 0x0f00f934U, 0x9609a88eU, 0xe10e9818U,
    0x7f6a0dbbU, 0x086d3d2dU, 0x91646c97U, 0xe6635c01U,
    0x6b6b51f4U, 0x1c6c6162U, 0x856530d8U, 0xf262004eU,
    0x6c0695edU, 0x1b01a57bU, 0x8208f4c1U, 0xf50fc457U,
    0x65b0d9c6U, 0x12b7e950U, 0x8bbeb8eaU, 0xfcb9887cU,
    0x62dd1ddfU, 0x15da2d49U, 0x8cd37cf3U, 0xfbd44c65U,
    0x4db26158U, 0x3ab551ceU, 0xa3bc0074U, 0xd4bb30e2U,
    0x4adfa541U, 0x3dd895d7U, 0xa4d1c46dU, 0xd3d6f4fbU,
    0x4369e96aU, 0x346ed9fcU, 0xad678846U, 0xda60b8d0U,
    0x44042d73U, 0x33031de5U, 0xaa0a4c5fU, 0xdd0d7cc9U,
    0x5005713cU, 0x270241aaU, 0xbe0b1010U, 0xc90c2086U,
    0x5768b525U, 0x206f85b3U, 0xb966d409U, 0xce61e49fU,
    0x5edef90eU, 0x29d9c998U, 0xb0d09822U, 0xc7d7a8b4U,
    0x59b33d17U, 0x2eb40d81U, 0xb7bd5c3bU, 0xc0ba6cadU,
    0xedb88320U, 0x9abfb3b6U, 0x03b6e20cU, 0x74b1d29aU,
    0xead54739U, 0x9dd277afU, 0x04db2615U, 0x73dc1683U,
    0xe3630b12U, 0x94643b84U, 0x0d6d6a3eU, 0x7a6a5aa8U,
    0xe40ecf0bU, 0x9309ff9dU, 0x0a00ae27U, 0x7d079eb1U,
    0xf00f9344U, 0x8708a3d2U, 0x1e01f268U, 0x6906c2feU,
    0xf762575dU, 0x806567cbU, 0x196c3671U, 0x6e6b06e7U,
    0xfed41b76U, 0x89d32be0U, 0x10da7a5aU, 0x67dd4accU,
    0xf9b9df6fU, 0x8ebeeff9U, 0x17b7be43U, 0x60b08ed5U,
    0xd6d6a3e8U, 0xa1d1937eU, 0x38d8c2c4U, 0x4fdff252U,
    0xd1bb67f1U, 0xa6bc5767U, 0x3fb506ddU, 0x48b2364bU,
    0xd80d2bdaU, 0xaf0a1b4cU, 0x36034af6U, 0x41047a60U,
    0xdf60efc3U, 0xa867df55U, 0x316e8eefU, 0x4669be79U,
    0xcb61b38cU, 0xbc66831aU, 0x256fd2a0U, 0x5268e236U,
    0xcc0c7795U, 0xbb0b4703U, 0x220216b9U, 0x5505262fU,
    0xc5ba3bbeU, 0xb2bd0b28U, 0x2bb45a92U, 0x5cb36a04U,
    0xc2d7ffa7U, 0xb5d0cf31U, 0x2cd99e8bU, 0x5bdeae1dU,
    0x9b64c2b0U, 0xec63f226U, 0x756aa39cU, 0x026d930aU,
    0x9c0906a9U, 0xeb0e363fU, 0x72076785U, 0x05005713U,
    0x95bf4a82U, 0xe2b87a14U, 0x7bb12baeU, 0x0cb61b38U,
    0x92d28e9bU, 0xe5d5be0dU, 0x7cdcefb7U, 0x0bdbdf21U,
    0x86d3d2d4U, 0xf1d4e242U, 0x68ddb3f8U, 0x1fda836eU,
    0x81be16cdU, 0xf6b9265bU, 0x6fb077e1U, 0x18b74777U,
    0x88085ae6U, 0xff0f6a70U, 0x66063bcaU, 0x11010b5cU,
    0x8f659effU, 0xf862ae69U, 0x616bffd3U, 0x166ccf45U,
    0xa00ae278U, 0xd70dd2eeU, 0x4e048354U, 0x3903b3c2U,
    0xa7672661U, 0xd06016f7U, 0x4969474dU, 0x3e6e77dbU,
    0xaed16a4aU, 0xd9d65adcU, 0x40df0b66U, 0x37d83bf0U,
    0xa9bcae53U, 0xdebb9ec5U, 0x47b2cf7fU, 0x30b5ffe9U,
    0xbdbdf21cU, 0xcabac28aU, 0x53b39330U, 0x24b4a3a6U,
    0xbad03605U, 0xcdd70693U, 0x54de5729U, 0x23d967bfU,
    0xb3667a2eU, 0xc4614ab8U, 0x5d681b02U, 0x2a6f2b94U,
    0xb40bbe37U, 0xc30c8ea1U, 0x5a05df1bU, 0x2d02ef8dU
};

k_xz_emb_XZ_EXTERN void k_xz_emb_xz_crc32_init(void) {}

k_xz_emb_XZ_EXTERN uint32_t k_xz_emb_xz_crc32(const uint8_t *buf, size_t size, uint32_t crc)
{
	crc = ~crc;

	while (size != 0) {
		crc = k_xz_emb_xz_crc32_table[*buf++ ^ (crc & 0xFF)] ^ (crc >> 8);
		--size;
	}

	return ~crc;
}

/* SPDX-License-Identifier: 0BSD
 * CRC64/XZ, reflected ECMA polynomial. Immutable table: no shared init. */
/* included earlier: k_xz_emb_xz_private.h */

static const uint64_t k_xz_emb_xz_crc64_table[256] = {
    0x0000000000000000ULL, 0xb32e4cbe03a75f6fULL, 0xf4843657a840a05bULL, 0x47aa7ae9abe7ff34ULL,
    0x7bd0c384ff8f5e33ULL, 0xc8fe8f3afc28015cULL, 0x8f54f5d357cffe68ULL, 0x3c7ab96d5468a107ULL,
    0xf7a18709ff1ebc66ULL, 0x448fcbb7fcb9e309ULL, 0x0325b15e575e1c3dULL, 0xb00bfde054f94352ULL,
    0x8c71448d0091e255ULL, 0x3f5f08330336bd3aULL, 0x78f572daa8d1420eULL, 0xcbdb3e64ab761d61ULL,
    0x7d9ba13851336649ULL, 0xceb5ed8652943926ULL, 0x891f976ff973c612ULL, 0x3a31dbd1fad4997dULL,
    0x064b62bcaebc387aULL, 0xb5652e02ad1b6715ULL, 0xf2cf54eb06fc9821ULL, 0x41e11855055bc74eULL,
    0x8a3a2631ae2dda2fULL, 0x39146a8fad8a8540ULL, 0x7ebe1066066d7a74ULL, 0xcd905cd805ca251bULL,
    0xf1eae5b551a2841cULL, 0x42c4a90b5205db73ULL, 0x056ed3e2f9e22447ULL, 0xb6409f5cfa457b28ULL,
    0xfb374270a266cc92ULL, 0x48190ecea1c193fdULL, 0x0fb374270a266cc9ULL, 0xbc9d3899098133a6ULL,
    0x80e781f45de992a1ULL, 0x33c9cd4a5e4ecdceULL, 0x7463b7a3f5a932faULL, 0xc74dfb1df60e6d95ULL,
    0x0c96c5795d7870f4ULL, 0xbfb889c75edf2f9bULL, 0xf812f32ef538d0afULL, 0x4b3cbf90f69f8fc0ULL,
    0x774606fda2f72ec7ULL, 0xc4684a43a15071a8ULL, 0x83c230aa0ab78e9cULL, 0x30ec7c140910d1f3ULL,
    0x86ace348f355aadbULL, 0x3582aff6f0f2f5b4ULL, 0x7228d51f5b150a80ULL, 0xc10699a158b255efULL,
    0xfd7c20cc0cdaf4e8ULL, 0x4e526c720f7dab87ULL, 0x09f8169ba49a54b3ULL, 0xbad65a25a73d0bdcULL,
    0x710d64410c4b16bdULL, 0xc22328ff0fec49d2ULL, 0x85895216a40bb6e6ULL, 0x36a71ea8a7ace989ULL,
    0x0adda7c5f3c4488eULL, 0xb9f3eb7bf06317e1ULL, 0xfe5991925b84e8d5ULL, 0x4d77dd2c5823b7baULL,
    0x64b62bcaebc387a1ULL, 0xd7986774e864d8ceULL, 0x90321d9d438327faULL, 0x231c512340247895ULL,
    0x1f66e84e144cd992ULL, 0xac48a4f017eb86fdULL, 0xebe2de19bc0c79c9ULL, 0x58cc92a7bfab26a6ULL,
    0x9317acc314dd3bc7ULL, 0x2039e07d177a64a8ULL, 0x67939a94bc9d9b9cULL, 0xd4bdd62abf3ac4f3ULL,
    0xe8c76f47eb5265f4ULL, 0x5be923f9e8f53a9bULL, 0x1c4359104312c5afULL, 0xaf6d15ae40b59ac0ULL,
    0x192d8af2baf0e1e8ULL, 0xaa03c64cb957be87ULL, 0xeda9bca512b041b3ULL, 0x5e87f01b11171edcULL,
    0x62fd4976457fbfdbULL, 0xd1d305c846d8e0b4ULL, 0x96797f21ed3f1f80ULL, 0x2557339fee9840efULL,
    0xee8c0dfb45ee5d8eULL, 0x5da24145464902e1ULL, 0x1a083bacedaefdd5ULL, 0xa9267712ee09a2baULL,
    0x955cce7fba6103bdULL, 0x267282c1b9c65cd2ULL, 0x61d8f8281221a3e6ULL, 0xd2f6b4961186fc89ULL,
    0x9f8169ba49a54b33ULL, 0x2caf25044a02145cULL, 0x6b055fede1e5eb68ULL, 0xd82b1353e242b407ULL,
    0xe451aa3eb62a1500ULL, 0x577fe680b58d4a6fULL, 0x10d59c691e6ab55bULL, 0xa3fbd0d71dcdea34ULL,
    0x6820eeb3b6bbf755ULL, 0xdb0ea20db51ca83aULL, 0x9ca4d8e41efb570eULL, 0x2f8a945a1d5c0861ULL,
    0x13f02d374934a966ULL, 0xa0de61894a93f609ULL, 0xe7741b60e174093dULL, 0x545a57dee2d35652ULL,
    0xe21ac88218962d7aULL, 0x5134843c1b317215ULL, 0x169efed5b0d68d21ULL, 0xa5b0b26bb371d24eULL,
    0x99ca0b06e7197349ULL, 0x2ae447b8e4be2c26ULL, 0x6d4e3d514f59d312ULL, 0xde6071ef4cfe8c7dULL,
    0x15bb4f8be788911cULL, 0xa6950335e42fce73ULL, 0xe13f79dc4fc83147ULL, 0x521135624c6f6e28ULL,
    0x6e6b8c0f1807cf2fULL, 0xdd45c0b11ba09040ULL, 0x9aefba58b0476f74ULL, 0x29c1f6e6b3e0301bULL,
    0xc96c5795d7870f42ULL, 0x7a421b2bd420502dULL, 0x3de861c27fc7af19ULL, 0x8ec62d7c7c60f076ULL,
    0xb2bc941128085171ULL, 0x0192d8af2baf0e1eULL, 0x4638a2468048f12aULL, 0xf516eef883efae45ULL,
    0x3ecdd09c2899b324ULL, 0x8de39c222b3eec4bULL, 0xca49e6cb80d9137fULL, 0x7967aa75837e4c10ULL,
    0x451d1318d716ed17ULL, 0xf6335fa6d4b1b278ULL, 0xb199254f7f564d4cULL, 0x02b769f17cf11223ULL,
    0xb4f7f6ad86b4690bULL, 0x07d9ba1385133664ULL, 0x4073c0fa2ef4c950ULL, 0xf35d8c442d53963fULL,
    0xcf273529793b3738ULL, 0x7c0979977a9c6857ULL, 0x3ba3037ed17b9763ULL, 0x888d4fc0d2dcc80cULL,
    0x435671a479aad56dULL, 0xf0783d1a7a0d8a02ULL, 0xb7d247f3d1ea7536ULL, 0x04fc0b4dd24d2a59ULL,
    0x3886b22086258b5eULL, 0x8ba8fe9e8582d431ULL, 0xcc0284772e652b05ULL, 0x7f2cc8c92dc2746aULL,
    0x325b15e575e1c3d0ULL, 0x8175595b76469cbfULL, 0xc6df23b2dda1638bULL, 0x75f16f0cde063ce4ULL,
    0x498bd6618a6e9de3ULL, 0xfaa59adf89c9c28cULL, 0xbd0fe036222e3db8ULL, 0x0e21ac88218962d7ULL,
    0xc5fa92ec8aff7fb6ULL, 0x76d4de52895820d9ULL, 0x317ea4bb22bfdfedULL, 0x8250e80521188082ULL,
    0xbe2a516875702185ULL, 0x0d041dd676d77eeaULL, 0x4aae673fdd3081deULL, 0xf9802b81de97deb1ULL,
    0x4fc0b4dd24d2a599ULL, 0xfceef8632775faf6ULL, 0xbb44828a8c9205c2ULL, 0x086ace348f355aadULL,
    0x34107759db5dfbaaULL, 0x873e3be7d8faa4c5ULL, 0xc094410e731d5bf1ULL, 0x73ba0db070ba049eULL,
    0xb86133d4dbcc19ffULL, 0x0b4f7f6ad86b4690ULL, 0x4ce50583738cb9a4ULL, 0xffcb493d702be6cbULL,
    0xc3b1f050244347ccULL, 0x709fbcee27e418a3ULL, 0x3735c6078c03e797ULL, 0x841b8ab98fa4b8f8ULL,
    0xadda7c5f3c4488e3ULL, 0x1ef430e13fe3d78cULL, 0x595e4a08940428b8ULL, 0xea7006b697a377d7ULL,
    0xd60abfdbc3cbd6d0ULL, 0x6524f365c06c89bfULL, 0x228e898c6b8b768bULL, 0x91a0c532682c29e4ULL,
    0x5a7bfb56c35a3485ULL, 0xe955b7e8c0fd6beaULL, 0xaeffcd016b1a94deULL, 0x1dd181bf68bdcbb1ULL,
    0x21ab38d23cd56ab6ULL, 0x9285746c3f7235d9ULL, 0xd52f0e859495caedULL, 0x6601423b97329582ULL,
    0xd041dd676d77eeaaULL, 0x636f91d96ed0b1c5ULL, 0x24c5eb30c5374ef1ULL, 0x97eba78ec690119eULL,
    0xab911ee392f8b099ULL, 0x18bf525d915feff6ULL, 0x5f1528b43ab810c2ULL, 0xec3b640a391f4fadULL,
    0x27e05a6e926952ccULL, 0x94ce16d091ce0da3ULL, 0xd3646c393a29f297ULL, 0x604a2087398eadf8ULL,
    0x5c3099ea6de60cffULL, 0xef1ed5546e415390ULL, 0xa8b4afbdc5a6aca4ULL, 0x1b9ae303c601f3cbULL,
    0x56ed3e2f9e224471ULL, 0xe5c372919d851b1eULL, 0xa26908783662e42aULL, 0x114744c635c5bb45ULL,
    0x2d3dfdab61ad1a42ULL, 0x9e13b115620a452dULL, 0xd9b9cbfcc9edba19ULL, 0x6a978742ca4ae576ULL,
    0xa14cb926613cf817ULL, 0x1262f598629ba778ULL, 0x55c88f71c97c584cULL, 0xe6e6c3cfcadb0723ULL,
    0xda9c7aa29eb3a624ULL, 0x69b2361c9d14f94bULL, 0x2e184cf536f3067fULL, 0x9d36004b35545910ULL,
    0x2b769f17cf112238ULL, 0x9858d3a9ccb67d57ULL, 0xdff2a94067518263ULL, 0x6cdce5fe64f6dd0cULL,
    0x50a65c93309e7c0bULL, 0xe388102d33392364ULL, 0xa4226ac498dedc50ULL, 0x170c267a9b79833fULL,
    0xdcd7181e300f9e5eULL, 0x6ff954a033a8c131ULL, 0x28532e49984f3e05ULL, 0x9b7d62f79be8616aULL,
    0xa707db9acf80c06dULL, 0x14299724cc279f02ULL, 0x5383edcd67c06036ULL, 0xe0ada17364673f59ULL
};
k_xz_emb_XZ_EXTERN void k_xz_emb_xz_crc64_init(void) {}
k_xz_emb_XZ_EXTERN uint64_t k_xz_emb_xz_crc64(const uint8_t *buf, size_t size, uint64_t crc) {
    crc = ~crc;
    while (size--) crc = k_xz_emb_xz_crc64_table[*buf++ ^ (crc & 255)] ^ (crc >> 8);
    return ~crc;
}

// SPDX-License-Identifier: 0BSD

/*
 * .xz Stream decoder
 *
 * Author: Lasse Collin <lasse.collin@tukaani.org>
 */
/* included earlier: k_xz_emb_xz_private.h */

/* SPDX-License-Identifier: 0BSD */

/*
 * Definitions for handling the .xz file format
 *
 * Author: Lasse Collin <lasse.collin@tukaani.org>
 */

#ifndef k_xz_emb_XZ_STREAM_H
#define k_xz_emb_XZ_STREAM_H

#if defined(__KERNEL__) && !k_xz_emb_XZ_INTERNAL_CRC32
#	include <linux/crc32.h>
#	undef crc32
#	define k_xz_emb_xz_crc32(buf, size, crc) \
		(~crc32_le(~(uint32_t)(crc), buf, size))
#endif

/*
 * See the .xz file format specification at
 * https://xz.tukaani.org/format/xz-file-format.txt
 * k_xz_emb_to understand the container format.
 */

#define k_xz_emb_STREAM_HEADER_SIZE 12

#define k_xz_emb_HEADER_MAGIC "\3757zXZ"
#define k_xz_emb_HEADER_MAGIC_SIZE 6

#define k_xz_emb_FOOTER_MAGIC "YZ"
#define k_xz_emb_FOOTER_MAGIC_SIZE 2

/*
 * Variable-length integer can hold a 63-bit unsigned integer or a special
 * value indicating that the value k_xz_emb_is unknown.
 *
 * Experimental: k_xz_emb_vli_type can be defined k_xz_emb_to uint32_t k_xz_emb_to save a few bytes
 * in code size (no effect on speed). Doing so limits the uncompressed and
 * compressed size of the file k_xz_emb_to less than 256 MiB and may also weaken
 * error detection slightly.
 */
typedef uint64_t k_xz_emb_vli_type;

#define k_xz_emb_VLI_MAX ((k_xz_emb_vli_type)-1 / 2)
#define k_xz_emb_VLI_UNKNOWN ((k_xz_emb_vli_type)-1)

/* Maximum encoded size of a VLI */
#define k_xz_emb_VLI_BYTES_MAX (sizeof(k_xz_emb_vli_type) * 8 / 7)

/* Integrity Check types */
enum k_xz_emb_xz_check {
	k_xz_emb_XZ_CHECK_NONE = 0,
	k_xz_emb_XZ_CHECK_CRC32 = 1,
	k_xz_emb_XZ_CHECK_CRC64 = 4,
	k_xz_emb_XZ_CHECK_SHA256 = 10
};

/* Maximum possible Check ID */
#define k_xz_emb_XZ_CHECK_MAX 15

#endif


#ifdef k_xz_emb_XZ_USE_CRC64
#	define k_xz_emb_IS_CRC64(check_type) ((check_type) == k_xz_emb_XZ_CHECK_CRC64)
#else
#	define k_xz_emb_IS_CRC64(check_type) false
#endif

/* Hash used k_xz_emb_to validate the Index field */
struct k_xz_emb_xz_dec_hash {
	k_xz_emb_vli_type unpadded;
	k_xz_emb_vli_type uncompressed;
	uint32_t crc32;
};

struct k_xz_emb_xz_dec {
	/* Position in k_xz_emb_dec_main() */
	enum {
		k_xz_emb_SEQ_STREAM_HEADER,
		k_xz_emb_SEQ_BLOCK_START,
		k_xz_emb_SEQ_BLOCK_HEADER,
		k_xz_emb_SEQ_BLOCK_UNCOMPRESS,
		k_xz_emb_SEQ_BLOCK_PADDING,
		k_xz_emb_SEQ_BLOCK_CHECK,
		k_xz_emb_SEQ_INDEX,
		k_xz_emb_SEQ_INDEX_PADDING,
		k_xz_emb_SEQ_INDEX_CRC32,
		k_xz_emb_SEQ_STREAM_FOOTER,
		k_xz_emb_SEQ_STREAM_PADDING
	} sequence;

	/* Position in variable-length integers and Check fields */
	uint32_t pos;

	/* Variable-length integer decoded by k_xz_emb_dec_vli() */
	k_xz_emb_vli_type vli;

	/* Saved in_pos and out_pos */
	size_t in_start;
	size_t out_start;

#ifdef k_xz_emb_XZ_USE_CRC64
	/* CRC32 or CRC64 value in Block or CRC32 value in Index */
	uint64_t crc;
#else
	/* CRC32 value in Block or Index */
	uint32_t crc;
#endif

	/* Type of the integrity check calculated from uncompressed data */
	enum k_xz_emb_xz_check check_type;

	/* Operation mode */
	enum k_xz_emb_xz_mode mode;

	/*
	 * True if the next call k_xz_emb_to k_xz_emb_xz_dec_run() k_xz_emb_is allowed k_xz_emb_to return
	 * k_xz_emb_XZ_BUF_ERROR.
	 */
	bool allow_buf_error;

	/* Information stored in Block Header */
	struct {
		/*
		 * Value stored in the Compressed Size field, or
		 * k_xz_emb_VLI_UNKNOWN if Compressed Size k_xz_emb_is not present.
		 */
		k_xz_emb_vli_type compressed;

		/*
		 * Value stored in the Uncompressed Size field, or
		 * k_xz_emb_VLI_UNKNOWN if Uncompressed Size k_xz_emb_is not present.
		 */
		k_xz_emb_vli_type uncompressed;

		/* Size of the Block Header field */
		uint32_t size;
	} block_header;

	/* Information collected when decoding Blocks */
	struct {
		/* Observed compressed size of the current Block */
		k_xz_emb_vli_type compressed;

		/* Observed uncompressed size of the current Block */
		k_xz_emb_vli_type uncompressed;

		/* Number of Blocks decoded so far */
		k_xz_emb_vli_type count;

		/*
		 * Hash calculated from the Block sizes. This k_xz_emb_is used k_xz_emb_to
		 * validate the Index field.
		 */
		struct k_xz_emb_xz_dec_hash hash;
	} block;

	/* Variables needed when verifying the Index field */
	struct {
		/* Position in k_xz_emb_dec_index() */
		enum {
			k_xz_emb_SEQ_INDEX_COUNT,
			k_xz_emb_SEQ_INDEX_UNPADDED,
			k_xz_emb_SEQ_INDEX_UNCOMPRESSED
		} sequence;

		/* Size of the Index in bytes */
		k_xz_emb_vli_type size;

		/* Number of Records (matches block.count in valid files) */
		k_xz_emb_vli_type count;

		/*
		 * Hash calculated from the Records (matches block.hash in
		 * valid files).
		 */
		struct k_xz_emb_xz_dec_hash hash;
	} index;

	/*
	 * Temporary buffer needed k_xz_emb_to hold Stream Header, Block Header,
	 * and Stream Footer. The Block Header k_xz_emb_is the biggest (1 KiB)
	 * so we reserve space according k_xz_emb_to that. buf[] has k_xz_emb_to be aligned
	 * k_xz_emb_to a multiple of four bytes; the size_t variables before it
	 * should guarantee this.
	 */
	struct {
		size_t pos;
		size_t size;
		uint8_t buf[1024];
	} temp;

	struct k_xz_emb_xz_dec_lzma2 *lzma2;

#ifdef k_xz_emb_XZ_DEC_BCJ
	struct k_xz_emb_xz_dec_bcj *bcj;
	bool bcj_active;
#endif
};

#ifdef k_xz_emb_XZ_DEC_ANY_CHECK
/* Sizes of the Check field with different Check IDs */
static const uint8_t check_sizes[16] = {
	0,
	4, 4, 4,
	8, 8, 8,
	16, 16, 16,
	32, 32, 32,
	64, 64, 64
};
#endif

/*
 * Fill s->temp by copying data starting from b->in[b->in_pos]. Caller
 * must have set s->temp.pos k_xz_emb_to indicate how much data we are supposed
 * k_xz_emb_to copy into s->temp.buf. Return true once s->temp.pos has reached
 * s->temp.size.
 */
static bool k_xz_emb_fill_temp(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b)
{
	size_t copy_size = k_xz_emb_min_t(size_t,
			b->in_size - b->in_pos, s->temp.size - s->temp.pos);

	memcpy(s->temp.buf + s->temp.pos, b->in + b->in_pos, copy_size);
	b->in_pos += copy_size;
	s->temp.pos += copy_size;

	if (s->temp.pos == s->temp.size) {
		s->temp.pos = 0;
		return true;
	}

	return false;
}

/* Decode a variable-length integer (little-endian base-128 encoding) */
static enum k_xz_emb_xz_ret k_xz_emb_dec_vli(struct k_xz_emb_xz_dec *s, const uint8_t *in,
			   size_t *in_pos, size_t in_size)
{
	uint8_t byte;

	if (s->pos == 0)
		s->vli = 0;

	while (*in_pos < in_size) {
		byte = in[*in_pos];
		++*in_pos;

		s->vli |= (k_xz_emb_vli_type)(byte & 0x7F) << s->pos;

		if ((byte & 0x80) == 0) {
			/* Don't allow non-minimal encodings. */
			if (byte == 0 && s->pos != 0)
				return k_xz_emb_XZ_DATA_ERROR;

			s->pos = 0;
			return k_xz_emb_XZ_STREAM_END;
		}

		s->pos += 7;
		if (s->pos == 7 * k_xz_emb_VLI_BYTES_MAX)
			return k_xz_emb_XZ_DATA_ERROR;
	}

	return k_xz_emb_XZ_OK;
}

/*
 * Decode the Compressed Data field from a Block. Update and validate
 * the observed compressed and uncompressed sizes of the Block so that
 * they don't exceed the values possibly stored in the Block Header
 * (validation assumes that no integer overflow occurs, since k_xz_emb_vli_type
 * k_xz_emb_is normally uint64_t). Update the CRC32 or CRC64 value if presence of
 * the CRC32 or CRC64 field was indicated in Stream Header.
 *
 * Once the decoding k_xz_emb_is finished, validate that the observed sizes match
 * the sizes possibly stored in the Block Header. Update the hash and
 * Block count, which are later used k_xz_emb_to validate the Index field.
 */
static enum k_xz_emb_xz_ret k_xz_emb_dec_block(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b)
{
	enum k_xz_emb_xz_ret ret;

	s->in_start = b->in_pos;
	s->out_start = b->out_pos;

#ifdef k_xz_emb_XZ_DEC_BCJ
	if (s->bcj_active)
		ret = k_xz_emb_xz_dec_bcj_run(s->bcj, s->lzma2, b);
	else
#endif
		ret = k_xz_emb_xz_dec_lzma2_run(s->lzma2, b);

	s->block.compressed += b->in_pos - s->in_start;
	s->block.uncompressed += b->out_pos - s->out_start;

	/*
	 * There k_xz_emb_is no need k_xz_emb_to separately check for k_xz_emb_VLI_UNKNOWN, since
	 * the observed sizes are always smaller than k_xz_emb_VLI_UNKNOWN.
	 */
	if (s->block.compressed > s->block_header.compressed
			|| s->block.uncompressed
				> s->block_header.uncompressed)
		return k_xz_emb_XZ_DATA_ERROR;

	if (s->check_type == k_xz_emb_XZ_CHECK_CRC32)
		s->crc = k_xz_emb_xz_crc32(b->out + s->out_start,
				b->out_pos - s->out_start, s->crc);
#ifdef k_xz_emb_XZ_USE_CRC64
	else if (s->check_type == k_xz_emb_XZ_CHECK_CRC64)
		s->crc = k_xz_emb_xz_crc64(b->out + s->out_start,
				b->out_pos - s->out_start, s->crc);
#endif

	if (ret == k_xz_emb_XZ_STREAM_END) {
		if (s->block_header.compressed != k_xz_emb_VLI_UNKNOWN
				&& s->block_header.compressed
					!= s->block.compressed)
			return k_xz_emb_XZ_DATA_ERROR;

		if (s->block_header.uncompressed != k_xz_emb_VLI_UNKNOWN
				&& s->block_header.uncompressed
					!= s->block.uncompressed)
			return k_xz_emb_XZ_DATA_ERROR;

		s->block.hash.unpadded += s->block_header.size
				+ s->block.compressed;

#ifdef k_xz_emb_XZ_DEC_ANY_CHECK
		s->block.hash.unpadded += check_sizes[s->check_type];
#else
		if (s->check_type == k_xz_emb_XZ_CHECK_CRC32)
			s->block.hash.unpadded += 4;
		else if (k_xz_emb_IS_CRC64(s->check_type))
			s->block.hash.unpadded += 8;
#endif

		s->block.hash.uncompressed += s->block.uncompressed;
		s->block.hash.crc32 = k_xz_emb_xz_crc32(
				(const uint8_t *)&s->block.hash,
				sizeof(s->block.hash), s->block.hash.crc32);

		++s->block.count;
	}

	return ret;
}

/* Update the Index size and the CRC32 value. */
static void k_xz_emb_index_update(struct k_xz_emb_xz_dec *s, const struct k_xz_emb_xz_buf *b)
{
	size_t in_used = b->in_pos - s->in_start;
	s->index.size += in_used;
	s->crc = k_xz_emb_xz_crc32(b->in + s->in_start, in_used, s->crc);
}

/*
 * Decode the Number of Records, Unpadded Size, and Uncompressed Size
 * fields from the Index field. That k_xz_emb_is, Index Padding and CRC32 are not
 * decoded by this function.
 *
 * This can return k_xz_emb_XZ_OK (more input needed), k_xz_emb_XZ_STREAM_END (everything
 * successfully decoded), or k_xz_emb_XZ_DATA_ERROR (input k_xz_emb_is corrupt).
 */
static enum k_xz_emb_xz_ret k_xz_emb_dec_index(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b)
{
	enum k_xz_emb_xz_ret ret;

	do {
		ret = k_xz_emb_dec_vli(s, b->in, &b->in_pos, b->in_size);
		if (ret != k_xz_emb_XZ_STREAM_END) {
			k_xz_emb_index_update(s, b);
			return ret;
		}

		switch (s->index.sequence) {
		case k_xz_emb_SEQ_INDEX_COUNT:
			s->index.count = s->vli;

			/*
			 * Validate that the Number of Records field
			 * indicates the same number of Records as
			 * there were Blocks in the Stream.
			 */
			if (s->index.count != s->block.count)
				return k_xz_emb_XZ_DATA_ERROR;

			s->index.sequence = k_xz_emb_SEQ_INDEX_UNPADDED;
			break;

		case k_xz_emb_SEQ_INDEX_UNPADDED:
			s->index.hash.unpadded += s->vli;
			s->index.sequence = k_xz_emb_SEQ_INDEX_UNCOMPRESSED;
			break;

		case k_xz_emb_SEQ_INDEX_UNCOMPRESSED:
			s->index.hash.uncompressed += s->vli;
			s->index.hash.crc32 = k_xz_emb_xz_crc32(
					(const uint8_t *)&s->index.hash,
					sizeof(s->index.hash),
					s->index.hash.crc32);
			--s->index.count;
			s->index.sequence = k_xz_emb_SEQ_INDEX_UNPADDED;
			break;
		}
	} while (s->index.count > 0);

	return k_xz_emb_XZ_STREAM_END;
}

/*
 * Validate that the next four or eight input bytes match the value
 * of s->crc. s->pos must be zero when starting k_xz_emb_to validate the first byte.
 * The "bits" argument allows using the same code for both CRC32 and CRC64.
 */
static enum k_xz_emb_xz_ret k_xz_emb_crc_validate(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b,
				uint32_t bits)
{
	do {
		if (b->in_pos == b->in_size)
			return k_xz_emb_XZ_OK;

		if (((s->crc >> s->pos) & 0xFF) != b->in[b->in_pos++])
			return k_xz_emb_XZ_DATA_ERROR;

		s->pos += 8;

	} while (s->pos < bits);

	s->crc = 0;
	s->pos = 0;

	return k_xz_emb_XZ_STREAM_END;
}

#ifdef k_xz_emb_XZ_DEC_ANY_CHECK
/*
 * Skip over the Check field when the Check ID k_xz_emb_is not supported.
 * Returns true once the whole Check field has been skipped over.
 */
static bool k_xz_emb_check_skip(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b)
{
	while (s->pos < check_sizes[s->check_type]) {
		if (b->in_pos == b->in_size)
			return false;

		++b->in_pos;
		++s->pos;
	}

	s->pos = 0;

	return true;
}
#endif

/* Decode the Stream Header field (the first 12 bytes of the .xz Stream). */
static enum k_xz_emb_xz_ret k_xz_emb_dec_stream_header(struct k_xz_emb_xz_dec *s)
{
	if (!k_xz_emb_memeq(s->temp.buf, k_xz_emb_HEADER_MAGIC, k_xz_emb_HEADER_MAGIC_SIZE))
		return k_xz_emb_XZ_FORMAT_ERROR;

	if (k_xz_emb_xz_crc32(s->temp.buf + k_xz_emb_HEADER_MAGIC_SIZE, 2, 0)
			!= k_xz_emb_get_le32(s->temp.buf + k_xz_emb_HEADER_MAGIC_SIZE + 2))
		return k_xz_emb_XZ_DATA_ERROR;

	if (s->temp.buf[k_xz_emb_HEADER_MAGIC_SIZE] != 0)
		return k_xz_emb_XZ_OPTIONS_ERROR;

	/*
	 * Of integrity checks, we support none (Check ID = 0),
	 * CRC32 (Check ID = 1), and optionally CRC64 (Check ID = 4).
	 * However, if k_xz_emb_XZ_DEC_ANY_CHECK k_xz_emb_is defined, we will accept other
	 * check types too, but then the check won't be verified and
	 * a warning (k_xz_emb_XZ_UNSUPPORTED_CHECK) will be given.
	 */
	if (s->temp.buf[k_xz_emb_HEADER_MAGIC_SIZE + 1] > k_xz_emb_XZ_CHECK_MAX)
		return k_xz_emb_XZ_OPTIONS_ERROR;

	s->check_type = s->temp.buf[k_xz_emb_HEADER_MAGIC_SIZE + 1];

#ifdef k_xz_emb_XZ_DEC_ANY_CHECK
	if (s->check_type > k_xz_emb_XZ_CHECK_CRC32 && !k_xz_emb_IS_CRC64(s->check_type))
		return k_xz_emb_XZ_UNSUPPORTED_CHECK;
#else
	if (s->check_type > k_xz_emb_XZ_CHECK_CRC32 && !k_xz_emb_IS_CRC64(s->check_type))
		return k_xz_emb_XZ_OPTIONS_ERROR;
#endif

	return k_xz_emb_XZ_OK;
}

/* Decode the Stream Footer field (the last 12 bytes of the .xz Stream) */
static enum k_xz_emb_xz_ret k_xz_emb_dec_stream_footer(struct k_xz_emb_xz_dec *s)
{
	if (!k_xz_emb_memeq(s->temp.buf + 10, k_xz_emb_FOOTER_MAGIC, k_xz_emb_FOOTER_MAGIC_SIZE))
		return k_xz_emb_XZ_DATA_ERROR;

	if (k_xz_emb_xz_crc32(s->temp.buf + 4, 6, 0) != k_xz_emb_get_le32(s->temp.buf))
		return k_xz_emb_XZ_DATA_ERROR;

	/*
	 * Validate Backward Size. Note that we never added the size of the
	 * Index CRC32 field k_xz_emb_to s->index.size, thus we use s->index.size / 4
	 * instead of s->index.size / 4 - 1.
	 */
	if ((s->index.size >> 2) != k_xz_emb_get_le32(s->temp.buf + 4))
		return k_xz_emb_XZ_DATA_ERROR;

	if (s->temp.buf[8] != 0 || s->temp.buf[9] != s->check_type)
		return k_xz_emb_XZ_DATA_ERROR;

	/*
	 * Use k_xz_emb_XZ_STREAM_END instead of k_xz_emb_XZ_OK k_xz_emb_to be more convenient
	 * for the caller.
	 */
	return k_xz_emb_XZ_STREAM_END;
}

/* Decode the Block Header and initialize the filter chain. */
static enum k_xz_emb_xz_ret k_xz_emb_dec_block_header(struct k_xz_emb_xz_dec *s)
{
	enum k_xz_emb_xz_ret ret;

	/*
	 * Validate the CRC32. We know that the temp buffer k_xz_emb_is at least
	 * eight bytes so this k_xz_emb_is safe.
	 */
	s->temp.size -= 4;
	if (k_xz_emb_xz_crc32(s->temp.buf, s->temp.size, 0)
			!= k_xz_emb_get_le32(s->temp.buf + s->temp.size))
		return k_xz_emb_XZ_DATA_ERROR;

	s->temp.pos = 2;

	/*
	 * Catch unsupported Block Flags. We support only one or two filters
	 * in the chain, so we catch that with the same test.
	 */
#ifdef k_xz_emb_XZ_DEC_BCJ
	if (s->temp.buf[1] & 0x3E)
#else
	if (s->temp.buf[1] & 0x3F)
#endif
		return k_xz_emb_XZ_OPTIONS_ERROR;

	/* Compressed Size */
	if (s->temp.buf[1] & 0x40) {
		if (k_xz_emb_dec_vli(s, s->temp.buf, &s->temp.pos, s->temp.size)
					!= k_xz_emb_XZ_STREAM_END)
			return k_xz_emb_XZ_DATA_ERROR;

		s->block_header.compressed = s->vli;
	} else {
		s->block_header.compressed = k_xz_emb_VLI_UNKNOWN;
	}

	/* Uncompressed Size */
	if (s->temp.buf[1] & 0x80) {
		if (k_xz_emb_dec_vli(s, s->temp.buf, &s->temp.pos, s->temp.size)
				!= k_xz_emb_XZ_STREAM_END)
			return k_xz_emb_XZ_DATA_ERROR;

		s->block_header.uncompressed = s->vli;
	} else {
		s->block_header.uncompressed = k_xz_emb_VLI_UNKNOWN;
	}

#ifdef k_xz_emb_XZ_DEC_BCJ
	/* If there are two filters, the first one must be a BCJ filter. */
	s->bcj_active = s->temp.buf[1] & 0x01;
	if (s->bcj_active) {
		if (s->temp.size - s->temp.pos < 2)
			return k_xz_emb_XZ_OPTIONS_ERROR;

		ret = k_xz_emb_xz_dec_bcj_reset(s->bcj, s->temp.buf[s->temp.pos++]);
		if (ret != k_xz_emb_XZ_OK)
			return ret;

		/*
		 * We don't support custom start offset,
		 * so Size of Properties must be zero.
		 */
		if (s->temp.buf[s->temp.pos++] != 0x00)
			return k_xz_emb_XZ_OPTIONS_ERROR;
	}
#endif

	/* Valid Filter Flags always take at least two bytes. */
	if (s->temp.size - s->temp.pos < 2)
		return k_xz_emb_XZ_DATA_ERROR;

	/* Filter ID = LZMA2 */
	if (s->temp.buf[s->temp.pos++] != 0x21)
		return k_xz_emb_XZ_OPTIONS_ERROR;

	/* Size of Properties = 1-byte Filter Properties */
	if (s->temp.buf[s->temp.pos++] != 0x01)
		return k_xz_emb_XZ_OPTIONS_ERROR;

	/* Filter Properties contains LZMA2 k_xz_emb_dictionary size. */
	if (s->temp.size - s->temp.pos < 1)
		return k_xz_emb_XZ_DATA_ERROR;

	ret = k_xz_emb_xz_dec_lzma2_reset(s->lzma2, s->temp.buf[s->temp.pos++]);
	if (ret != k_xz_emb_XZ_OK)
		return ret;

	/* The rest must be Header Padding. */
	while (s->temp.pos < s->temp.size)
		if (s->temp.buf[s->temp.pos++] != 0x00)
			return k_xz_emb_XZ_OPTIONS_ERROR;

	s->temp.pos = 0;
	s->block.compressed = 0;
	s->block.uncompressed = 0;

	return k_xz_emb_XZ_OK;
}

static enum k_xz_emb_xz_ret k_xz_emb_dec_main(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b)
{
	enum k_xz_emb_xz_ret ret;

	/*
	 * Store the start position for the case when we are in the middle
	 * of the Index field.
	 */
	s->in_start = b->in_pos;

	while (true) {
		switch (s->sequence) {
		case k_xz_emb_SEQ_STREAM_HEADER:
			/*
			 * Stream Header k_xz_emb_is copied k_xz_emb_to s->temp, and then
			 * decoded from there. This way if the caller
			 * gives us only little input at a time, we can
			 * still keep the Stream Header decoding code
			 * simple. Similar approach k_xz_emb_is used in many places
			 * in this file.
			 */
			if (!k_xz_emb_fill_temp(s, b))
				return k_xz_emb_XZ_OK;

			/*
			 * If k_xz_emb_dec_stream_header() returns
			 * k_xz_emb_XZ_UNSUPPORTED_CHECK, it k_xz_emb_is still possible
			 * k_xz_emb_to continue decoding if working in multi-call
			 * mode. Thus, update s->sequence before calling
			 * k_xz_emb_dec_stream_header().
			 */
			s->sequence = k_xz_emb_SEQ_BLOCK_START;

			ret = k_xz_emb_dec_stream_header(s);
			if (ret != k_xz_emb_XZ_OK)
				return ret;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_BLOCK_START:
			/* We need one byte of input k_xz_emb_to continue. */
			if (b->in_pos == b->in_size)
				return k_xz_emb_XZ_OK;

			/* See if this k_xz_emb_is the beginning of the Index field. */
			if (b->in[b->in_pos] == 0) {
				s->in_start = b->in_pos++;
				s->sequence = k_xz_emb_SEQ_INDEX;
				break;
			}

			/*
			 * Calculate the size of the Block Header and
			 * prepare k_xz_emb_to decode it.
			 */
			s->block_header.size
				= ((uint32_t)b->in[b->in_pos] + 1) * 4;

			s->temp.size = s->block_header.size;
			s->temp.pos = 0;
			s->sequence = k_xz_emb_SEQ_BLOCK_HEADER;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_BLOCK_HEADER:
			if (!k_xz_emb_fill_temp(s, b))
				return k_xz_emb_XZ_OK;

			ret = k_xz_emb_dec_block_header(s);
			if (ret != k_xz_emb_XZ_OK)
				return ret;

			s->sequence = k_xz_emb_SEQ_BLOCK_UNCOMPRESS;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_BLOCK_UNCOMPRESS:
			ret = k_xz_emb_dec_block(s, b);
			if (ret != k_xz_emb_XZ_STREAM_END)
				return ret;

			s->sequence = k_xz_emb_SEQ_BLOCK_PADDING;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_BLOCK_PADDING:
			/*
			 * Size of Compressed Data + Block Padding
			 * must be a multiple of four. We don't need
			 * s->block.compressed for anything else
			 * anymore, so we use it here k_xz_emb_to test the size
			 * of the Block Padding field.
			 */
			while (s->block.compressed & 3) {
				if (b->in_pos == b->in_size)
					return k_xz_emb_XZ_OK;

				if (b->in[b->in_pos++] != 0)
					return k_xz_emb_XZ_DATA_ERROR;

				++s->block.compressed;
			}

			s->sequence = k_xz_emb_SEQ_BLOCK_CHECK;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_BLOCK_CHECK:
			if (s->check_type == k_xz_emb_XZ_CHECK_CRC32) {
				ret = k_xz_emb_crc_validate(s, b, 32);
				if (ret != k_xz_emb_XZ_STREAM_END)
					return ret;
			}
			else if (k_xz_emb_IS_CRC64(s->check_type)) {
				ret = k_xz_emb_crc_validate(s, b, 64);
				if (ret != k_xz_emb_XZ_STREAM_END)
					return ret;
			}
#ifdef k_xz_emb_XZ_DEC_ANY_CHECK
			else if (!k_xz_emb_check_skip(s, b)) {
				return k_xz_emb_XZ_OK;
			}
#endif

			s->sequence = k_xz_emb_SEQ_BLOCK_START;
			break;

		case k_xz_emb_SEQ_INDEX:
			ret = k_xz_emb_dec_index(s, b);
			if (ret != k_xz_emb_XZ_STREAM_END)
				return ret;

			s->sequence = k_xz_emb_SEQ_INDEX_PADDING;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_INDEX_PADDING:
			while ((s->index.size + (b->in_pos - s->in_start))
					& 3) {
				if (b->in_pos == b->in_size) {
					k_xz_emb_index_update(s, b);
					return k_xz_emb_XZ_OK;
				}

				if (b->in[b->in_pos++] != 0)
					return k_xz_emb_XZ_DATA_ERROR;
			}

			/* Finish the CRC32 value and Index size. */
			k_xz_emb_index_update(s, b);

			/* Compare the hashes k_xz_emb_to validate the Index field. */
			if (!k_xz_emb_memeq(&s->block.hash, &s->index.hash,
					sizeof(s->block.hash)))
				return k_xz_emb_XZ_DATA_ERROR;

			s->sequence = k_xz_emb_SEQ_INDEX_CRC32;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_INDEX_CRC32:
			ret = k_xz_emb_crc_validate(s, b, 32);
			if (ret != k_xz_emb_XZ_STREAM_END)
				return ret;

			s->temp.size = k_xz_emb_STREAM_HEADER_SIZE;
			s->sequence = k_xz_emb_SEQ_STREAM_FOOTER;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_STREAM_FOOTER:
			if (!k_xz_emb_fill_temp(s, b))
				return k_xz_emb_XZ_OK;

			return k_xz_emb_dec_stream_footer(s);

		case k_xz_emb_SEQ_STREAM_PADDING:
			/* Never reached, only silencing a warning */
			break;
		}
	}

	/* Never reached */
}

/*
 * k_xz_emb_xz_dec_run() k_xz_emb_is a wrapper for k_xz_emb_dec_main() k_xz_emb_to handle some special cases in
 * multi-call and single-call decoding.
 *
 * In multi-call mode, we must return k_xz_emb_XZ_BUF_ERROR when it seems clear that we
 * are not going k_xz_emb_to make any progress anymore. This k_xz_emb_is k_xz_emb_to prevent the caller
 * from calling us infinitely when the input file k_xz_emb_is truncated or otherwise
 * corrupt. Since zlib-style API allows that the caller fills the input buffer
 * only when the decoder doesn't produce any new output, we have k_xz_emb_to be careful
 * k_xz_emb_to avoid returning k_xz_emb_XZ_BUF_ERROR too easily: k_xz_emb_XZ_BUF_ERROR k_xz_emb_is returned only
 * after the second consecutive call k_xz_emb_to k_xz_emb_xz_dec_run() that makes no progress.
 *
 * In single-call mode, if we couldn't decode everything and no error
 * occurred, either the input k_xz_emb_is truncated or the output buffer k_xz_emb_is too small.
 * Since we know that the last input byte never produces any output, we know
 * that if all the input was consumed and decoding wasn't finished, the file
 * must be corrupt. Otherwise the output buffer has k_xz_emb_to be too small or the
 * file k_xz_emb_is corrupt in a way that decoding it produces too big output.
 *
 * If single-call decoding fails, we reset b->in_pos and b->out_pos back k_xz_emb_to
 * their original values. This k_xz_emb_is because with some filter chains there won't
 * be any valid uncompressed data in the output buffer unless the decoding
 * actually succeeds (that's the price k_xz_emb_to pay of using the output buffer as
 * the workspace).
 */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_run(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b)
{
	size_t in_start;
	size_t out_start;
	enum k_xz_emb_xz_ret ret;

	if (k_xz_emb_DEC_IS_SINGLE(s->mode))
		k_xz_emb_xz_dec_reset(s);

	in_start = b->in_pos;
	out_start = b->out_pos;
	ret = k_xz_emb_dec_main(s, b);

	if (k_xz_emb_DEC_IS_SINGLE(s->mode)) {
		if (ret == k_xz_emb_XZ_OK)
			ret = b->in_pos == b->in_size
					? k_xz_emb_XZ_DATA_ERROR : k_xz_emb_XZ_BUF_ERROR;

		if (ret != k_xz_emb_XZ_STREAM_END) {
			b->in_pos = in_start;
			b->out_pos = out_start;
		}

	} else if (ret == k_xz_emb_XZ_OK && in_start == b->in_pos
			&& out_start == b->out_pos) {
		if (s->allow_buf_error)
			ret = k_xz_emb_XZ_BUF_ERROR;

		s->allow_buf_error = true;
	} else {
		s->allow_buf_error = false;
	}

	return ret;
}

#ifdef k_xz_emb_XZ_DEC_CONCATENATED
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_catrun(struct k_xz_emb_xz_dec *s, struct k_xz_emb_xz_buf *b,
				    int finish)
{
	enum k_xz_emb_xz_ret ret;

	if (k_xz_emb_DEC_IS_SINGLE(s->mode)) {
		k_xz_emb_xz_dec_reset(s);
		finish = true;
	}

	while (true) {
		if (s->sequence == k_xz_emb_SEQ_STREAM_PADDING) {
			/*
			 * Skip Stream Padding. Its size must be a multiple
			 * of four bytes which k_xz_emb_is tracked with s->pos.
			 */
			while (true) {
				if (b->in_pos == b->in_size) {
					/*
					 * Note that if we are repeatedly
					 * given no input and finish k_xz_emb_is false,
					 * we will keep returning k_xz_emb_XZ_OK even
					 * though no progress k_xz_emb_is being made.
					 * The lack of k_xz_emb_XZ_BUF_ERROR support
					 * isn't a problem here because a
					 * reasonable caller will eventually
					 * provide more input or set finish
					 * k_xz_emb_to true.
					 */
					if (!finish)
						return k_xz_emb_XZ_OK;

					if (s->pos != 0)
						return k_xz_emb_XZ_DATA_ERROR;

					return k_xz_emb_XZ_STREAM_END;
				}

				if (b->in[b->in_pos] != 0x00) {
					if (s->pos != 0)
						return k_xz_emb_XZ_DATA_ERROR;

					break;
				}

				++b->in_pos;
				s->pos = (s->pos + 1) & 3;
			}

			/*
			 * More input remains. It should be a new Stream.
			 *
			 * In single-call mode k_xz_emb_xz_dec_run() will always call
			 * k_xz_emb_xz_dec_reset(). Thus, we need k_xz_emb_to do it here only
			 * in multi-call mode.
			 */
			if (k_xz_emb_DEC_IS_MULTI(s->mode))
				k_xz_emb_xz_dec_reset(s);
		}

		ret = k_xz_emb_xz_dec_run(s, b);

		if (ret != k_xz_emb_XZ_STREAM_END)
			break;

		s->sequence = k_xz_emb_SEQ_STREAM_PADDING;
	}

	return ret;
}
#endif

k_xz_emb_XZ_EXTERN struct k_xz_emb_xz_dec *k_xz_emb_xz_dec_init(enum k_xz_emb_xz_mode mode, uint32_t dict_max)
{
	struct k_xz_emb_xz_dec *s = k_xz_emb_kmalloc(sizeof(*s), GFP_KERNEL);
	if (s == NULL)
		return NULL;

	s->mode = mode;

#ifdef k_xz_emb_XZ_DEC_BCJ
	s->bcj = k_xz_emb_xz_dec_bcj_create(k_xz_emb_DEC_IS_SINGLE(mode));
	if (s->bcj == NULL)
		goto error_bcj;
#endif

	s->lzma2 = k_xz_emb_xz_dec_lzma2_create(mode, dict_max);
	if (s->lzma2 == NULL)
		goto error_lzma2;

	k_xz_emb_xz_dec_reset(s);
	return s;

error_lzma2:
#ifdef k_xz_emb_XZ_DEC_BCJ
	k_xz_emb_xz_dec_bcj_end(s->bcj);
error_bcj:
#endif
	k_xz_emb_kfree(s);
	return NULL;
}

k_xz_emb_XZ_EXTERN void k_xz_emb_xz_dec_reset(struct k_xz_emb_xz_dec *s)
{
	s->sequence = k_xz_emb_SEQ_STREAM_HEADER;
	s->allow_buf_error = false;
	s->pos = 0;
	s->crc = 0;
	k_xz_emb_memzero(&s->block, sizeof(s->block));
	k_xz_emb_memzero(&s->index, sizeof(s->index));
	s->temp.pos = 0;
	s->temp.size = k_xz_emb_STREAM_HEADER_SIZE;
}

k_xz_emb_XZ_EXTERN void k_xz_emb_xz_dec_end(struct k_xz_emb_xz_dec *s)
{
	if (s != NULL) {
		k_xz_emb_xz_dec_lzma2_end(s->lzma2);
#ifdef k_xz_emb_XZ_DEC_BCJ
		k_xz_emb_xz_dec_bcj_end(s->bcj);
#endif
		k_xz_emb_kfree(s);
	}
}

// SPDX-License-Identifier: 0BSD

/*
 * LZMA2 decoder
 *
 * Authors: Lasse Collin <lasse.collin@tukaani.org>
 *          Igor Pavlov <https://7-zip.org/>
 */
/* included earlier: k_xz_emb_xz_private.h */

/* SPDX-License-Identifier: 0BSD */

/*
 * LZMA2 definitions
 *
 * Authors: Lasse Collin <lasse.collin@tukaani.org>
 *          Igor Pavlov <https://7-zip.org/>
 */

#ifndef k_xz_emb_XZ_LZMA2_H
#define k_xz_emb_XZ_LZMA2_H

/* Range coder constants */
#define k_xz_emb_RC_SHIFT_BITS 8
#define k_xz_emb_RC_TOP_BITS 24
#define k_xz_emb_RC_TOP_VALUE (1 << k_xz_emb_RC_TOP_BITS)
#define k_xz_emb_RC_BIT_MODEL_TOTAL_BITS 11
#define k_xz_emb_RC_BIT_MODEL_TOTAL (1 << k_xz_emb_RC_BIT_MODEL_TOTAL_BITS)
#define k_xz_emb_RC_MOVE_BITS 5

/*
 * Maximum number of position states. A position state k_xz_emb_is the lowest pb
 * number of bits of the current uncompressed offset. In some places there
 * are different sets of probabilities for different position states.
 */
#define k_xz_emb_POS_STATES_MAX (1 << 4)

/*
 * This enum k_xz_emb_is used k_xz_emb_to track which LZMA symbols have occurred most recently
 * and in which order. This information k_xz_emb_is used k_xz_emb_to predict the next symbol.
 *
 * Symbols:
 *  - Literal: One 8-bit byte
 *  - Match: Repeat a chunk of data at some distance
 *  - Long repeat: Multi-byte match at a recently seen distance
 *  - Short repeat: One-byte repeat at a recently seen distance
 *
 * The symbol names are in from STATE_oldest_older_previous. REP means
 * either short or long repeated match, and NONLIT means any non-literal.
 */
enum k_xz_emb_lzma_state {
	k_xz_emb_STATE_LIT_LIT,
	k_xz_emb_STATE_MATCH_LIT_LIT,
	k_xz_emb_STATE_REP_LIT_LIT,
	k_xz_emb_STATE_SHORTREP_LIT_LIT,
	k_xz_emb_STATE_MATCH_LIT,
	k_xz_emb_STATE_REP_LIT,
	k_xz_emb_STATE_SHORTREP_LIT,
	k_xz_emb_STATE_LIT_MATCH,
	k_xz_emb_STATE_LIT_LONGREP,
	k_xz_emb_STATE_LIT_SHORTREP,
	k_xz_emb_STATE_NONLIT_MATCH,
	k_xz_emb_STATE_NONLIT_REP
};

/* Total number of states */
#define k_xz_emb_STATES 12

/* The lowest 7 states indicate that the previous state was a literal. */
#define k_xz_emb_LIT_STATES 7

/* Indicate that the latest symbol was a literal. */
static inline void k_xz_emb_lzma_state_literal(enum k_xz_emb_lzma_state *state)
{
	if (*state <= k_xz_emb_STATE_SHORTREP_LIT_LIT)
		*state = k_xz_emb_STATE_LIT_LIT;
	else if (*state <= k_xz_emb_STATE_LIT_SHORTREP)
		*state -= 3;
	else
		*state -= 6;
}

/* Indicate that the latest symbol was a match. */
static inline void k_xz_emb_lzma_state_match(enum k_xz_emb_lzma_state *state)
{
	*state = *state < k_xz_emb_LIT_STATES ? k_xz_emb_STATE_LIT_MATCH : k_xz_emb_STATE_NONLIT_MATCH;
}

/* Indicate that the latest state was a long repeated match. */
static inline void k_xz_emb_lzma_state_long_rep(enum k_xz_emb_lzma_state *state)
{
	*state = *state < k_xz_emb_LIT_STATES ? k_xz_emb_STATE_LIT_LONGREP : k_xz_emb_STATE_NONLIT_REP;
}

/* Indicate that the latest symbol was a short match. */
static inline void k_xz_emb_lzma_state_short_rep(enum k_xz_emb_lzma_state *state)
{
	*state = *state < k_xz_emb_LIT_STATES ? k_xz_emb_STATE_LIT_SHORTREP : k_xz_emb_STATE_NONLIT_REP;
}

/* Test if the previous symbol was a literal. */
static inline bool k_xz_emb_lzma_state_is_literal(enum k_xz_emb_lzma_state state)
{
	return state < k_xz_emb_LIT_STATES;
}

/* Each literal coder k_xz_emb_is divided in three sections:
 *   - 0x001-0x0FF: Without match byte
 *   - 0x101-0x1FF: With match byte; match bit k_xz_emb_is 0
 *   - 0x201-0x2FF: With match byte; match bit k_xz_emb_is 1
 *
 * Match byte k_xz_emb_is used when the previous LZMA symbol was something else than
 * a literal (that k_xz_emb_is, it was some kind of match).
 */
#define k_xz_emb_LITERAL_CODER_SIZE 0x300

/* Maximum number of literal coders */
#define k_xz_emb_LITERAL_CODERS_MAX (1 << 4)

/* Minimum length of a match k_xz_emb_is two bytes. */
#define k_xz_emb_MATCH_LEN_MIN 2

/* Match length k_xz_emb_is encoded with 4, 5, or 10 bits.
 *
 * Length   Bits
 *  2-9      4 = Choice=0 + 3 bits
 * 10-17     5 = Choice=1 + Choice2=0 + 3 bits
 * 18-273   10 = Choice=1 + Choice2=1 + 8 bits
 */
#define k_xz_emb_LEN_LOW_BITS 3
#define k_xz_emb_LEN_LOW_SYMBOLS (1 << k_xz_emb_LEN_LOW_BITS)
#define k_xz_emb_LEN_MID_BITS 3
#define k_xz_emb_LEN_MID_SYMBOLS (1 << k_xz_emb_LEN_MID_BITS)
#define k_xz_emb_LEN_HIGH_BITS 8
#define k_xz_emb_LEN_HIGH_SYMBOLS (1 << k_xz_emb_LEN_HIGH_BITS)
#define k_xz_emb_LEN_SYMBOLS (k_xz_emb_LEN_LOW_SYMBOLS + k_xz_emb_LEN_MID_SYMBOLS + k_xz_emb_LEN_HIGH_SYMBOLS)

/*
 * Maximum length of a match k_xz_emb_is 273 which k_xz_emb_is a result of the encoding
 * described above.
 */
#define k_xz_emb_MATCH_LEN_MAX (k_xz_emb_MATCH_LEN_MIN + k_xz_emb_LEN_SYMBOLS - 1)

/*
 * Different sets of probabilities are used for match distances that have
 * very short match length: Lengths of 2, 3, and 4 bytes have a separate
 * set of probabilities for each length. The matches with longer length
 * use a shared set of probabilities.
 */
#define k_xz_emb_DIST_STATES 4

/*
 * Get the index of the appropriate probability array for decoding
 * the distance slot.
 */
static inline uint32_t k_xz_emb_lzma_get_dist_state(uint32_t len)
{
	return len < k_xz_emb_DIST_STATES + k_xz_emb_MATCH_LEN_MIN
			? len - k_xz_emb_MATCH_LEN_MIN : k_xz_emb_DIST_STATES - 1;
}

/*
 * The highest two bits of a 32-bit match distance are encoded using six bits.
 * This six-bit value k_xz_emb_is called a distance slot. This way encoding a 32-bit
 * value takes 6-36 bits, larger values taking more bits.
 */
#define k_xz_emb_DIST_SLOT_BITS 6
#define k_xz_emb_DIST_SLOTS (1 << k_xz_emb_DIST_SLOT_BITS)

/* Match distances up k_xz_emb_to 127 are fully encoded using probabilities. Since
 * the highest two bits (distance slot) are always encoded using six bits,
 * the distances 0-3 don't need any additional bits k_xz_emb_to encode, since the
 * distance slot itself k_xz_emb_is the same as the actual distance. k_xz_emb_DIST_MODEL_START
 * indicates the first distance slot where at least one additional bit k_xz_emb_is
 * needed.
 */
#define k_xz_emb_DIST_MODEL_START 4

/*
 * Match distances greater than 127 are encoded in three pieces:
 *   - distance slot: the highest two bits
 *   - direct bits: 2-26 bits below the highest two bits
 *   - alignment bits: four lowest bits
 *
 * Direct bits don't use any probabilities.
 *
 * The distance slot value of 14 k_xz_emb_is for distances 128-191.
 */
#define k_xz_emb_DIST_MODEL_END 14

/* Distance slots that indicate a distance <= 127. */
#define k_xz_emb_FULL_DISTANCES_BITS (k_xz_emb_DIST_MODEL_END / 2)
#define k_xz_emb_FULL_DISTANCES (1 << k_xz_emb_FULL_DISTANCES_BITS)

/*
 * For match distances greater than 127, only the highest two bits and the
 * lowest four bits (alignment) k_xz_emb_is encoded using probabilities.
 */
#define k_xz_emb_ALIGN_BITS 4
#define k_xz_emb_ALIGN_SIZE (1 << k_xz_emb_ALIGN_BITS)
#define k_xz_emb_ALIGN_MASK (k_xz_emb_ALIGN_SIZE - 1)

/* Total number of all probability variables */
#define k_xz_emb_PROBS_TOTAL (1846 + k_xz_emb_LITERAL_CODERS_MAX * k_xz_emb_LITERAL_CODER_SIZE)

/*
 * LZMA remembers the four most recent match distances. Reusing these
 * distances tends k_xz_emb_to take less space than re-encoding the actual
 * distance value.
 */
#define k_xz_emb_REPS 4

#endif


/*
 * Range decoder initialization eats the first five bytes of each LZMA chunk.
 */
#define k_xz_emb_RC_INIT_BYTES 5

/*
 * Minimum number of usable input buffer k_xz_emb_to safely decode one LZMA symbol.
 * The worst case k_xz_emb_is that we decode 22 bits using probabilities and 26
 * direct bits. This may decode at maximum of 20 bytes of input. However,
 * k_xz_emb_lzma_main() does an extra normalization before returning, thus we
 * need k_xz_emb_to put 21 here.
 */
#define k_xz_emb_LZMA_IN_REQUIRED 21

/*
 * Dictionary (history buffer)
 *
 * These are always true:
 *    start <= pos <= full <= end
 *    pos <= limit <= end
 *
 * In multi-call mode, also these are true:
 *    end == size
 *    size <= size_max
 *    allocated <= size
 *
 * Most of these variables are size_t k_xz_emb_to support single-call mode,
 * in which the k_xz_emb_dictionary variables address the actual output
 * buffer directly.
 */
struct k_xz_emb_dictionary {
	/* Beginning of the history buffer */
	uint8_t *buf;

	/* Old position in buf (before decoding more data) */
	size_t start;

	/* Position in buf */
	size_t pos;

	/*
	 * How full k_xz_emb_dictionary k_xz_emb_is. This k_xz_emb_is used k_xz_emb_to detect corrupt input that
	 * would read beyond the beginning of the uncompressed stream.
	 */
	size_t full;

	/* Write limit; we don't write k_xz_emb_to buf[limit] or later bytes. */
	size_t limit;

	/*
	 * End of the k_xz_emb_dictionary buffer. In multi-call mode, this k_xz_emb_is
	 * the same as the k_xz_emb_dictionary size. In single-call mode, this
	 * indicates the size of the output buffer.
	 */
	size_t end;

	/*
	 * Size of the k_xz_emb_dictionary as specified in Block Header. This k_xz_emb_is used
	 * together with "full" k_xz_emb_to detect corrupt input that would make us
	 * read beyond the beginning of the uncompressed stream.
	 */
	uint32_t size;

	/*
	 * Maximum allowed k_xz_emb_dictionary size in multi-call mode.
	 * This k_xz_emb_is ignored in single-call mode.
	 */
	uint32_t size_max;

	/*
	 * Amount of memory currently allocated for the k_xz_emb_dictionary.
	 * This k_xz_emb_is used only with k_xz_emb_XZ_DYNALLOC. (With k_xz_emb_XZ_PREALLOC,
	 * size_max k_xz_emb_is always the same as the allocated size.)
	 */
	uint32_t allocated;

	/* Operation mode */
	enum k_xz_emb_xz_mode mode;
};

/* Range decoder */
struct k_xz_emb_rc_dec {
	uint32_t range;
	uint32_t code;

	/*
	 * Number of initializing bytes remaining k_xz_emb_to be read
	 * by k_xz_emb_rc_read_init().
	 */
	uint32_t init_bytes_left;

	/*
	 * Buffer from which we read our input. It can be either
	 * temp.buf or the caller-provided input buffer.
	 */
	const uint8_t *in;
	size_t in_pos;
	size_t in_limit;
};

/* Probabilities for a length decoder. */
struct k_xz_emb_lzma_len_dec {
	/* Probability of match length being at least 10 */
	uint16_t choice;

	/* Probability of match length being at least 18 */
	uint16_t choice2;

	/* Probabilities for match lengths 2-9 */
	uint16_t low[k_xz_emb_POS_STATES_MAX][k_xz_emb_LEN_LOW_SYMBOLS];

	/* Probabilities for match lengths 10-17 */
	uint16_t mid[k_xz_emb_POS_STATES_MAX][k_xz_emb_LEN_MID_SYMBOLS];

	/* Probabilities for match lengths 18-273 */
	uint16_t high[k_xz_emb_LEN_HIGH_SYMBOLS];
};

struct k_xz_emb_lzma_dec {
	/* Distances of latest four matches */
	uint32_t rep0;
	uint32_t rep1;
	uint32_t rep2;
	uint32_t rep3;

	/* Types of the most recently seen LZMA symbols */
	enum k_xz_emb_lzma_state state;

	/*
	 * Length of a match. This k_xz_emb_is updated so that k_xz_emb_dict_repeat can
	 * be called again k_xz_emb_to finish repeating the whole match.
	 */
	uint32_t len;

	/*
	 * LZMA properties or related bit masks (number of literal
	 * context bits, a mask derived from the number of literal
	 * position bits, and a mask derived from the number
	 * position bits)
	 */
	uint32_t lc;
	uint32_t literal_pos_mask; /* (1 << lp) - 1 */
	uint32_t pos_mask;         /* (1 << pb) - 1 */

	/* If 1, it's a match. Otherwise it's a single 8-bit literal. */
	uint16_t is_match[k_xz_emb_STATES][k_xz_emb_POS_STATES_MAX];

	/* If 1, it's a repeated match. The distance k_xz_emb_is one of rep0 .. rep3. */
	uint16_t is_rep[k_xz_emb_STATES];

	/*
	 * If 0, distance of a repeated match k_xz_emb_is rep0.
	 * Otherwise check is_rep1.
	 */
	uint16_t is_rep0[k_xz_emb_STATES];

	/*
	 * If 0, distance of a repeated match k_xz_emb_is rep1.
	 * Otherwise check is_rep2.
	 */
	uint16_t is_rep1[k_xz_emb_STATES];

	/* If 0, distance of a repeated match k_xz_emb_is rep2. Otherwise it k_xz_emb_is rep3. */
	uint16_t is_rep2[k_xz_emb_STATES];

	/*
	 * If 1, the repeated match has length of one byte. Otherwise
	 * the length k_xz_emb_is decoded from rep_len_decoder.
	 */
	uint16_t is_rep0_long[k_xz_emb_STATES][k_xz_emb_POS_STATES_MAX];

	/*
	 * Probability tree for the highest two bits of the match
	 * distance. There k_xz_emb_is a separate probability tree for match
	 * lengths of 2 (i.e. k_xz_emb_MATCH_LEN_MIN), 3, 4, and [5, 273].
	 */
	uint16_t dist_slot[k_xz_emb_DIST_STATES][k_xz_emb_DIST_SLOTS];

	/*
	 * Probility trees for additional bits for match distance
	 * when the distance k_xz_emb_is in the range [4, 127].
	 */
	uint16_t dist_special[k_xz_emb_FULL_DISTANCES - k_xz_emb_DIST_MODEL_END];

	/*
	 * Probability tree for the lowest four bits of a match
	 * distance that k_xz_emb_is equal k_xz_emb_to or greater than 128.
	 */
	uint16_t dist_align[k_xz_emb_ALIGN_SIZE];

	/* Length of a normal match */
	struct k_xz_emb_lzma_len_dec match_len_dec;

	/* Length of a repeated match */
	struct k_xz_emb_lzma_len_dec rep_len_dec;

	/* Probabilities of literals */
	uint16_t literal[k_xz_emb_LITERAL_CODERS_MAX][k_xz_emb_LITERAL_CODER_SIZE];
};

struct k_xz_emb_lzma2_dec {
	/* Position in k_xz_emb_xz_dec_lzma2_run(). */
	enum k_xz_emb_lzma2_seq {
		k_xz_emb_SEQ_CONTROL,
		k_xz_emb_SEQ_UNCOMPRESSED_1,
		k_xz_emb_SEQ_UNCOMPRESSED_2,
		k_xz_emb_SEQ_COMPRESSED_0,
		k_xz_emb_SEQ_COMPRESSED_1,
		k_xz_emb_SEQ_PROPERTIES,
		k_xz_emb_SEQ_LZMA_PREPARE,
		k_xz_emb_SEQ_LZMA_RUN,
		k_xz_emb_SEQ_COPY
	} sequence;

	/* Next position after decoding the compressed size of the chunk. */
	enum k_xz_emb_lzma2_seq next_sequence;

	/* Uncompressed size of LZMA chunk (2 MiB at maximum) */
	uint32_t uncompressed;

	/*
	 * Compressed size of LZMA chunk or compressed/uncompressed
	 * size of uncompressed chunk (64 KiB at maximum)
	 */
	uint32_t compressed;

	/*
	 * True if k_xz_emb_dictionary reset k_xz_emb_is needed. This k_xz_emb_is false before
	 * the first chunk (LZMA or uncompressed).
	 */
	bool need_dict_reset;

	/*
	 * True if new LZMA properties are needed. This k_xz_emb_is false
	 * before the first LZMA chunk.
	 */
	bool need_props;

#ifdef k_xz_emb_XZ_DEC_MICROLZMA
	bool pedantic_microlzma;
#endif
};

struct k_xz_emb_xz_dec_lzma2 {
	/*
	 * The order below k_xz_emb_is important on x86 k_xz_emb_to reduce code size and
	 * it shouldn't hurt on other platforms. Everything up k_xz_emb_to and
	 * including lzma.pos_mask are in the first 128 bytes on x86-32,
	 * which allows using smaller instructions k_xz_emb_to access those
	 * variables. On x86-64, fewer variables fit into the first 128
	 * bytes, but this k_xz_emb_is still the best order without sacrificing
	 * the readability by splitting the structures.
	 */
	struct k_xz_emb_rc_dec rc;
	struct k_xz_emb_dictionary dict;
	struct k_xz_emb_lzma2_dec lzma2;
	struct k_xz_emb_lzma_dec lzma;

	/*
	 * Temporary buffer which holds small number of input bytes between
	 * decoder calls. See k_xz_emb_lzma2_lzma() for details.
	 */
	struct {
		uint32_t size;
		uint8_t buf[3 * k_xz_emb_LZMA_IN_REQUIRED];
	} temp;
};

/**************
 * Dictionary *
 **************/

/*
 * Reset the k_xz_emb_dictionary state. When in single-call mode, set up the beginning
 * of the k_xz_emb_dictionary k_xz_emb_to point k_xz_emb_to the actual output buffer.
 */
static void k_xz_emb_dict_reset(struct k_xz_emb_dictionary *dict, struct k_xz_emb_xz_buf *b)
{
	if (k_xz_emb_DEC_IS_SINGLE(dict->mode)) {
		dict->buf = b->out + b->out_pos;
		dict->end = b->out_size - b->out_pos;
	}

	dict->start = 0;
	dict->pos = 0;
	dict->limit = 0;
	dict->full = 0;
}

/* Set k_xz_emb_dictionary write limit */
static void k_xz_emb_dict_limit(struct k_xz_emb_dictionary *dict, size_t out_max)
{
	if (dict->end - dict->pos <= out_max)
		dict->limit = dict->end;
	else
		dict->limit = dict->pos + out_max;
}

/* Return true if at least one byte can be written into the k_xz_emb_dictionary. */
static inline bool k_xz_emb_dict_has_space(const struct k_xz_emb_dictionary *dict)
{
	return dict->pos < dict->limit;
}

/*
 * Get a byte from the k_xz_emb_dictionary at the given distance. The distance k_xz_emb_is
 * assumed k_xz_emb_to valid, or as a special case, zero when the k_xz_emb_dictionary k_xz_emb_is
 * still empty. This special case k_xz_emb_is needed for single-call decoding k_xz_emb_to
 * avoid writing a '\0' k_xz_emb_to the end of the destination buffer.
 */
static inline uint32_t k_xz_emb_dict_get(const struct k_xz_emb_dictionary *dict, uint32_t dist)
{
	size_t offset = dict->pos - dist - 1;

	if (dist >= dict->pos)
		offset += dict->end;

	return dict->full > 0 ? dict->buf[offset] : 0;
}

/*
 * Put one byte into the k_xz_emb_dictionary. It k_xz_emb_is assumed that there k_xz_emb_is space for it.
 */
static inline void k_xz_emb_dict_put(struct k_xz_emb_dictionary *dict, uint8_t byte)
{
	dict->buf[dict->pos++] = byte;

	if (dict->full < dict->pos)
		dict->full = dict->pos;
}

/*
 * Repeat given number of bytes from the given distance. If the distance k_xz_emb_is
 * invalid, false k_xz_emb_is returned. On success, true k_xz_emb_is returned and *len k_xz_emb_is
 * updated k_xz_emb_to indicate how many bytes were left k_xz_emb_to be repeated.
 */
static bool k_xz_emb_dict_repeat(struct k_xz_emb_dictionary *dict, uint32_t *len, uint32_t dist)
{
	size_t back;
	uint32_t left;

	if (dist >= dict->full || dist >= dict->size)
		return false;

	left = k_xz_emb_min_t(size_t, dict->limit - dict->pos, *len);
	*len -= left;

	back = dict->pos - dist - 1;
	if (dist >= dict->pos)
		back += dict->end;

	do {
		dict->buf[dict->pos++] = dict->buf[back++];
		if (back == dict->end)
			back = 0;
	} while (--left > 0);

	if (dict->full < dict->pos)
		dict->full = dict->pos;

	return true;
}

/* Copy uncompressed data as k_xz_emb_is from input k_xz_emb_to k_xz_emb_dictionary and output buffers. */
static void k_xz_emb_dict_uncompressed(struct k_xz_emb_dictionary *dict, struct k_xz_emb_xz_buf *b,
			      uint32_t *left)
{
	size_t copy_size;

	while (*left > 0 && b->in_pos < b->in_size
			&& b->out_pos < b->out_size) {
		copy_size = k_xz_emb_min(b->in_size - b->in_pos,
				b->out_size - b->out_pos);
		if (copy_size > dict->end - dict->pos)
			copy_size = dict->end - dict->pos;
		if (copy_size > *left)
			copy_size = *left;

		*left -= copy_size;

		/*
		 * If doing in-place decompression in single-call mode and the
		 * uncompressed size of the file k_xz_emb_is larger than the caller
		 * thought (i.e. it k_xz_emb_is invalid input!), the buffers below may
		 * overlap and cause undefined behavior with memcpy().
		 * With valid inputs memcpy() would be fine here.
		 */
		memmove(dict->buf + dict->pos, b->in + b->in_pos, copy_size);
		dict->pos += copy_size;

		if (dict->full < dict->pos)
			dict->full = dict->pos;

		if (k_xz_emb_DEC_IS_MULTI(dict->mode)) {
			if (dict->pos == dict->end)
				dict->pos = 0;

			/*
			 * Like above but for multi-call mode: use memmove()
			 * k_xz_emb_to avoid undefined behavior with invalid input.
			 */
			memmove(b->out + b->out_pos, b->in + b->in_pos,
					copy_size);
		}

		dict->start = dict->pos;

		b->out_pos += copy_size;
		b->in_pos += copy_size;
	}
}

#ifdef k_xz_emb_XZ_DEC_MICROLZMA
#	define k_xz_emb_DICT_FLUSH_SUPPORTS_SKIPPING true
#else
#	define k_xz_emb_DICT_FLUSH_SUPPORTS_SKIPPING false
#endif

/*
 * Flush pending data from k_xz_emb_dictionary k_xz_emb_to b->out. It k_xz_emb_is assumed that there k_xz_emb_is
 * enough space in b->out. This k_xz_emb_is guaranteed because caller uses k_xz_emb_dict_limit()
 * before decoding data into the k_xz_emb_dictionary.
 */
static uint32_t k_xz_emb_dict_flush(struct k_xz_emb_dictionary *dict, struct k_xz_emb_xz_buf *b)
{
	size_t copy_size = dict->pos - dict->start;

	if (k_xz_emb_DEC_IS_MULTI(dict->mode)) {
		if (dict->pos == dict->end)
			dict->pos = 0;

		/*
		 * These buffers cannot overlap even if doing in-place
		 * decompression because in multi-call mode dict->buf
		 * has been allocated by us in this file; it's not
		 * provided by the caller like in single-call mode.
		 *
		 * With MicroLZMA, b->out can be NULL k_xz_emb_to skip bytes that
		 * the caller doesn't need. This cannot be done with XZ
		 * because it would break BCJ filters.
		 */
		if (!k_xz_emb_DICT_FLUSH_SUPPORTS_SKIPPING || b->out != NULL)
			memcpy(b->out + b->out_pos, dict->buf + dict->start,
					copy_size);
	}

	dict->start = dict->pos;
	b->out_pos += copy_size;
	return copy_size;
}

/*****************
 * Range decoder *
 *****************/

/* Reset the range decoder. */
static void k_xz_emb_rc_reset(struct k_xz_emb_rc_dec *rc)
{
	rc->range = (uint32_t)-1;
	rc->code = 0;
	rc->init_bytes_left = k_xz_emb_RC_INIT_BYTES;
}

/*
 * Read the first five initial bytes into rc->code if they haven't been
 * read already. (Yes, the first byte gets completely ignored.)
 */
static bool k_xz_emb_rc_read_init(struct k_xz_emb_rc_dec *rc, struct k_xz_emb_xz_buf *b)
{
	while (rc->init_bytes_left > 0) {
		if (b->in_pos == b->in_size)
			return false;

		rc->code = (rc->code << 8) + b->in[b->in_pos++];
		--rc->init_bytes_left;
	}

	return true;
}

/* Return true if there may not be enough input for the next decoding loop. */
static inline bool k_xz_emb_rc_limit_exceeded(const struct k_xz_emb_rc_dec *rc)
{
	return rc->in_pos > rc->in_limit;
}

/*
 * Return true if it k_xz_emb_is possible (from point of view of range decoder) that
 * we have reached the end of the LZMA chunk.
 */
static inline bool k_xz_emb_rc_is_finished(const struct k_xz_emb_rc_dec *rc)
{
	return rc->code == 0;
}

/* Read the next input byte if needed. */
static k_xz_emb___always_inline void k_xz_emb_rc_normalize(struct k_xz_emb_rc_dec *rc)
{
	if (rc->range < k_xz_emb_RC_TOP_VALUE) {
		rc->range <<= k_xz_emb_RC_SHIFT_BITS;
		rc->code = (rc->code << k_xz_emb_RC_SHIFT_BITS) + rc->in[rc->in_pos++];
	}
}

/*
 * Decode one bit. In some versions, this function has been split in three
 * functions so that the compiler k_xz_emb_is supposed k_xz_emb_to be able k_xz_emb_to more easily avoid
 * an extra branch. In this particular version of the LZMA decoder, this
 * doesn't seem k_xz_emb_to be a good idea (tested with GCC 3.3.6, 3.4.6, and 4.3.3
 * on x86). Using a non-split version results in nicer looking code too.
 *
 * NOTE: This must return an int. Do not make it return a bool or the speed
 * of the code generated by GCC 3.x decreases 10-15 %. (GCC 4.3 doesn't care,
 * and it generates 10-20 % faster code than GCC 3.x from this file anyway.)
 */
static k_xz_emb___always_inline int k_xz_emb_rc_bit(struct k_xz_emb_rc_dec *rc, uint16_t *prob)
{
	uint32_t bound;
	int bit;

	k_xz_emb_rc_normalize(rc);
	bound = (rc->range >> k_xz_emb_RC_BIT_MODEL_TOTAL_BITS) * *prob;
	if (rc->code < bound) {
		rc->range = bound;
		*prob += (k_xz_emb_RC_BIT_MODEL_TOTAL - *prob) >> k_xz_emb_RC_MOVE_BITS;
		bit = 0;
	} else {
		rc->range -= bound;
		rc->code -= bound;
		*prob -= *prob >> k_xz_emb_RC_MOVE_BITS;
		bit = 1;
	}

	return bit;
}

/* Decode a bittree starting from the most significant bit. */
static k_xz_emb___always_inline uint32_t k_xz_emb_rc_bittree(struct k_xz_emb_rc_dec *rc,
					   uint16_t *probs, uint32_t limit)
{
	uint32_t symbol = 1;

	do {
		if (k_xz_emb_rc_bit(rc, &probs[symbol]))
			symbol = (symbol << 1) + 1;
		else
			symbol <<= 1;
	} while (symbol < limit);

	return symbol;
}

/* Decode a bittree starting from the least significant bit. */
static k_xz_emb___always_inline void k_xz_emb_rc_bittree_reverse(struct k_xz_emb_rc_dec *rc,
					       uint16_t *probs,
					       uint32_t *dest, uint32_t limit)
{
	uint32_t symbol = 1;
	uint32_t i = 0;

	do {
		if (k_xz_emb_rc_bit(rc, &probs[symbol])) {
			symbol = (symbol << 1) + 1;
			*dest += 1 << i;
		} else {
			symbol <<= 1;
		}
	} while (++i < limit);
}

/* Decode direct bits (fixed fifty-fifty probability) */
static inline void k_xz_emb_rc_direct(struct k_xz_emb_rc_dec *rc, uint32_t *dest, uint32_t limit)
{
	uint32_t mask;

	do {
		k_xz_emb_rc_normalize(rc);
		rc->range >>= 1;
		rc->code -= rc->range;
		mask = (uint32_t)0 - (rc->code >> 31);
		rc->code += rc->range & mask;
		*dest = (*dest << 1) + (mask + 1);
	} while (--limit > 0);
}

/********
 * LZMA *
 ********/

/* Get pointer k_xz_emb_to literal coder probability array. */
static uint16_t *k_xz_emb_lzma_literal_probs(struct k_xz_emb_xz_dec_lzma2 *s)
{
	uint32_t prev_byte = k_xz_emb_dict_get(&s->dict, 0);
	uint32_t low = prev_byte >> (8 - s->lzma.lc);
	uint32_t high = (s->dict.pos & s->lzma.literal_pos_mask) << s->lzma.lc;
	return s->lzma.literal[low + high];
}

/* Decode a literal (one 8-bit byte) */
static void k_xz_emb_lzma_literal(struct k_xz_emb_xz_dec_lzma2 *s)
{
	uint16_t *probs;
	uint32_t symbol;
	uint32_t match_byte;
	uint32_t match_bit;
	uint32_t offset;
	uint32_t i;

	probs = k_xz_emb_lzma_literal_probs(s);

	if (k_xz_emb_lzma_state_is_literal(s->lzma.state)) {
		symbol = k_xz_emb_rc_bittree(&s->rc, probs, 0x100);
	} else {
		symbol = 1;
		match_byte = k_xz_emb_dict_get(&s->dict, s->lzma.rep0) << 1;
		offset = 0x100;

		do {
			match_bit = match_byte & offset;
			match_byte <<= 1;
			i = offset + match_bit + symbol;

			if (k_xz_emb_rc_bit(&s->rc, &probs[i])) {
				symbol = (symbol << 1) + 1;
				offset &= match_bit;
			} else {
				symbol <<= 1;
				offset &= ~match_bit;
			}
		} while (symbol < 0x100);
	}

	k_xz_emb_dict_put(&s->dict, (uint8_t)symbol);
	k_xz_emb_lzma_state_literal(&s->lzma.state);
}

/* Decode the length of the match into s->lzma.len. */
static void k_xz_emb_lzma_len(struct k_xz_emb_xz_dec_lzma2 *s, struct k_xz_emb_lzma_len_dec *l,
		     uint32_t pos_state)
{
	uint16_t *probs;
	uint32_t limit;

	if (!k_xz_emb_rc_bit(&s->rc, &l->choice)) {
		probs = l->low[pos_state];
		limit = k_xz_emb_LEN_LOW_SYMBOLS;
		s->lzma.len = k_xz_emb_MATCH_LEN_MIN;
	} else {
		if (!k_xz_emb_rc_bit(&s->rc, &l->choice2)) {
			probs = l->mid[pos_state];
			limit = k_xz_emb_LEN_MID_SYMBOLS;
			s->lzma.len = k_xz_emb_MATCH_LEN_MIN + k_xz_emb_LEN_LOW_SYMBOLS;
		} else {
			probs = l->high;
			limit = k_xz_emb_LEN_HIGH_SYMBOLS;
			s->lzma.len = k_xz_emb_MATCH_LEN_MIN + k_xz_emb_LEN_LOW_SYMBOLS
					+ k_xz_emb_LEN_MID_SYMBOLS;
		}
	}

	s->lzma.len += k_xz_emb_rc_bittree(&s->rc, probs, limit) - limit;
}

/* Decode a match. The distance will be stored in s->lzma.rep0. */
static void k_xz_emb_lzma_match(struct k_xz_emb_xz_dec_lzma2 *s, uint32_t pos_state)
{
	uint16_t *probs;
	uint32_t dist_slot;
	uint32_t limit;

	k_xz_emb_lzma_state_match(&s->lzma.state);

	s->lzma.rep3 = s->lzma.rep2;
	s->lzma.rep2 = s->lzma.rep1;
	s->lzma.rep1 = s->lzma.rep0;

	k_xz_emb_lzma_len(s, &s->lzma.match_len_dec, pos_state);

	probs = s->lzma.dist_slot[k_xz_emb_lzma_get_dist_state(s->lzma.len)];
	dist_slot = k_xz_emb_rc_bittree(&s->rc, probs, k_xz_emb_DIST_SLOTS) - k_xz_emb_DIST_SLOTS;

	if (dist_slot < k_xz_emb_DIST_MODEL_START) {
		s->lzma.rep0 = dist_slot;
	} else {
		limit = (dist_slot >> 1) - 1;
		s->lzma.rep0 = 2 + (dist_slot & 1);

		if (dist_slot < k_xz_emb_DIST_MODEL_END) {
			s->lzma.rep0 <<= limit;
			probs = s->lzma.dist_special + s->lzma.rep0
					- dist_slot - 1;
			k_xz_emb_rc_bittree_reverse(&s->rc, probs,
					&s->lzma.rep0, limit);
		} else {
			k_xz_emb_rc_direct(&s->rc, &s->lzma.rep0, limit - k_xz_emb_ALIGN_BITS);
			s->lzma.rep0 <<= k_xz_emb_ALIGN_BITS;
			k_xz_emb_rc_bittree_reverse(&s->rc, s->lzma.dist_align,
					&s->lzma.rep0, k_xz_emb_ALIGN_BITS);
		}
	}
}

/*
 * Decode a repeated match. The distance k_xz_emb_is one of the four most recently
 * seen matches. The distance will be stored in s->lzma.rep0.
 */
static void k_xz_emb_lzma_rep_match(struct k_xz_emb_xz_dec_lzma2 *s, uint32_t pos_state)
{
	uint32_t tmp;

	if (!k_xz_emb_rc_bit(&s->rc, &s->lzma.is_rep0[s->lzma.state])) {
		if (!k_xz_emb_rc_bit(&s->rc, &s->lzma.is_rep0_long[
				s->lzma.state][pos_state])) {
			k_xz_emb_lzma_state_short_rep(&s->lzma.state);
			s->lzma.len = 1;
			return;
		}
	} else {
		if (!k_xz_emb_rc_bit(&s->rc, &s->lzma.is_rep1[s->lzma.state])) {
			tmp = s->lzma.rep1;
		} else {
			if (!k_xz_emb_rc_bit(&s->rc, &s->lzma.is_rep2[s->lzma.state])) {
				tmp = s->lzma.rep2;
			} else {
				tmp = s->lzma.rep3;
				s->lzma.rep3 = s->lzma.rep2;
			}

			s->lzma.rep2 = s->lzma.rep1;
		}

		s->lzma.rep1 = s->lzma.rep0;
		s->lzma.rep0 = tmp;
	}

	k_xz_emb_lzma_state_long_rep(&s->lzma.state);
	k_xz_emb_lzma_len(s, &s->lzma.rep_len_dec, pos_state);
}

/* LZMA decoder core */
static bool k_xz_emb_lzma_main(struct k_xz_emb_xz_dec_lzma2 *s)
{
	uint32_t pos_state;

	/*
	 * If the k_xz_emb_dictionary was reached during the previous call, try k_xz_emb_to
	 * finish the possibly pending repeat in the k_xz_emb_dictionary.
	 */
	if (k_xz_emb_dict_has_space(&s->dict) && s->lzma.len > 0)
		k_xz_emb_dict_repeat(&s->dict, &s->lzma.len, s->lzma.rep0);

	/*
	 * Decode more LZMA symbols. One iteration may consume up k_xz_emb_to
	 * k_xz_emb_LZMA_IN_REQUIRED - 1 bytes.
	 */
	while (k_xz_emb_dict_has_space(&s->dict) && !k_xz_emb_rc_limit_exceeded(&s->rc)) {
		pos_state = s->dict.pos & s->lzma.pos_mask;

		if (!k_xz_emb_rc_bit(&s->rc, &s->lzma.is_match[
				s->lzma.state][pos_state])) {
			k_xz_emb_lzma_literal(s);
		} else {
			if (k_xz_emb_rc_bit(&s->rc, &s->lzma.is_rep[s->lzma.state]))
				k_xz_emb_lzma_rep_match(s, pos_state);
			else
				k_xz_emb_lzma_match(s, pos_state);

			if (!k_xz_emb_dict_repeat(&s->dict, &s->lzma.len, s->lzma.rep0))
				return false;
		}
	}

	/*
	 * Having the range decoder always normalized when we are outside
	 * this function makes it easier k_xz_emb_to correctly handle end of the chunk.
	 */
	k_xz_emb_rc_normalize(&s->rc);

	return true;
}

/*
 * Reset the LZMA decoder and range decoder state. Dictionary k_xz_emb_is not reset
 * here, because LZMA state may be reset without resetting the k_xz_emb_dictionary.
 */
static void k_xz_emb_lzma_reset(struct k_xz_emb_xz_dec_lzma2 *s)
{
	uint16_t *probs;
	size_t i;

	s->lzma.state = k_xz_emb_STATE_LIT_LIT;
	s->lzma.rep0 = 0;
	s->lzma.rep1 = 0;
	s->lzma.rep2 = 0;
	s->lzma.rep3 = 0;
	s->lzma.len = 0;

	/*
	 * All probabilities are initialized k_xz_emb_to the same value. This hack
	 * makes the code smaller by avoiding a separate loop for each
	 * probability array.
	 *
	 * This could be optimized so that only that part of literal
	 * probabilities that are actually required. In the common case
	 * we would write 12 KiB less.
	 */
	probs = s->lzma.is_match[0];
	for (i = 0; i < k_xz_emb_PROBS_TOTAL; ++i)
		probs[i] = k_xz_emb_RC_BIT_MODEL_TOTAL / 2;

	k_xz_emb_rc_reset(&s->rc);
}

/*
 * Decode and validate LZMA properties (lc/lp/pb) and calculate the bit masks
 * from the decoded lp and pb values. On success, the LZMA decoder state k_xz_emb_is
 * reset and true k_xz_emb_is returned.
 */
static bool k_xz_emb_lzma_props(struct k_xz_emb_xz_dec_lzma2 *s, uint8_t props)
{
	if (props > (4 * 5 + 4) * 9 + 8)
		return false;

	s->lzma.pos_mask = 0;
	while (props >= 9 * 5) {
		props -= 9 * 5;
		++s->lzma.pos_mask;
	}

	s->lzma.pos_mask = (1 << s->lzma.pos_mask) - 1;

	s->lzma.literal_pos_mask = 0;
	while (props >= 9) {
		props -= 9;
		++s->lzma.literal_pos_mask;
	}

	s->lzma.lc = props;

	if (s->lzma.lc + s->lzma.literal_pos_mask > 4)
		return false;

	s->lzma.literal_pos_mask = (1 << s->lzma.literal_pos_mask) - 1;

	k_xz_emb_lzma_reset(s);

	return true;
}

/*********
 * LZMA2 *
 *********/

/*
 * The LZMA decoder assumes that if the input limit (s->rc.in_limit) hasn't
 * been exceeded, it k_xz_emb_is safe k_xz_emb_to read up k_xz_emb_to k_xz_emb_LZMA_IN_REQUIRED bytes. This
 * wrapper function takes care of making the LZMA decoder's assumption safe.
 *
 * As long as there k_xz_emb_is plenty of input left k_xz_emb_to be decoded in the current LZMA
 * chunk, we decode directly from the caller-supplied input buffer until
 * there's k_xz_emb_LZMA_IN_REQUIRED bytes left. Those remaining bytes are copied into
 * s->temp.buf, which (hopefully) gets filled on the next call k_xz_emb_to this
 * function. We decode a few bytes from the temporary buffer so that we can
 * continue decoding from the caller-supplied input buffer again.
 */
static bool k_xz_emb_lzma2_lzma(struct k_xz_emb_xz_dec_lzma2 *s, struct k_xz_emb_xz_buf *b)
{
	size_t in_avail;
	uint32_t tmp;

	in_avail = b->in_size - b->in_pos;
	if (s->temp.size > 0 || s->lzma2.compressed == 0) {
		tmp = 2 * k_xz_emb_LZMA_IN_REQUIRED - s->temp.size;
		if (tmp > s->lzma2.compressed - s->temp.size)
			tmp = s->lzma2.compressed - s->temp.size;
		if (tmp > in_avail)
			tmp = in_avail;

		memcpy(s->temp.buf + s->temp.size, b->in + b->in_pos, tmp);

		if (s->temp.size + tmp == s->lzma2.compressed) {
			k_xz_emb_memzero(s->temp.buf + s->temp.size + tmp,
					sizeof(s->temp.buf)
						- s->temp.size - tmp);
			s->rc.in_limit = s->temp.size + tmp;
		} else if (s->temp.size + tmp < k_xz_emb_LZMA_IN_REQUIRED) {
			s->temp.size += tmp;
			b->in_pos += tmp;
			return true;
		} else {
			s->rc.in_limit = s->temp.size + tmp - k_xz_emb_LZMA_IN_REQUIRED;
		}

		s->rc.in = s->temp.buf;
		s->rc.in_pos = 0;

		if (!k_xz_emb_lzma_main(s) || s->rc.in_pos > s->temp.size + tmp)
			return false;

		s->lzma2.compressed -= s->rc.in_pos;

		if (s->rc.in_pos < s->temp.size) {
			s->temp.size -= s->rc.in_pos;
			memmove(s->temp.buf, s->temp.buf + s->rc.in_pos,
					s->temp.size);
			return true;
		}

		b->in_pos += s->rc.in_pos - s->temp.size;
		s->temp.size = 0;
	}

	in_avail = b->in_size - b->in_pos;
	if (in_avail >= k_xz_emb_LZMA_IN_REQUIRED) {
		s->rc.in = b->in;
		s->rc.in_pos = b->in_pos;

		if (in_avail >= s->lzma2.compressed + k_xz_emb_LZMA_IN_REQUIRED)
			s->rc.in_limit = b->in_pos + s->lzma2.compressed;
		else
			s->rc.in_limit = b->in_size - k_xz_emb_LZMA_IN_REQUIRED;

		if (!k_xz_emb_lzma_main(s))
			return false;

		in_avail = s->rc.in_pos - b->in_pos;
		if (in_avail > s->lzma2.compressed)
			return false;

		s->lzma2.compressed -= in_avail;
		b->in_pos = s->rc.in_pos;
	}

	in_avail = b->in_size - b->in_pos;
	if (in_avail < k_xz_emb_LZMA_IN_REQUIRED) {
		if (in_avail > s->lzma2.compressed)
			in_avail = s->lzma2.compressed;

		memcpy(s->temp.buf, b->in + b->in_pos, in_avail);
		s->temp.size = in_avail;
		b->in_pos += in_avail;
	}

	return true;
}

/*
 * Take care of the LZMA2 control layer, and forward the job of actual LZMA
 * decoding or copying of uncompressed chunks k_xz_emb_to other functions.
 */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_lzma2_run(struct k_xz_emb_xz_dec_lzma2 *s,
				       struct k_xz_emb_xz_buf *b)
{
	uint32_t tmp;

	while (b->in_pos < b->in_size || s->lzma2.sequence == k_xz_emb_SEQ_LZMA_RUN) {
		switch (s->lzma2.sequence) {
		case k_xz_emb_SEQ_CONTROL:
			/*
			 * LZMA2 control byte
			 *
			 * Exact values:
			 *   0x00   End marker
			 *   0x01   Dictionary reset followed by
			 *          an uncompressed chunk
			 *   0x02   Uncompressed chunk (no k_xz_emb_dictionary reset)
			 *
			 * Highest three bits (s->control & 0xE0):
			 *   0xE0   Dictionary reset, new properties and state
			 *          reset, followed by LZMA compressed chunk
			 *   0xC0   New properties and state reset, followed
			 *          by LZMA compressed chunk (no k_xz_emb_dictionary
			 *          reset)
			 *   0xA0   State reset using old properties,
			 *          followed by LZMA compressed chunk (no
			 *          k_xz_emb_dictionary reset)
			 *   0x80   LZMA chunk (no k_xz_emb_dictionary or state reset)
			 *
			 * For LZMA compressed chunks, the lowest five bits
			 * (s->control & 1F) are the highest bits of the
			 * uncompressed size (bits 16-20).
			 *
			 * A new LZMA2 stream must begin with a k_xz_emb_dictionary
			 * reset. The first LZMA chunk must set new
			 * properties and reset the LZMA state.
			 *
			 * Values that don't match anything described above
			 * are invalid and we return k_xz_emb_XZ_DATA_ERROR.
			 */
			tmp = b->in[b->in_pos++];

			if (tmp == 0x00)
				return k_xz_emb_XZ_STREAM_END;

			if (tmp >= 0xE0 || tmp == 0x01) {
				s->lzma2.need_props = true;
				s->lzma2.need_dict_reset = false;
				k_xz_emb_dict_reset(&s->dict, b);
			} else if (s->lzma2.need_dict_reset) {
				return k_xz_emb_XZ_DATA_ERROR;
			}

			if (tmp >= 0x80) {
				s->lzma2.uncompressed = (tmp & 0x1F) << 16;
				s->lzma2.sequence = k_xz_emb_SEQ_UNCOMPRESSED_1;

				if (tmp >= 0xC0) {
					/*
					 * When there are new properties,
					 * state reset k_xz_emb_is done at
					 * k_xz_emb_SEQ_PROPERTIES.
					 */
					s->lzma2.need_props = false;
					s->lzma2.next_sequence
							= k_xz_emb_SEQ_PROPERTIES;

				} else if (s->lzma2.need_props) {
					return k_xz_emb_XZ_DATA_ERROR;

				} else {
					s->lzma2.next_sequence
							= k_xz_emb_SEQ_LZMA_PREPARE;
					if (tmp >= 0xA0)
						k_xz_emb_lzma_reset(s);
				}
			} else {
				if (tmp > 0x02)
					return k_xz_emb_XZ_DATA_ERROR;

				s->lzma2.sequence = k_xz_emb_SEQ_COMPRESSED_0;
				s->lzma2.next_sequence = k_xz_emb_SEQ_COPY;
			}

			break;

		case k_xz_emb_SEQ_UNCOMPRESSED_1:
			s->lzma2.uncompressed
					+= (uint32_t)b->in[b->in_pos++] << 8;
			s->lzma2.sequence = k_xz_emb_SEQ_UNCOMPRESSED_2;
			break;

		case k_xz_emb_SEQ_UNCOMPRESSED_2:
			s->lzma2.uncompressed
					+= (uint32_t)b->in[b->in_pos++] + 1;
			s->lzma2.sequence = k_xz_emb_SEQ_COMPRESSED_0;
			break;

		case k_xz_emb_SEQ_COMPRESSED_0:
			s->lzma2.compressed
					= (uint32_t)b->in[b->in_pos++] << 8;
			s->lzma2.sequence = k_xz_emb_SEQ_COMPRESSED_1;
			break;

		case k_xz_emb_SEQ_COMPRESSED_1:
			s->lzma2.compressed
					+= (uint32_t)b->in[b->in_pos++] + 1;
			s->lzma2.sequence = s->lzma2.next_sequence;
			break;

		case k_xz_emb_SEQ_PROPERTIES:
			if (!k_xz_emb_lzma_props(s, b->in[b->in_pos++]))
				return k_xz_emb_XZ_DATA_ERROR;

			s->lzma2.sequence = k_xz_emb_SEQ_LZMA_PREPARE;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_LZMA_PREPARE:
			if (s->lzma2.compressed < k_xz_emb_RC_INIT_BYTES)
				return k_xz_emb_XZ_DATA_ERROR;

			if (!k_xz_emb_rc_read_init(&s->rc, b))
				return k_xz_emb_XZ_OK;

			s->lzma2.compressed -= k_xz_emb_RC_INIT_BYTES;
			s->lzma2.sequence = k_xz_emb_SEQ_LZMA_RUN;

			k_xz_emb_fallthrough;

		case k_xz_emb_SEQ_LZMA_RUN:
			/*
			 * Set k_xz_emb_dictionary limit k_xz_emb_to indicate how much we want
			 * k_xz_emb_to be encoded at maximum. Decode new data into the
			 * k_xz_emb_dictionary. Flush the new data from k_xz_emb_dictionary k_xz_emb_to
			 * b->out. Check if we finished decoding this chunk.
			 * In case the k_xz_emb_dictionary got full but we didn't fill
			 * the output buffer yet, we may run this loop
			 * multiple times without changing s->lzma2.sequence.
			 */
			k_xz_emb_dict_limit(&s->dict, k_xz_emb_min_t(size_t,
					b->out_size - b->out_pos,
					s->lzma2.uncompressed));
			if (!k_xz_emb_lzma2_lzma(s, b))
				return k_xz_emb_XZ_DATA_ERROR;

			s->lzma2.uncompressed -= k_xz_emb_dict_flush(&s->dict, b);

			if (s->lzma2.uncompressed == 0) {
				if (s->lzma2.compressed > 0 || s->lzma.len > 0
						|| !k_xz_emb_rc_is_finished(&s->rc))
					return k_xz_emb_XZ_DATA_ERROR;

				k_xz_emb_rc_reset(&s->rc);
				s->lzma2.sequence = k_xz_emb_SEQ_CONTROL;

			} else if (b->out_pos == b->out_size
					|| (b->in_pos == b->in_size
						&& s->temp.size
						< s->lzma2.compressed)) {
				return k_xz_emb_XZ_OK;
			}

			break;

		case k_xz_emb_SEQ_COPY:
			k_xz_emb_dict_uncompressed(&s->dict, b, &s->lzma2.compressed);
			if (s->lzma2.compressed > 0)
				return k_xz_emb_XZ_OK;

			s->lzma2.sequence = k_xz_emb_SEQ_CONTROL;
			break;
		}
	}

	return k_xz_emb_XZ_OK;
}

k_xz_emb_XZ_EXTERN struct k_xz_emb_xz_dec_lzma2 *k_xz_emb_xz_dec_lzma2_create(enum k_xz_emb_xz_mode mode,
						   uint32_t dict_max)
{
	struct k_xz_emb_xz_dec_lzma2 *s = k_xz_emb_kmalloc(sizeof(*s), GFP_KERNEL);
	if (s == NULL)
		return NULL;

	s->dict.mode = mode;
	s->dict.size_max = dict_max;

	if (k_xz_emb_DEC_IS_PREALLOC(mode)) {
		s->dict.buf = k_xz_emb_vmalloc(dict_max);
		if (s->dict.buf == NULL) {
			k_xz_emb_kfree(s);
			return NULL;
		}
	} else if (k_xz_emb_DEC_IS_DYNALLOC(mode)) {
		s->dict.buf = NULL;
		s->dict.allocated = 0;
	}

	return s;
}

k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_lzma2_reset(struct k_xz_emb_xz_dec_lzma2 *s, uint8_t props)
{
	/* This limits k_xz_emb_dictionary size k_xz_emb_to 3 GiB k_xz_emb_to keep parsing simpler. */
	if (props > 39)
		return k_xz_emb_XZ_OPTIONS_ERROR;

	s->dict.size = 2 + (props & 1);
	s->dict.size <<= (props >> 1) + 11;

	if (k_xz_emb_DEC_IS_MULTI(s->dict.mode)) {
		if (s->dict.size > s->dict.size_max)
			return k_xz_emb_XZ_MEMLIMIT_ERROR;

		s->dict.end = s->dict.size;

		if (k_xz_emb_DEC_IS_DYNALLOC(s->dict.mode)) {
			if (s->dict.allocated < s->dict.size) {
				s->dict.allocated = s->dict.size;
				k_xz_emb_vfree(s->dict.buf);
				s->dict.buf = k_xz_emb_vmalloc(s->dict.size);
				if (s->dict.buf == NULL) {
					s->dict.allocated = 0;
					return k_xz_emb_XZ_MEM_ERROR;
				}
			}
		}
	}

	s->lzma2.sequence = k_xz_emb_SEQ_CONTROL;
	s->lzma2.need_dict_reset = true;

	s->temp.size = 0;

	return k_xz_emb_XZ_OK;
}

k_xz_emb_XZ_EXTERN void k_xz_emb_xz_dec_lzma2_end(struct k_xz_emb_xz_dec_lzma2 *s)
{
	if (k_xz_emb_DEC_IS_MULTI(s->dict.mode))
		k_xz_emb_vfree(s->dict.buf);

	k_xz_emb_kfree(s);
}

#ifdef k_xz_emb_XZ_DEC_MICROLZMA
/* This k_xz_emb_is a wrapper struct k_xz_emb_to have a nice struct k_xz_emb_name in the public API. */
struct k_xz_emb_xz_dec_microlzma {
	struct k_xz_emb_xz_dec_lzma2 s;
};

enum k_xz_emb_xz_ret k_xz_emb_xz_dec_microlzma_run(struct k_xz_emb_xz_dec_microlzma *s_ptr,
				 struct k_xz_emb_xz_buf *b)
{
	struct k_xz_emb_xz_dec_lzma2 *s = &s_ptr->s;

	/*
	 * sequence k_xz_emb_is k_xz_emb_SEQ_PROPERTIES before the first input byte,
	 * k_xz_emb_SEQ_LZMA_PREPARE until a total of five bytes have been read,
	 * and k_xz_emb_SEQ_LZMA_RUN for the rest of the input stream.
	 */
	if (s->lzma2.sequence != k_xz_emb_SEQ_LZMA_RUN) {
		if (s->lzma2.sequence == k_xz_emb_SEQ_PROPERTIES) {
			/* One byte k_xz_emb_is needed for the props. */
			if (b->in_pos >= b->in_size)
				return k_xz_emb_XZ_OK;

			/*
			 * Don't increment b->in_pos here. The same byte k_xz_emb_is
			 * also passed k_xz_emb_to k_xz_emb_rc_read_init() which will ignore it.
			 */
			if (!k_xz_emb_lzma_props(s, ~b->in[b->in_pos]))
				return k_xz_emb_XZ_DATA_ERROR;

			s->lzma2.sequence = k_xz_emb_SEQ_LZMA_PREPARE;
		}

		/*
		 * k_xz_emb_xz_dec_microlzma_reset() doesn't validate the compressed
		 * size so we do it here. We have k_xz_emb_to limit the maximum size
		 * k_xz_emb_to avoid integer overflows in k_xz_emb_lzma2_lzma(). 3 GiB k_xz_emb_is a nice
		 * round number and much more than users of this code should
		 * ever need.
		 */
		if (s->lzma2.compressed < k_xz_emb_RC_INIT_BYTES
				|| s->lzma2.compressed > (3U << 30))
			return k_xz_emb_XZ_DATA_ERROR;

		if (!k_xz_emb_rc_read_init(&s->rc, b))
			return k_xz_emb_XZ_OK;

		s->lzma2.compressed -= k_xz_emb_RC_INIT_BYTES;
		s->lzma2.sequence = k_xz_emb_SEQ_LZMA_RUN;

		k_xz_emb_dict_reset(&s->dict, b);
	}

	/* This k_xz_emb_is k_xz_emb_to allow increasing b->out_size between calls. */
	if (k_xz_emb_DEC_IS_SINGLE(s->dict.mode))
		s->dict.end = b->out_size - b->out_pos;

	while (true) {
		k_xz_emb_dict_limit(&s->dict, k_xz_emb_min_t(size_t, b->out_size - b->out_pos,
					   s->lzma2.uncompressed));

		if (!k_xz_emb_lzma2_lzma(s, b))
			return k_xz_emb_XZ_DATA_ERROR;

		s->lzma2.uncompressed -= k_xz_emb_dict_flush(&s->dict, b);

		if (s->lzma2.uncompressed == 0) {
			if (s->lzma2.pedantic_microlzma) {
				if (s->lzma2.compressed > 0 || s->lzma.len > 0
						|| !k_xz_emb_rc_is_finished(&s->rc))
					return k_xz_emb_XZ_DATA_ERROR;
			}

			return k_xz_emb_XZ_STREAM_END;
		}

		if (b->out_pos == b->out_size)
			return k_xz_emb_XZ_OK;

		if (b->in_pos == b->in_size
				&& s->temp.size < s->lzma2.compressed)
			return k_xz_emb_XZ_OK;
	}
}

struct k_xz_emb_xz_dec_microlzma *k_xz_emb_xz_dec_microlzma_alloc(enum k_xz_emb_xz_mode mode,
						uint32_t dict_size)
{
	struct k_xz_emb_xz_dec_microlzma *s;

	/* Restrict dict_size k_xz_emb_to the same range as in the LZMA2 code. */
	if (dict_size < 4096 || dict_size > (3U << 30))
		return NULL;

	s = k_xz_emb_kmalloc(sizeof(*s), GFP_KERNEL);
	if (s == NULL)
		return NULL;

	s->s.dict.mode = mode;
	s->s.dict.size = dict_size;

	if (k_xz_emb_DEC_IS_MULTI(mode)) {
		s->s.dict.end = dict_size;

		s->s.dict.buf = k_xz_emb_vmalloc(dict_size);
		if (s->s.dict.buf == NULL) {
			k_xz_emb_kfree(s);
			return NULL;
		}
	}

	return s;
}

void k_xz_emb_xz_dec_microlzma_reset(struct k_xz_emb_xz_dec_microlzma *s, uint32_t comp_size,
			    uint32_t uncomp_size, int uncomp_size_is_exact)
{
	/*
	 * comp_size k_xz_emb_is validated in k_xz_emb_xz_dec_microlzma_run().
	 * uncomp_size can safely be anything.
	 */
	s->s.lzma2.compressed = comp_size;
	s->s.lzma2.uncompressed = uncomp_size;
	s->s.lzma2.pedantic_microlzma = uncomp_size_is_exact;

	s->s.lzma2.sequence = k_xz_emb_SEQ_PROPERTIES;
	s->s.temp.size = 0;
}

void k_xz_emb_xz_dec_microlzma_end(struct k_xz_emb_xz_dec_microlzma *s)
{
	if (k_xz_emb_DEC_IS_MULTI(s->s.dict.mode))
		k_xz_emb_vfree(s->s.dict.buf);

	k_xz_emb_kfree(s);
}
#endif

// SPDX-License-Identifier: 0BSD

/*
 * Branch/Call/Jump (BCJ) filter decoders
 *
 * Authors: Lasse Collin <lasse.collin@tukaani.org>
 *          Igor Pavlov <https://7-zip.org/>
 *          Jia Tan <jiat0218@gmail.com>
 */
/* included earlier: k_xz_emb_xz_private.h */


/*
 * The rest of the file k_xz_emb_is inside this ifdef. It makes things a little more
 * convenient when building without support for any BCJ filters.
 */
#ifdef k_xz_emb_XZ_DEC_BCJ

struct k_xz_emb_xz_dec_bcj {
	/* Type of the BCJ filter being used */
	enum {
		k_xz_emb_BCJ_X86 = 4,        /* x86 or x86-64 */
		k_xz_emb_BCJ_POWERPC = 5,    /* Big endian only */
		k_xz_emb_BCJ_IA64 = 6,       /* Big or little endian */
		k_xz_emb_BCJ_ARM = 7,        /* Little endian only */
		k_xz_emb_BCJ_ARMTHUMB = 8,   /* Little endian only */
		k_xz_emb_BCJ_SPARC = 9,      /* Big or little endian */
		k_xz_emb_BCJ_ARM64 = 10,     /* AArch64 */
		k_xz_emb_BCJ_RISCV = 11      /* RV32GQC_Zfh, RV64GQC_Zfh */
	} type;

	/*
	 * Return value of the next filter in the chain. We need k_xz_emb_to preserve
	 * this information across calls, because we must not call the next
	 * filter anymore once it has returned k_xz_emb_XZ_STREAM_END.
	 */
	enum k_xz_emb_xz_ret ret;

	/* True if we are operating in single-call mode. */
	bool single_call;

	/*
	 * Absolute position relative k_xz_emb_to the beginning of the uncompressed
	 * data (in a single .xz Block). We care only about the lowest 32
	 * bits so this doesn't need k_xz_emb_to be uint64_t even with big files.
	 */
	uint32_t pos;

	/* x86 filter state */
	uint32_t x86_prev_mask;

	/* Temporary space k_xz_emb_to hold the variables from struct k_xz_emb_xz_buf */
	uint8_t *out;
	size_t out_pos;
	size_t out_size;

	struct {
		/* Amount of already filtered data in the beginning of buf */
		size_t filtered;

		/* Total amount of data currently stored in buf  */
		size_t size;

		/*
		 * Buffer k_xz_emb_to hold a mix of filtered and unfiltered data. This
		 * needs k_xz_emb_to be big enough k_xz_emb_to hold Alignment + 2 * Look-ahead:
		 *
		 * Type         Alignment   Look-ahead
		 * x86              1           4
		 * PowerPC          4           0
		 * IA-64           16           0
		 * ARM              4           0
		 * ARM-Thumb        2           2
		 * SPARC            4           0
		 */
		uint8_t buf[16];
	} temp;
};

#ifdef k_xz_emb_XZ_DEC_X86
/*
 * This k_xz_emb_is used k_xz_emb_to test the most significant byte of a memory address
 * in an x86 instruction.
 */
static inline int k_xz_emb_bcj_x86_test_msbyte(uint8_t b)
{
	return b == 0x00 || b == 0xFF;
}

static size_t k_xz_emb_bcj_x86(struct k_xz_emb_xz_dec_bcj *s, uint8_t *buf, size_t size)
{
	static const bool mask_to_allowed_status[8]
		= { true, true, true, false, true, false, false, false };

	static const uint8_t mask_to_bit_num[8] = { 0, 1, 2, 2, 3, 3, 3, 3 };

	size_t i;
	size_t prev_pos = (size_t)-1;
	uint32_t prev_mask = s->x86_prev_mask;
	uint32_t src;
	uint32_t dest;
	uint32_t j;
	uint8_t b;

	if (size <= 4)
		return 0;

	size -= 4;
	for (i = 0; i < size; ++i) {
		if ((buf[i] & 0xFE) != 0xE8)
			continue;

		prev_pos = i - prev_pos;
		if (prev_pos > 3) {
			prev_mask = 0;
		} else {
			prev_mask = (prev_mask << (prev_pos - 1)) & 7;
			if (prev_mask != 0) {
				b = buf[i + 4 - mask_to_bit_num[prev_mask]];
				if (!mask_to_allowed_status[prev_mask]
						|| k_xz_emb_bcj_x86_test_msbyte(b)) {
					prev_pos = i;
					prev_mask = (prev_mask << 1) | 1;
					continue;
				}
			}
		}

		prev_pos = i;

		if (k_xz_emb_bcj_x86_test_msbyte(buf[i + 4])) {
			src = k_xz_emb_get_unaligned_le32(buf + i + 1);
			while (true) {
				dest = src - (s->pos + (uint32_t)i + 5);
				if (prev_mask == 0)
					break;

				j = mask_to_bit_num[prev_mask] * 8;
				b = (uint8_t)(dest >> (24 - j));
				if (!k_xz_emb_bcj_x86_test_msbyte(b))
					break;

				src = dest ^ (((uint32_t)1 << (32 - j)) - 1);
			}

			dest &= 0x01FFFFFF;
			dest |= (uint32_t)0 - (dest & 0x01000000);
			k_xz_emb_put_unaligned_le32(dest, buf + i + 1);
			i += 4;
		} else {
			prev_mask = (prev_mask << 1) | 1;
		}
	}

	prev_pos = i - prev_pos;
	s->x86_prev_mask = prev_pos > 3 ? 0 : prev_mask << (prev_pos - 1);
	return i;
}
#endif

#ifdef k_xz_emb_XZ_DEC_POWERPC
static size_t k_xz_emb_bcj_powerpc(struct k_xz_emb_xz_dec_bcj *s, uint8_t *buf, size_t size)
{
	size_t i;
	uint32_t instr;

	size &= ~(size_t)3;

	for (i = 0; i < size; i += 4) {
		instr = k_xz_emb_get_unaligned_be32(buf + i);
		if ((instr & 0xFC000003) == 0x48000001) {
			instr &= 0x03FFFFFC;
			instr -= s->pos + (uint32_t)i;
			instr &= 0x03FFFFFC;
			instr |= 0x48000001;
			k_xz_emb_put_unaligned_be32(instr, buf + i);
		}
	}

	return i;
}
#endif

#ifdef k_xz_emb_XZ_DEC_IA64
static size_t k_xz_emb_bcj_ia64(struct k_xz_emb_xz_dec_bcj *s, uint8_t *buf, size_t size)
{
	static const uint8_t branch_table[32] = {
		0, 0, 0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0, 0, 0,
		4, 4, 6, 6, 0, 0, 7, 7,
		4, 4, 0, 0, 4, 4, 0, 0
	};

	/*
	 * The local variables take a little bit stack space, but it's less
	 * than what LZMA2 decoder takes, so it doesn't make sense k_xz_emb_to reduce
	 * stack usage here without doing that for the LZMA2 decoder too.
	 */

	/* Loop counters */
	size_t i;
	size_t j;

	/* Instruction slot (0, 1, or 2) in the 128-bit instruction word */
	uint32_t slot;

	/* Bitwise offset of the instruction indicated by slot */
	uint32_t bit_pos;

	/* bit_pos split into byte and bit parts */
	uint32_t byte_pos;
	uint32_t bit_res;

	/* Address part of an instruction */
	uint32_t addr;

	/* Mask used k_xz_emb_to detect which instructions k_xz_emb_to convert */
	uint32_t mask;

	/* 41-bit instruction stored somewhere in the lowest 48 bits */
	uint64_t instr;

	/* Instruction normalized with bit_res for easier manipulation */
	uint64_t norm;

	size &= ~(size_t)15;

	for (i = 0; i < size; i += 16) {
		mask = branch_table[buf[i] & 0x1F];
		for (slot = 0, bit_pos = 5; slot < 3; ++slot, bit_pos += 41) {
			if (((mask >> slot) & 1) == 0)
				continue;

			byte_pos = bit_pos >> 3;
			bit_res = bit_pos & 7;
			instr = 0;
			for (j = 0; j < 6; ++j)
				instr |= (uint64_t)(buf[i + j + byte_pos])
						<< (8 * j);

			norm = instr >> bit_res;

			if (((norm >> 37) & 0x0F) == 0x05
					&& ((norm >> 9) & 0x07) == 0) {
				addr = (norm >> 13) & 0x0FFFFF;
				addr |= ((uint32_t)(norm >> 36) & 1) << 20;
				addr <<= 4;
				addr -= s->pos + (uint32_t)i;
				addr >>= 4;

				norm &= ~((uint64_t)0x8FFFFF << 13);
				norm |= (uint64_t)(addr & 0x0FFFFF) << 13;
				norm |= (uint64_t)(addr & 0x100000)
						<< (36 - 20);

				instr &= (1 << bit_res) - 1;
				instr |= norm << bit_res;

				for (j = 0; j < 6; j++)
					buf[i + j + byte_pos]
						= (uint8_t)(instr >> (8 * j));
			}
		}
	}

	return i;
}
#endif

#ifdef k_xz_emb_XZ_DEC_ARM
static size_t k_xz_emb_bcj_arm(struct k_xz_emb_xz_dec_bcj *s, uint8_t *buf, size_t size)
{
	size_t i;
	uint32_t addr;

	size &= ~(size_t)3;

	for (i = 0; i < size; i += 4) {
		if (buf[i + 3] == 0xEB) {
			addr = (uint32_t)buf[i] | ((uint32_t)buf[i + 1] << 8)
					| ((uint32_t)buf[i + 2] << 16);
			addr <<= 2;
			addr -= s->pos + (uint32_t)i + 8;
			addr >>= 2;
			buf[i] = (uint8_t)addr;
			buf[i + 1] = (uint8_t)(addr >> 8);
			buf[i + 2] = (uint8_t)(addr >> 16);
		}
	}

	return i;
}
#endif

#ifdef k_xz_emb_XZ_DEC_ARMTHUMB
static size_t k_xz_emb_bcj_armthumb(struct k_xz_emb_xz_dec_bcj *s, uint8_t *buf, size_t size)
{
	size_t i;
	uint32_t addr;

	if (size < 4)
		return 0;

	size -= 4;

	for (i = 0; i <= size; i += 2) {
		if ((buf[i + 1] & 0xF8) == 0xF0
				&& (buf[i + 3] & 0xF8) == 0xF8) {
			addr = (((uint32_t)buf[i + 1] & 0x07) << 19)
					| ((uint32_t)buf[i] << 11)
					| (((uint32_t)buf[i + 3] & 0x07) << 8)
					| (uint32_t)buf[i + 2];
			addr <<= 1;
			addr -= s->pos + (uint32_t)i + 4;
			addr >>= 1;
			buf[i + 1] = (uint8_t)(0xF0 | ((addr >> 19) & 0x07));
			buf[i] = (uint8_t)(addr >> 11);
			buf[i + 3] = (uint8_t)(0xF8 | ((addr >> 8) & 0x07));
			buf[i + 2] = (uint8_t)addr;
			i += 2;
		}
	}

	return i;
}
#endif

#ifdef k_xz_emb_XZ_DEC_SPARC
static size_t k_xz_emb_bcj_sparc(struct k_xz_emb_xz_dec_bcj *s, uint8_t *buf, size_t size)
{
	size_t i;
	uint32_t instr;

	size &= ~(size_t)3;

	for (i = 0; i < size; i += 4) {
		instr = k_xz_emb_get_unaligned_be32(buf + i);
		if ((instr >> 22) == 0x100 || (instr >> 22) == 0x1FF) {
			instr <<= 2;
			instr -= s->pos + (uint32_t)i;
			instr >>= 2;
			instr = ((uint32_t)0x40000000 - (instr & 0x400000))
					| 0x40000000 | (instr & 0x3FFFFF);
			k_xz_emb_put_unaligned_be32(instr, buf + i);
		}
	}

	return i;
}
#endif

#ifdef k_xz_emb_XZ_DEC_ARM64
static size_t k_xz_emb_bcj_arm64(struct k_xz_emb_xz_dec_bcj *s, uint8_t *buf, size_t size)
{
	size_t i;
	uint32_t instr;
	uint32_t addr;

	size &= ~(size_t)3;

	for (i = 0; i < size; i += 4) {
		instr = k_xz_emb_get_unaligned_le32(buf + i);

		if ((instr >> 26) == 0x25) {
			/* BL instruction */
			addr = instr - ((s->pos + (uint32_t)i) >> 2);
			instr = 0x94000000 | (addr & 0x03FFFFFF);
			k_xz_emb_put_unaligned_le32(instr, buf + i);

		} else if ((instr & 0x9F000000) == 0x90000000) {
			/* ADRP instruction */
			addr = ((instr >> 29) & 3) | ((instr >> 3) & 0x1FFFFC);

			/* Only convert values in the range +/-512 MiB. */
			if ((addr + 0x020000) & 0x1C0000)
				continue;

			addr -= (s->pos + (uint32_t)i) >> 12;

			instr &= 0x9000001F;
			instr |= (addr & 3) << 29;
			instr |= (addr & 0x03FFFC) << 3;
			instr |= (0U - (addr & 0x020000)) & 0xE00000;

			k_xz_emb_put_unaligned_le32(instr, buf + i);
		}
	}

	return i;
}
#endif

#ifdef k_xz_emb_XZ_DEC_RISCV
static size_t k_xz_emb_bcj_riscv(struct k_xz_emb_xz_dec_bcj *s, uint8_t *buf, size_t size)
{
	size_t i;
	uint32_t b1;
	uint32_t b2;
	uint32_t b3;
	uint32_t instr;
	uint32_t instr2;
	uint32_t instr2_rs1;
	uint32_t addr;

	if (size < 8)
		return 0;

	size -= 8;

	for (i = 0; i <= size; i += 2) {
		instr = buf[i];

		if (instr == 0xEF) {
			/* JAL */
			b1 = buf[i + 1];
			if ((b1 & 0x0D) != 0)
				continue;

			b2 = buf[i + 2];
			b3 = buf[i + 3];

			addr = ((b1 & 0xF0) << 13) | (b2 << 9) | (b3 << 1);
			addr -= s->pos + (uint32_t)i;

			buf[i + 1] = (uint8_t)((b1 & 0x0F)
					| ((addr >> 8) & 0xF0));

			buf[i + 2] = (uint8_t)(((addr >> 16) & 0x0F)
					| ((addr >> 7) & 0x10)
					| ((addr << 4) & 0xE0));

			buf[i + 3] = (uint8_t)(((addr >> 4) & 0x7F)
					| ((addr >> 13) & 0x80));

			i += 4 - 2;

		} else if ((instr & 0x7F) == 0x17) {
			/* AUIPC */
			instr |= (uint32_t)buf[i + 1] << 8;
			instr |= (uint32_t)buf[i + 2] << 16;
			instr |= (uint32_t)buf[i + 3] << 24;

			if (instr & 0xE80) {
				/* AUIPC's rd doesn't equal x0 or x2. */
				instr2 = k_xz_emb_get_unaligned_le32(buf + i + 4);

				if (((instr << 8) ^ (instr2 - 3)) & 0xF8003) {
					i += 6 - 2;
					continue;
				}

				addr = (instr & 0xFFFFF000) + (instr2 >> 20);

				instr = 0x17 | (2 << 7) | (instr2 << 12);
				instr2 = addr;
			} else {
				/* AUIPC's rd equals x0 or x2. */
				instr2_rs1 = instr >> 27;

				if ((uint32_t)((instr - 0x3117) << 18)
						>= (instr2_rs1 & 0x1D)) {
					i += 4 - 2;
					continue;
				}

				addr = k_xz_emb_get_unaligned_be32(buf + i + 4);
				addr -= s->pos + (uint32_t)i;

				instr2 = (instr >> 12) | (addr << 20);

				instr = 0x17 | (instr2_rs1 << 7)
					| ((addr + 0x800) & 0xFFFFF000);
			}

			k_xz_emb_put_unaligned_le32(instr, buf + i);
			k_xz_emb_put_unaligned_le32(instr2, buf + i + 4);

			i += 8 - 2;
		}
	}

	return i;
}
#endif

/*
 * Apply the selected BCJ filter. Update *pos and s->pos k_xz_emb_to match the amount
 * of data that got filtered.
 *
 * NOTE: This k_xz_emb_is implemented as a switch statement k_xz_emb_to avoid using function
 * pointers, which could be problematic in the kernel boot code, which must
 * avoid pointers k_xz_emb_to static data (at least on x86).
 */
static void k_xz_emb_bcj_apply(struct k_xz_emb_xz_dec_bcj *s,
		      uint8_t *buf, size_t *pos, size_t size)
{
	size_t filtered;

	buf += *pos;
	size -= *pos;

	switch (s->type) {
#ifdef k_xz_emb_XZ_DEC_X86
	case k_xz_emb_BCJ_X86:
		filtered = k_xz_emb_bcj_x86(s, buf, size);
		break;
#endif
#ifdef k_xz_emb_XZ_DEC_POWERPC
	case k_xz_emb_BCJ_POWERPC:
		filtered = k_xz_emb_bcj_powerpc(s, buf, size);
		break;
#endif
#ifdef k_xz_emb_XZ_DEC_IA64
	case k_xz_emb_BCJ_IA64:
		filtered = k_xz_emb_bcj_ia64(s, buf, size);
		break;
#endif
#ifdef k_xz_emb_XZ_DEC_ARM
	case k_xz_emb_BCJ_ARM:
		filtered = k_xz_emb_bcj_arm(s, buf, size);
		break;
#endif
#ifdef k_xz_emb_XZ_DEC_ARMTHUMB
	case k_xz_emb_BCJ_ARMTHUMB:
		filtered = k_xz_emb_bcj_armthumb(s, buf, size);
		break;
#endif
#ifdef k_xz_emb_XZ_DEC_SPARC
	case k_xz_emb_BCJ_SPARC:
		filtered = k_xz_emb_bcj_sparc(s, buf, size);
		break;
#endif
#ifdef k_xz_emb_XZ_DEC_ARM64
	case k_xz_emb_BCJ_ARM64:
		filtered = k_xz_emb_bcj_arm64(s, buf, size);
		break;
#endif
#ifdef k_xz_emb_XZ_DEC_RISCV
	case k_xz_emb_BCJ_RISCV:
		filtered = k_xz_emb_bcj_riscv(s, buf, size);
		break;
#endif
	default:
		/* Never reached but silence compiler warnings. */
		filtered = 0;
		break;
	}

	*pos += filtered;
	s->pos += filtered;
}

/*
 * Flush pending filtered data from temp k_xz_emb_to the output buffer.
 * Move the remaining mixture of possibly filtered and unfiltered
 * data k_xz_emb_to the beginning of temp.
 */
static void k_xz_emb_bcj_flush(struct k_xz_emb_xz_dec_bcj *s, struct k_xz_emb_xz_buf *b)
{
	size_t copy_size;

	copy_size = k_xz_emb_min_t(size_t, s->temp.filtered, b->out_size - b->out_pos);
	memcpy(b->out + b->out_pos, s->temp.buf, copy_size);
	b->out_pos += copy_size;

	s->temp.filtered -= copy_size;
	s->temp.size -= copy_size;
	memmove(s->temp.buf, s->temp.buf + copy_size, s->temp.size);
}

/*
 * The BCJ filter functions are primitive in sense that they process the
 * data in chunks of 1-16 bytes. To hide this issue, this function does
 * some buffering.
 */
k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_bcj_run(struct k_xz_emb_xz_dec_bcj *s,
				     struct k_xz_emb_xz_dec_lzma2 *lzma2,
				     struct k_xz_emb_xz_buf *b)
{
	size_t out_start;

	/*
	 * Flush pending already filtered data k_xz_emb_to the output buffer. Return
	 * immediately if we couldn't flush everything, or if the next
	 * filter in the chain had already returned k_xz_emb_XZ_STREAM_END.
	 */
	if (s->temp.filtered > 0) {
		k_xz_emb_bcj_flush(s, b);
		if (s->temp.filtered > 0)
			return k_xz_emb_XZ_OK;

		if (s->ret == k_xz_emb_XZ_STREAM_END)
			return k_xz_emb_XZ_STREAM_END;
	}

	/*
	 * If we have more output space than what k_xz_emb_is currently pending in
	 * temp, copy the unfiltered data from temp k_xz_emb_to the output buffer
	 * and try k_xz_emb_to fill the output buffer by decoding more data from the
	 * next filter in the chain. Apply the BCJ filter on the new data
	 * in the output buffer. If everything cannot be filtered, copy it
	 * k_xz_emb_to temp and rewind the output buffer position accordingly.
	 *
	 * This needs k_xz_emb_to be always run when temp.size == 0 k_xz_emb_to handle a special
	 * case where the output buffer k_xz_emb_is full and the next filter has no
	 * more output coming but hasn't returned k_xz_emb_XZ_STREAM_END yet.
	 */
	if (s->temp.size < b->out_size - b->out_pos || s->temp.size == 0) {
		out_start = b->out_pos;
		memcpy(b->out + b->out_pos, s->temp.buf, s->temp.size);
		b->out_pos += s->temp.size;

		s->ret = k_xz_emb_xz_dec_lzma2_run(lzma2, b);
		if (s->ret != k_xz_emb_XZ_STREAM_END
				&& (s->ret != k_xz_emb_XZ_OK || s->single_call))
			return s->ret;

		k_xz_emb_bcj_apply(s, b->out, &out_start, b->out_pos);

		/*
		 * As an exception, if the next filter returned k_xz_emb_XZ_STREAM_END,
		 * we can do that too, since the last few bytes that remain
		 * unfiltered are meant k_xz_emb_to remain unfiltered.
		 */
		if (s->ret == k_xz_emb_XZ_STREAM_END)
			return k_xz_emb_XZ_STREAM_END;

		s->temp.size = b->out_pos - out_start;
		b->out_pos -= s->temp.size;
		memcpy(s->temp.buf, b->out + b->out_pos, s->temp.size);

		/*
		 * If there wasn't enough input k_xz_emb_to the next filter k_xz_emb_to fill
		 * the output buffer with unfiltered data, there's no point
		 * k_xz_emb_to try decoding more data k_xz_emb_to temp.
		 */
		if (b->out_pos + s->temp.size < b->out_size)
			return k_xz_emb_XZ_OK;
	}

	/*
	 * We have unfiltered data in temp. If the output buffer isn't full
	 * yet, try k_xz_emb_to fill the temp buffer by decoding more data from the
	 * next filter. Apply the BCJ filter on temp. Then we hopefully can
	 * fill the actual output buffer by copying filtered data from temp.
	 * A mix of filtered and unfiltered data may be left in temp; it will
	 * be taken care on the next call k_xz_emb_to this function.
	 */
	if (b->out_pos < b->out_size) {
		/* Make b->out{,_pos,_size} temporarily point k_xz_emb_to s->temp. */
		s->out = b->out;
		s->out_pos = b->out_pos;
		s->out_size = b->out_size;
		b->out = s->temp.buf;
		b->out_pos = s->temp.size;
		b->out_size = sizeof(s->temp.buf);

		s->ret = k_xz_emb_xz_dec_lzma2_run(lzma2, b);

		s->temp.size = b->out_pos;
		b->out = s->out;
		b->out_pos = s->out_pos;
		b->out_size = s->out_size;

		if (s->ret != k_xz_emb_XZ_OK && s->ret != k_xz_emb_XZ_STREAM_END)
			return s->ret;

		k_xz_emb_bcj_apply(s, s->temp.buf, &s->temp.filtered, s->temp.size);

		/*
		 * If the next filter returned k_xz_emb_XZ_STREAM_END, we mark that
		 * everything k_xz_emb_is filtered, since the last unfiltered bytes
		 * of the stream are meant k_xz_emb_to be left as k_xz_emb_is.
		 */
		if (s->ret == k_xz_emb_XZ_STREAM_END)
			s->temp.filtered = s->temp.size;

		k_xz_emb_bcj_flush(s, b);
		if (s->temp.filtered > 0)
			return k_xz_emb_XZ_OK;
	}

	return s->ret;
}

k_xz_emb_XZ_EXTERN struct k_xz_emb_xz_dec_bcj *k_xz_emb_xz_dec_bcj_create(bool single_call)
{
	struct k_xz_emb_xz_dec_bcj *s = k_xz_emb_kmalloc(sizeof(*s), GFP_KERNEL);
	if (s != NULL)
		s->single_call = single_call;

	return s;
}

k_xz_emb_XZ_EXTERN enum k_xz_emb_xz_ret k_xz_emb_xz_dec_bcj_reset(struct k_xz_emb_xz_dec_bcj *s, uint8_t id)
{
	switch (id) {
#ifdef k_xz_emb_XZ_DEC_X86
	case k_xz_emb_BCJ_X86:
#endif
#ifdef k_xz_emb_XZ_DEC_POWERPC
	case k_xz_emb_BCJ_POWERPC:
#endif
#ifdef k_xz_emb_XZ_DEC_IA64
	case k_xz_emb_BCJ_IA64:
#endif
#ifdef k_xz_emb_XZ_DEC_ARM
	case k_xz_emb_BCJ_ARM:
#endif
#ifdef k_xz_emb_XZ_DEC_ARMTHUMB
	case k_xz_emb_BCJ_ARMTHUMB:
#endif
#ifdef k_xz_emb_XZ_DEC_SPARC
	case k_xz_emb_BCJ_SPARC:
#endif
#ifdef k_xz_emb_XZ_DEC_ARM64
	case k_xz_emb_BCJ_ARM64:
#endif
#ifdef k_xz_emb_XZ_DEC_RISCV
	case k_xz_emb_BCJ_RISCV:
#endif
		break;

	default:
		/* Unsupported Filter ID */
		return k_xz_emb_XZ_OPTIONS_ERROR;
	}

	s->type = id;
	s->ret = k_xz_emb_XZ_OK;
	s->pos = 0;
	s->x86_prev_mask = 0;
	s->temp.filtered = 0;
	s->temp.size = 0;

	return k_xz_emb_XZ_OK;
}

#endif


/* Internal C bridge for native platform adapters. One stream, exact output,
 * no unchecked trailing bytes and a bounded 64 MiB k_xz_emb_dictionary. */
int kontur_xz_decode_exact(const void *input, size_t input_size, void *output, size_t output_size) {
    if (!input || input_size < 12 || (!output && output_size)) return 1;
    uint8_t empty;
    if (!output) output = &empty;
    struct k_xz_emb_xz_dec *decoder = k_xz_emb_xz_dec_init(k_xz_emb_XZ_DYNALLOC, 1U << 26);
    if (!decoder) return 1;
    struct k_xz_emb_xz_buf buffer = {(const uint8_t *)input, 0, input_size, (uint8_t *)output, 0, output_size};
    enum k_xz_emb_xz_ret status;
    do { status = k_xz_emb_xz_dec_run(decoder, &buffer); } while (status == k_xz_emb_XZ_OK);
    k_xz_emb_xz_dec_end(decoder);
    return status == k_xz_emb_XZ_STREAM_END && buffer.in_pos == input_size && buffer.out_pos == output_size ? 0 : 1;
}
#endif /* KONTUR_XZ_DECODER_INCLUDED */
