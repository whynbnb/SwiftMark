//
//  memmark_read_write.c
//  memark
//
//  Created by Hidetomo Katsura on 12/27/19.
//  Copyright © 2019 Katsura Shareware. All rights reserved.
//

//
// C functions for memory benchmark
//
// clang: requires the -mavx2 C compiler flag
//

#include "memmark_read_write.h"

// bzero
#include <strings.h>
#include <stdint.h>
#include <string.h>

#ifdef __arm64__

//
// use the 128-bit float32x4 (16-byte) vector register.
// NOTE: v0 and q0 are the same register.
//
// https://developer.arm.com/documentation/102374/0101/Registers-in-AArch64---general-purpose-registers
//
#define USE_FLOAT_128BIT 1

// temporal block read
void *tbread(void *dst, const void *src, size_t bs)
{
#if USE_FLOAT_128BIT
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        "ldp    q0, q1, [%0]\n"
        "ldp    q2, q3, [%0, #0x20]\n"
        "add    %0, %0, #0x40\n"
        "subs   %1, %1, #0x40\n"
        "b.hi   BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */ /* output */
        : "0"(src) /* %0 */, "1"(bs) /* %1 */ /* input */
        : "v0", "v1", "v2", "v3" /* clobbered */
    );
#else
    uint64_t x8, x9, x10, x11;
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        "ldp    %2, %3, [%0]\n"
        "ldp    %4, %5, [%0, #0x10]\n"
        "add    %0, %0, #0x20\n"
        "subs   %1, %1, #0x20\n"
        "b.hi   BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */, "=r"(x8) /* %2 */, "=r"(x9) /* %3 */, "=r"(x10) /* %4 */, "=r"(x11) /* %5 */ /* output */
        : "0"(src) /* %6 */, "1"(bs) /* %7 */ /* input */
        : /* clobbered */
    );
#endif
    return dst;
}

// non-temporal block read
void *ntbread(void *dst, const void *src, size_t bs)
{
#if USE_FLOAT_128BIT
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        "ldnp   q0, q1, [%0]\n"
        "ldnp   q2, q3, [%0, #0x20]\n"
        "add    %0, %0, #0x40\n"
        "subs   %1, %1, #0x40\n"
        "b.hi   BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */ /* output */
        : "0"(src) /* %0 */, "1"(bs) /* %1 */ /* input */
        : "v0", "v1", "v2", "v3" /* clobbered */
    );
#else
    uint64_t x8, x9, x10, x11;
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        "ldnp   %2, %3, [%0]\n"
        "ldnp   %4, %5, [%0, #0x10]\n"
        "add    %0, %0, #0x20\n"
        "subs   %1, %1, #0x20\n"
        "b.hi   BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */, "=r"(x8) /* %2 */, "=r"(x9) /* %3 */, "=r"(x10) /* %4 */, "=r"(x11) /* %5 */ /* output */
        : "0"(src) /* %6 */, "1"(bs) /* %7 */ /* input */
        : /* clobbered */
    );
#endif
    return dst;
}

// temporal block write
void *tbzero(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    void *p = dst;
#if USE_FLOAT_128BIT
    __asm__ __volatile__ (
        // STP: Store Pair of Registers.
        "eor.16b v0, v0, v0\n"
        "BZERO1_%=:\n"
        // temporal store. cache pollution.
        "stp     q0, q0, [%0]\n"
        "stp     q0, q0, [%0, #0x20]\n"
        "add     %0, %0, #0x40\n"
        "subs    %1, %1, #0x40\n"
        "b.hi    BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */ /* output */
        : "0"(p) /* %0 */, "1"(bs) /* %1 */ /* input */
        : "v0", "memory" /* clobbered */
    );
#else
    uint64_t x0;
    __asm__ __volatile__ (
        // STP: Store Pair of Registers.
        "eor    %2, %2, %2\n"
        "BZERO1_%=:\n"
        // temporal store. cache pollution.
        "stp    %2, %2, [%0]\n"
        "stp    %2, %2, [%0, #0x10]\n"
        "add    %0, %0, #0x20\n"
        "subs   %1, %1, #0x20\n"
        "b.hi   BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=r"(x0) /* %2 */ /* output */
        : "0"(p) /* %3 */, "1"(bs) /* %4 */ /* input */
        : "memory" /* clobbered */
    );
#endif
    return dst;
}

// non-temporal block write
void *ntbzero(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    void *p = dst;
#if USE_FLOAT_128BIT
    __asm__ __volatile__ (
        // STNP: Store Pair of Registers, with non-temporal hint.
        "eor.16b v0, v0, v0\n"
        "BZERO1_%=:\n"
        // non-temporal store. no cache pollution.
        "stnp    q0, q0, [%0]\n"
        "stnp    q0, q0, [%0, #0x20]\n"
        "add     %0, %0, #0x40\n"
        "subs    %1, %1, #0x40\n"
        "b.hi    BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */ /* output */
        : "0"(p) /* %0 */, "1"(bs) /* %1 */ /* input */
        : "v0", "memory" /* clobbered */
    );
#else
    uint64_t x0;
    __asm__ __volatile__ (
        // STNP: Store Pair of Registers, with non-temporal hint.
        "eor    %2, %2, %2\n"
        "BZERO1_%=:\n"
        // non-temporal store. no cache pollution.
        "stnp   %2, %2, [%0]\n"
        "stnp   %2, %2, [%0, #0x10]\n"
        "add    %0, %0, #0x20\n"
        "subs   %1, %1, #0x20\n"
        "b.hi   BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=r"(x0) /* %2 */ /* output */
        : "0"(p) /* %3 */, "1"(bs) /* %4 */ /* input */
        : "memory" /* clobbered */
    );
#endif
    return dst;
}

// temporal pattern write: broadcast the 64-bit word at src across the block
void *tbpattern(void *dst, const void *src, size_t bs)
{
    uint64_t pattern;
    memcpy(&pattern, src, sizeof(pattern));
    void *p = dst;
    __asm__ __volatile__ (
        "dup     v0.2d, %4\n"
        "BPAT1_%=:\n"
        "stp     q0, q0, [%0]\n"
        "stp     q0, q0, [%0, #0x20]\n"
        "add     %0, %0, #0x40\n"
        "subs    %1, %1, #0x40\n"
        "b.hi    BPAT1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */ /* output */
        : "0"(p) /* %2 */, "1"(bs) /* %3 */, "r"(pattern) /* %4 */ /* input */
        : "v0", "memory" /* clobbered */
    );
    return dst;
}

// non-temporal pattern write
void *ntbpattern(void *dst, const void *src, size_t bs)
{
    uint64_t pattern;
    memcpy(&pattern, src, sizeof(pattern));
    void *p = dst;
    __asm__ __volatile__ (
        "dup     v0.2d, %4\n"
        "BPAT1_%=:\n"
        "stnp    q0, q0, [%0]\n"
        "stnp    q0, q0, [%0, #0x20]\n"
        "add     %0, %0, #0x40\n"
        "subs    %1, %1, #0x40\n"
        "b.hi    BPAT1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */ /* output */
        : "0"(p) /* %2 */, "1"(bs) /* %3 */, "r"(pattern) /* %4 */ /* input */
        : "v0", "memory" /* clobbered */
    );
    return dst;
}
#endif


#ifdef __x86_64__

// SSE intrinsic
#include <xmmintrin.h>

// AVX2 intrinsic
#include <immintrin.h>

//
// https://clang.llvm.org/docs/ClangCommandLineReference.html
//
// ymm needs the "-mavx2" compiler flag. and i can't use it to compile
// main.c since the avx2 instructions end up getting used with the
// optimization and the code won't run (will fail with illegal
// instruction) on non-AVX2 systems.
//
// so, creating a separate target (static library, dynamic library, or
// framework) and add "-mavx2" only to that specific target in Xcode.
//

//
// Base (Core): SSE, SSE2, SSE3, SSSE3, SSE4
// https://en.wikipedia.org/wiki/Intel_Core_(microarchitecture)
//
// Base (Penryn): SSE, SSE2, SSE3, SSSE3, SSE4, SSE4.1
// https://en.wikipedia.org/wiki/Penryn_(microarchitecture)
//
// Nehalem: SSE, SSE2, SSE3, SSSE3, SSE4, SSE4.1, SSE4.2
// https://en.wikipedia.org/wiki/Nehalem_(microarchitecture)
//
// Ivy Bridge: SSE, SSE2, SSE3, SSSE3, SSE4, SSE4.1, SSE4.2, AVX
// https://en.wikipedia.org/wiki/Ivy_Bridge_(microarchitecture)
//
// Haswell: SSE, SSE2, SSE3, SSSE3, SSE4, SSE4.1, SSE4.2, AVX, AVX2
// https://en.wikipedia.org/wiki/Haswell_(microarchitecture)
//

// temporal block read
//void tbread_avx2(void *dst, const void *p, size_t bs) __attribute__((noinline));
void *tbread_avx2(void *dst, const void *src, size_t bs) __attribute__((target("avx2")))
{
    __m256 y0, y1;
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        // temporal load. cache pollution.
        "vmovaps (%0), %2\n"
        "vmovaps 0x20(%0), %3\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */, "=x"(y0) /* %2 */, "=x"(y1) /* %3 */ /* output */
        : "0"(src) /* %4 */, "1"(bs) /* %5 */ /* input */
        : /* clobbered */
    );
    return dst;
}

// non-temporal block read (Haswell. non-temporal 256-bit load is available on AVX2 and up)
void *ntbread_avx2(void *dst, const void *src, size_t bs) __attribute__((target("avx2")))
{
    __m256 y0, y1;
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        // non-temporal load. no cache pollution.
        "vmovntdqa (%0), %2\n"
        "vmovntdqa 0x20(%0), %3\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */, "=x"(y0) /* %2 */, "=x"(y1) /* %3 */ /* output */
        : "0"(src) /* %4 */, "1"(bs) /* %5 */ /* input */
        : /* clobbered */
    );
    return dst;
}

// temporal block write
void *tbwrite_avx2(void *dst, const void *src, size_t bs) __attribute__((target("avx2")))
{
#pragma unused(src)
    void *p = dst;
    __m256 y0, y1;
    __asm__ __volatile__ (
        //
        // vmovntdqa (AVX2): Move 256-bit data from m256 to ymm using non-temporal hint if WC memory type.
        // vmovaps (AVX):    Move aligned packed single-precision floating-point values from ymm2/mem to ymm1.
        //
        "vmovntdqa (%0), %2\n"
        "vmovntdqa 0x20(%0), %3\n"
        "BWRITE1_%=:\n"
        // temporal store. cache pollution.
        "vmovaps %2, (%0)\n"
        "vmovaps %3, 0x20(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BWRITE1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(y0) /* %2 */, "=x"(y1) /* %3 */ /* output */
        : "0"(p) /* %4 */, "1"(bs) /* %5 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// non-temporal block write
void *ntbwrite_avx2(void *dst, const void *src, size_t bs) __attribute__((target("avx2")))
{
#pragma unused(src)
    void *p = dst;
    __m256 y0, y1;
    __asm__ __volatile__ (
        //
        // vmovntdqa (AVX2): Move 256-bit data from m256 to ymm using non-temporal hint if WC memory type.
        // vmovntdq (AVX):   Move packed integer values in ymm1 to m256 using non-temporal hint.
        //
        "vmovntdqa (%0), %2\n"
        "vmovntdqa 0x20(%0), %3\n"
        "BWRITE1_%=:\n"
        // non-temporal store. no cache pollution.
        "vmovntdq %2, (%0)\n"
        "vmovntdq %3, 0x20(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BWRITE1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(y0) /* %2 */, "=x"(y1) /* %3 */ /* output */
        : "0"(p) /* %4 */, "1"(bs) /* %5 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// temporal block write
void *tbzero_avx2(void *dst, const void *src, size_t bs) __attribute__((target("avx2")))
{
#pragma unused(src)
    void *p = dst;
    __m128 x0;
    __m256 y0;
    __asm__ __volatile__ (
        //
        // vmovntdqa (AVX2): Move 256-bit data from m256 to ymm using non-temporal hint if WC memory type.
        // vmovaps (AVX):    Move aligned packed single-precision floating-point values from ymm2/mem to ymm1.
        //
        "xorps %3, %3\n"
        "vbroadcastss %3, %2\n"
        "BZERO1_%=:\n"
        // temporal store. cache pollution.
        "vmovaps %2, (%0)\n"
        "vmovaps %2, 0x20(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(y0) /* %2 */, "=x"(x0) /* %3 */ /* output */
        : "0"(p) /* %4 */, "1"(bs) /* %5 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// non-temporal block write
void *ntbzero_avx2(void *dst, const void *src, size_t bs) __attribute__((target("avx2")))
{
#pragma unused(src)
    void *p = dst;
    __m128 x0;
    __m256 y0;
    __asm__ __volatile__ (
        //
        // vmovntdqa (AVX2): Move 256-bit data from m256 to ymm using non-temporal hint if WC memory type.
        // vmovntdq (AVX):   Move packed integer values in ymm1 to m256 using non-temporal hint.
        //
        "xorps %3, %3\n"
        "vbroadcastss %3, %2\n"
        "BZERO1_%=:\n"
        // non-temporal store. no cache pollution.
        "vmovntdq %2, (%0)\n"
        "vmovntdq %2, 0x20(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(y0) /* %2 */, "=x"(x0) /* %3 */ /* output */
        : "0"(p) /* %4 */, "1"(bs) /* %5 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// non-temporal block read (non-temporal load is available on SSE4.1 and up)
void *ntbread_sse41(void *dst, const void *src, size_t bs)
{
    //
    // movntdqa (SSE4.1): Move double quadword from m128 to xmm1 using non-temporal hint if WC memory type.
    //
    __m128 x0, x1, x2, x3;
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        // non-temporal load. no cache pollution.
        "movntdqa (%0), %2\n"
        "movntdqa 0x10(%0), %3\n"
        "movntdqa 0x20(%0), %4\n"
        "movntdqa 0x30(%0), %5\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */, "=x"(x1) /* %3 */, "=x"(x2) /* %4 */, "=x"(x3) /* %5 */ /* output */
        : "0"(src) /* %6 */, "1"(bs) /* %7 */ /* input */
        : /* clobbered */
    );
    return dst;
}

// non-temporal block write
void *ntbwrite_sse41(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    //
    // movntdqa (SSE4.1): Move double quadword from m128 to xmm1 using non-temporal hint if WC memory type.
    // movntdq (SSE2):    Move packed integer values in xmm1 to m128 using non-temporal hint.
    //
    // MOVNTDQA: Provides a non-temporal hint that can cause adjacent 16-byte items
    // within an aligned 64-byte region (a streaming line) to be fetched and held in
    // a small set of temporary buffers (“streaming load buffers”). Subsequent
    // streaming loads to other aligned 16-byte items in the same streaming line may
    // be supplied from the streaming load buffer and can improve throughput.
    //
    void *p = dst;
    __m128 x0, x1, x2, x3;
    __asm__ __volatile__ (
        "movntdqa (%0), %2\n"
        "movntdqa 0x10(%0), %3\n"
        "movntdqa 0x20(%0), %4\n"
        "movntdqa 0x30(%0), %5\n"
        "BWRITE1_%=:\n"
        // non-temporal store. no cache pollution.
        "movntdq %2, (%0)\n"
        "movntdq %3, 0x10(%0)\n"
        "movntdq %4, 0x20(%0)\n"
        "movntdq %5, 0x30(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BWRITE1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */, "=x"(x1) /* %3 */, "=x"(x2) /* %4 */, "=x"(x3) /* %5 */ /* output */
        : "0"(p) /* %6 */, "1"(bs) /* %7 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// non-temporal block write
void *ntbzero_sse41(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    //
    // movntdqa (SSE4.1): Move double quadword from m128 to xmm1 using non-temporal hint if WC memory type.
    // movntdq (SSE2):    Move packed integer values in xmm1 to m128 using non-temporal hint.
    //
    // MOVNTDQA: Provides a non-temporal hint that can cause adjacent 16-byte items
    // within an aligned 64-byte region (a streaming line) to be fetched and held in
    // a small set of temporary buffers (“streaming load buffers”). Subsequent
    // streaming loads to other aligned 16-byte items in the same streaming line may
    // be supplied from the streaming load buffer and can improve throughput.
    //
    void *p = dst;
    __m128 x0;
    __asm__ __volatile__ (
        "xorps %2, %2\n"
        "BZERO1_%=:\n"
        // non-temporal store. no cache pollution.
        "movntdq %2, (%0)\n"
        "movntdq %2, 0x10(%0)\n"
        "movntdq %2, 0x20(%0)\n"
        "movntdq %2, 0x30(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */ /* output */
        : "0"(p) /* %3 */, "1"(bs) /* %4 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// rep movsb read
void *rbread(void *dst, const void *src, size_t bs)
{
    // memmove(dst, p, len)
    void *p = dst;
    __asm__ __volatile__ (
        "cld\n"
        "rep movsb\n"
        : "+D"(p), "+S"(src), "+c"(bs) /* output */
        : /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// rep stosb write
void *rbzero(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    // bzero(p, bs)
    void *p = dst;
    uint64_t z = 0;
    __asm__ __volatile__ (
        "cld\n"
        "rep stosb\n"
        : "+D"(p), "+c"(bs) /* output */
        : "a"(z) /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// temporal block read (Base, Nehalem)
void *tbread(void *dst, const void *src, size_t bs)
{
    __m128 x0, x1, x2, x3;
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        // temporal load. cache pollution.
        "movaps (%0), %2\n"
        "movaps 0x10(%0), %3\n"
        "movaps 0x20(%0), %4\n"
        "movaps 0x30(%0), %5\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */, "=x"(x1) /* %3 */, "=x"(x2) /* %4 */, "=x"(x3) /* %5 */ /* output */
        : "0"(src) /* %6 */, "1"(bs) /* %7 */ /* input */
        : /* clobbered */
    );
    return dst;
}

// Non-temporal stores were introduced in SSE, and loads in SSE4.1.

// non-temporal block read (Base, Nehalem. non-temporal load is not available on SSE2)
void *ntbread(void *dst, const void *src, size_t bs)
{
    __m128 x0, x1, x2, x3;
    __asm__ __volatile__ (
        "BREAD1_%=:\n"
        // NOTE: temporal load. cache pollution.
        "movaps (%0), %2\n"
        "movaps 0x10(%0), %3\n"
        "movaps 0x20(%0), %4\n"
        "movaps 0x30(%0), %5\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BREAD1_%=\n"
        : "=r"(src) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */, "=x"(x1) /* %3 */, "=x"(x2) /* %4 */, "=x"(x3) /* %5 */ /* output */
        : "0"(src) /* %6 */, "1"(bs) /* %7 */ /* input */
        : /* clobbered */
    );
    return dst;
}

// temporal block write (Base, Ivybridge)
void *tbwrite(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    void *p = dst;
    __m128 x0, x1, x2, x3;
    __asm__ __volatile__ (
        // temporal load. cache pollution.
        "movaps (%0), %2\n"
        "movaps 0x10(%0), %3\n"
        "movaps 0x20(%0), %4\n"
        "movaps 0x30(%0), %5\n"
        "BWRITE1_%=:\n"
        // temporal store. cache pollution.
        "movaps %2, (%0)\n"
        "movaps %3, 0x10(%0)\n"
        "movaps %4, 0x20(%0)\n"
        "movaps %5, 0x30(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BWRITE1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */, "=x"(x1) /* %3 */, "=x"(x2) /* %4 */, "=x"(x3) /* %5 */ /* output */
        : "0"(p) /* %6 */, "1"(bs) /* %7 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// non-temporal block write (Base, Ivybridge)
void *ntbwrite(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    void *p = dst;
    __m128 x0, x1, x2, x3;
    __asm__ __volatile__ (
        // temporal load. cache pollution.
        // non-temporal load is not available in SSE2. using movaps (temporal load).
        "movaps (%0), %2\n"
        "movaps 0x10(%0), %3\n"
        "movaps 0x20(%0), %4\n"
        "movaps 0x30(%0), %5\n"
        "BWRITE1_%=:\n"
        // movntdq (SSE2): Non-temporal store of double quadword from an XMM register into memory
        // non-temporal store. no cache pollution.
        "movntdq %2, (%0)\n"
        "movntdq %3, 0x10(%0)\n"
        "movntdq %4, 0x20(%0)\n"
        "movntdq %5, 0x30(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BWRITE1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */, "=x"(x1) /* %3 */, "=x"(x2) /* %4 */, "=x"(x3) /* %5 */ /* output */
        : "0"(p) /* %6 */, "1"(bs) /* %7 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// temporal block write (Base, Ivybridge)
void *tbzero(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    void *p = dst;
    __m128 x0;
    __asm__ __volatile__ (
        // temporal load. cache pollution.
        "xorps %2, %2\n"
        "BZERO1_%=:\n"
        // temporal store. cache pollution.
        "movaps %2, (%0)\n"
        "movaps %2, 0x10(%0)\n"
        "movaps %2, 0x20(%0)\n"
        "movaps %2, 0x30(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */ /* output */
        : "0"(p) /* %3 */, "1"(bs) /* %4 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

// non-temporal block write (Base, Ivybridge)
void *ntbzero(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    void *p = dst;
    __m128 x0;
    __asm__ __volatile__ (
        // temporal load. cache pollution.
        // non-temporal load is not available in SSE2. using movaps (temporal load).
        "xorps %2, %2\n"
        "BZERO1_%=:\n"
        // movntdq (SSE2): Non-temporal store of double quadword from an XMM register into memory
        // non-temporal store. no cache pollution.
        "movntdq %2, (%0)\n"
        "movntdq %2, 0x10(%0)\n"
        "movntdq %2, 0x20(%0)\n"
        "movntdq %2, 0x30(%0)\n"
        "addq $0x40, %0\n"
        "subq $0x40, %1\n"
        "ja BZERO1_%=\n"
        : "=r"(p) /* %0 */, "=r"(bs) /* %1 */, "=x"(x0) /* %2 */ /* output */
        : "0"(p) /* %3 */, "1"(bs) /* %4 */ /* input */
        : "memory" /* clobbered */
    );
    return dst;
}

#endif

void *memzero(void *dst, const void *src, size_t bs)
{
#pragma unused(src)
    bzero(dst, bs);
    return dst;
}

//
// Timing barrier used by the Swift benchmark core before reading the start /
// end timestamps and by every worker before reporting completion. `dsb ish`
// waits for prior memory accesses to complete, so the measurement includes the
// drain of non-temporal stores instead of stopping while they are still in
// flight. `isb` keeps the timestamp read ordered after the barrier.
//
void memmark_timing_fence(void)
{
#if defined(__aarch64__)
    __asm__ __volatile__("dsb ish\n\tisb" ::: "memory");
#elif defined(__x86_64__)
    __asm__ __volatile__("mfence" ::: "memory");
#else
    __sync_synchronize();
#endif
}

//
// XOR fold used to verify that a read sample left the source buffer intact.
// The benchmark read kernels only load and discard data, so the expected value
// is the checksum of whatever the setup wrote into the buffer. A mismatch
// means the read path (or the setup) touched memory it should not have.
//
uint64_t memmark_xor(const void *src, size_t bs)
{
    const uint64_t *p = (const uint64_t *)src;
    uint64_t acc = 0;
    size_t n = bs / sizeof(uint64_t);
    for (size_t i = 0; i < n; i++) {
        acc ^= p[i];
    }
    return acc;
}

//
// Pointer-chase latency kernel. Each 64-byte node stores the byte offset of
// the next node; following the chain is one dependent load per hop. The asm
// keeps the loop free of debug-build overhead and the dependency prevents the
// compiler from removing it.
//
uint64_t memmark_chase(const void *base, size_t hops)
{
    uint64_t offset = 0;
    const void *p = base;
    size_t n = hops;
#if defined(__aarch64__)
    __asm__ __volatile__(
        "1:\n"
        "ldr    %0, [%1, %0]\n"
        "subs   %2, %2, #1\n"
        "b.ne   1b\n"
        : "+r"(offset), "+r"(p), "+r"(n)
        :
        : "cc", "memory"
    );
#else
    for (size_t i = 0; i < n; i++) {
        offset = *(const uint64_t *)((const char *)p + offset);
    }
#endif
    return offset;
}
