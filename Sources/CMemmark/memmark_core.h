//
//  memmark_core.h
//  AmorphousMemoryMark
//
//  Created by Hidetomo Katsura on 1/11/20.
//  Copyright © 2020 Katsura Shareware. All rights reserved.
//

#ifndef memmark_core_h
#define memmark_core_h

#define MM_DEBUG_LOG 0

#if MM_DEBUG_LOG
#define MM_LOG printf
#else
#define MM_LOG(...)
#endif

#define MM_VERSION "0.6"

#ifndef KiB
// binary prefix (bytes)
#define KiB 1024ULL
#define MiB (KiB * KiB)
#define GiB (MiB * KiB)
#define TiB (GiB * KiB)
#define PiB (TiB * KiB)
#define EiB (PiB * KiB)
#define ZiB (EiB * KiB)
#define YiB (ZiB * KiB)
#endif

#ifndef KB
// decimal prefix (bytes)
#define KB 1000ULL
#define MB (KB * KB)
#define GB (MB * KB)
#define TB (GB * KB)
#define PB (TB * KB)
#define EB (PB * KB)
#define ZB (EB * KB)
#define YB (ZB * KB)
#endif

#ifndef KHz
// decimal prefix (hertz)
#define KHz 1000ULL
#define MHz (KHz * KHz)
#define GHz (MHz * KHz)
#define THz (GHz * KHz)
#define PHz (THz * KHz)
#endif

// use bzero instead of memmove for write test
#define USE_BZERO 1

// use the atomically incrementing index
#define USE_ATOMIC_INCREMENT 1

#define MM_MAX_THREADS 64
#define MM_MIN_BLOCK_SIZE (4 * KiB)
#define MM_MAX_BLOCK_SIZE MiB
#define MM_MAX_BUF_SIZE (MM_MAX_THREADS * MM_MAX_BLOCK_SIZE)

typedef enum MM_SEQ_RANDOM
{
    MM_SEQ,
    MM_RANDOM,
} MM_SEQ_RANDOM;

typedef enum MM_READ_WRITE
{
    MM_READ,
    MM_WRITE,
} MM_READ_WRITE;

typedef enum MM_VALUE
{
    MM_VALUE_RANDOM,
    MM_VALUE_ZERO,
} MM_VALUE;

//
// mtm (memory to memory)
// rtm (register to memory)
// mtr (memory to register)
//
typedef enum MM_KIND
{
    MM_MEMMOVE,         // read: memmove (mtm), write: bzero (rtm)
    MM_NON_TEMPORAL,    // read: non-temporal load (mtr), write: non-temporal store (rtm)
    MM_TEMPORAL,        // read: temporal load (mtr), write: temporal store (rtm)
#ifdef __x86_64__
    MM_REP,             // read: rep movsb (mtm), write: rep stosb (rtm)
#endif
} MM_KIND;

int mm_init(void);
int mm_prep(size_t ts);
int mm_cleanup(void);

float mm_memmark(MM_SEQ_RANDOM seqRandom, MM_READ_WRITE readWrite, size_t size, size_t nt, size_t bs, MM_KIND kind, MM_VALUE value);

#endif /* memmark_core_h */
