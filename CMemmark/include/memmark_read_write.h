//
//  memmark_read_write.h
//  memmark
//
//  Created by Hidetomo Katsura on 12/27/19.
//  Copyright © 2019 Katsura Shareware. All rights reserved.
//

//
// C functions for memory benchmark
//
// clang: requires the -mavx2 C compiler flag
//

#ifndef memmark_read_write_h
#define memmark_read_write_h

#include <stdio.h>
#include <stdint.h>
#include <stddef.h>

#ifdef __x86_64__
//
// "tb": temporal block read/write
// "ntb": non-temporal block read/write
// "rb": rep movsb/stosb block read/write
//

void *tbread_avx2(void *dst, const void *src, size_t len);
void *ntbread_avx2(void *dst, const void *src, size_t len);

void *tbwrite_avx2(void *dst, const void *src, size_t len);
void *ntbwrite_avx2(void *dst, const void *src, size_t len);

void *tbzero_avx2(void *dst, const void *src, size_t len);
void *ntbzero_avx2(void *dst, const void *src, size_t len);

void *ntbread_sse41(void *dst, const void *src, size_t len);
void *ntbwrite_sse41(void *dst, const void *src, size_t len);

void *ntbzero_sse41(void *dst, const void *src, size_t len);

void *rbread(void *dst, const void *src, size_t len);
void *rbzero(void *dst, const void *src, size_t len);

void *tbwrite(void *dst, const void *src, size_t len);
void *ntbwrite(void *dst, const void *src, size_t len);

#endif

void *tbread(void *dst, const void *src, size_t len);
void *ntbread(void *dst, const void *src, size_t len);

void *tbzero(void *dst, const void *src, size_t len);
void *ntbzero(void *dst, const void *src, size_t len);

#ifdef __arm64__
void *tbpattern(void *dst, const void *src, size_t len);
void *ntbpattern(void *dst, const void *src, size_t len);
#endif

// wrapper for bzero with the memmove interface
void *memzero(void *dst, const void *src, size_t len);

// XOR fold over the buffer, used to verify read samples
uint64_t memmark_xor(const void *src, size_t len);

// dependent pointer-chase latency (base points at 64-byte nodes)
uint64_t memmark_chase(const void *base, size_t hops);

#endif /* memmark_read_write_h */
