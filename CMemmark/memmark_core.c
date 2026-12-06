//
//  memmark_core.c
//  memmark
//
//  Created by Hidetomo Katsura on 12/4/19.
//  Copyright © 2019 Katsura Shareware. All rights reserved.
//

//
// NOTE:
//   1. only allow up to one quarter of the physical memory to be measured. e.g. 4GB RAM ==> 1GB wired to be tested. wiring too much memory causes apps and/or the OS to hang or freeze and become unresponsive.
//

//
// FIXME! the temporal read and the non-temporal read are identical for now on pre-SSE4.1 Macs.
// the temporal read (load) is available on SSE4.1 and up. Intel Core 2 Duo doesn't have SSE4.1.

//
// memmove/bzero are optimized for different CPU architectures and different block sizes.
//
// memove is copying from memory to memory (actually, read from memory to register,
// write from register to memory).
//
// bzero is filling zero (register to memory).
//

//
// is Enhanced REP MOVSB/STOSB (ERMS) faster than 128-bit/256-bit xmm/ymm move/set?
//
// machdep.cpu.leaf7_features: ... ERMS ...

//
// https://stackoverflow.com/questions/43343231/enhanced-rep-movsb-for-memcpy
// https://codereview.stackexchange.com/questions/5520/copying-80-bytes-as-fast-as-possible/5536#5536
// https://www.intel.com/content/dam/www/public/us/en/documents/manuals/64-ia-32-architectures-optimization-manual.pdf#page165
//

//
// Dr. Bandwidth
//
// https://sites.utexas.edu/jdm4372/2018/01/01/notes-on-non-temporal-aka-streaming-stores/
// https://sites.utexas.edu/jdm4372/tag/memory-bandwidth/
// https://software.intel.com/en-us/forums/software-tuning-performance-optimization-platform-monitoring/topic/530614
//

//
// Intel Intrinsics Guide:
//
// https://software.intel.com/sites/landingpage/IntrinsicsGuide/
//

//
// inline assembly
//
// https://www.ibiblio.org/gferg/ldp/GCC-Inline-Assembly-HOWTO.html
//

//
// unique inline assmebly label (%=)
//
// https://gcc.gnu.org/onlinedocs/gcc/Extended-Asm.html#AssemblerTemplate
//

//
// https://en.wikipedia.org/wiki/DDR3_SDRAM
//
// DDR3-1066 : 8.5 GB/s (7.9 GiB/s)
// DDR3-1600 : 12.8 GB/s (11.9 GiB/s)
//
// https://en.wikipedia.org/wiki/DDR4_SDRAM
//
// DDR4-2400 : 19.2 GB/s (17.9 GiB/s)
// DDR4-2933 : 23.47 GB/s (21.86 GiB/s)
//

//
// i need to write bread/bwrite (byte-read, byte-write) functions to
// just read from memory to registers and just write from registers
// to memory.
//
// memmove/bcopy (memory-move/byte-copy) reads from memory and writes to memory.
//

#include <stdio.h>
#include <stdlib.h>
#include <stdatomic.h>
#include <sched.h>
#include <string.h>
#include <ctype.h>
#include <unistd.h>
#include <getopt.h>
#include <pthread.h>
#include <math.h>
#include <mach/mach_time.h>
#include <sys/mman.h>
#include <sys/errno.h>
#include <sys/sysctl.h>
#include <os/log.h>

#ifdef __x86_64__

// SSE intrinsic
#include <xmmintrin.h>

#endif

// memory bench C function static library
#include "memmark_read_write.h"

// memory bench core
#include "memmark_core.h"

// memory info C function static library
#include "meminfo.h"

typedef void *(*memmove_t)(void *, const void *, size_t);

typedef struct {
    size_t ti;  // thread index (0...31)
    size_t nt;  // number of threads (32)
    size_t bs;  // block size (4096)
    size_t limit;  // number of blocks
    memmove_t opFunc;
    MM_KIND kind;
    atomic_int *startGate;
    size_t *doneCount;
    pthread_mutex_t *doneMutex;
    pthread_cond_t *doneCond;
} mm_thread_info;

static inline void mm_wait_for_start(mm_thread_info *ti)
{
    while (atomic_load(ti->startGate) == 0)
    {
        sched_yield();
    }
}

static inline void mm_mark_done(mm_thread_info *ti)
{
    pthread_mutex_lock(ti->doneMutex);
    (*ti->doneCount)++;
    if (*ti->doneCount == ti->nt)
    {
        pthread_cond_signal(ti->doneCond);
    }
    pthread_mutex_unlock(ti->doneMutex);
}

//
// TODO: variables that get accessed by the read/write test should be on a wired memory block.
//
#if 0
typedef struct {
    void *wired;  // wired memory block
    void *buf;  // wired memory block
    atomic_size_t atomicIndex;
    off_t *random4KOffsets;  // wired memory block
    memmove_t tbread_platform;
    memmove_t tbwrite_platform;
    memmove_t ntbread_platform;
    memmove_t ntbwrite_platform;
    uid_t euid;

    pthread_t threads[MM_MAX_THREADS];
    mm_thread_info ti[MM_MAX_THREADS];
} mm_wired_variables;

//
// we could wire a page and set wv below to point to the wired page.
// the global wv variable itself is still stored on a non-wired
// memory. it could be a local variable on stack and it would still
// be on a non-wired memory. if it gets used often, the pointer
// would stay in a register and we should be good.
//
//mm_wired_variables *wv;
#endif

// used in the read/write loop.
void *wired;  // wired memory block
void *buf;  // wired memory block
off_t *random4KOffsets;  //wired memory block
atomic_size_t atomicIndex;
memmove_t tbread_platform;
memmove_t tbwrite_platform;
memmove_t ntbread_platform;
memmove_t ntbwrite_platform;
uid_t euid;

// used outside of the read/write loop
size_t random4KOffsetSize;
void *randomBytes;
double timebase;
int hasSSE41;
int hasAVX2;
int hasERMS;
int isTerminal;

size_t testSize;

#define KSLog(...)

#define SFENCE_AT_VERY_END 1
#define USE_MFENCE 1

//__attribute__((noinline))
//__attribute__ ((optnone))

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

//
// hw.model: MacBookPro2,1 (Intel Core 2 Duo)
// hw.cpufamily: 1114597871 (0x426F69EF)
//
//
//
// hw.model: MacPro4,1 (Quad-Core Intel Xeon)
// hw.cpufamily: 1801080018 (0x6B5A4CD2)
// memmove: Nehalem
// bzero: Base
//
// hw.model: MacBookPro10,1 (Quad-Core Intel Core i7)
// hw.cpufamily: 526772277 (0x1F65E835)
// memmove: Ivybridge
// bzero: Ivybridge
//
// hw.model: MacBookPro11,3 (Intel Core i7)
// hw.cpufamily: 280134364 (0x10B282DC)
// memmove: Haswell
// bzero: Haswell
//

//
// Extended Asm - Assembler Instructions with C Expression Operands
//
// https://gcc.gnu.org/onlinedocs/gcc/Extended-Asm.html
//
// https://www.felixcloutier.com/documents/gcc-asm.html

//
// Microsoft style asm
//
// https://scc.ustc.edu.cn/zlsc/sugon/intel/compiler_c/main_cls/intref_cls/common/intref_data_align_ma_ia_linux_ia.htm
//

#if 0
// __asm__ sample code
int main(void)
{
        int foo = 10, bar = 15;
        __asm__ __volatile__("addl  %%ebx,%%eax"
                             :"=a"(foo)
                             :"a"(foo), "b"(bar)
                             );
        printf("foo+bar=%d\n", foo);
        return 0;
}
#endif

//
// memmove(dst, src, size)
//
// the core loop is loading 512-bit (64-byte) memory into two 256-bit ymm registers
// (this is done in one cycle!) and storing these two registers to memory.
//
// source/destination both aligned case: vmovaps
//
// _platform_memmove$VARIANT$Haswell:
// ...
// 0x7fff6d498e20 <+352>: vmovaps %ymm1, (%rdi)
// 0x7fff6d498e24 <+356>: vmovaps %ymm2, 0x20(%rdi)
// 0x7fff6d498e29 <+361>: addq   $0x40, %rdi
// 0x7fff6d498e2d <+365>: vmovaps (%rsi), %ymm1
// 0x7fff6d498e31 <+369>: vmovaps 0x20(%rsi), %ymm2
// 0x7fff6d498e36 <+374>: addq   $0x40, %rsi
// 0x7fff6d498e3a <+378>: subq   $0x40, %rdx
// 0x7fff6d498e3e <+382>: ja     0x7fff6d498e20            ; <+352>
//

//
// memset(dst, 0, size)
//
// the core loop is setting the 256-bit ymm0 register twice at a time
// on Haswell. ymm0 is filled with the given byte value.
//
// _platform_bzero$VARIANT$Haswell:
// ...
// 0x7fff6d498970 <+80>:  vmovaps %ymm0, (%rdi)
// 0x7fff6d498974 <+84>:  vmovaps %ymm0, 0x20(%rdi)
// 0x7fff6d498979 <+89>:  addq   $0x40, %rdi
// 0x7fff6d49897d <+93>:  subq   $0x40, %rdx
// 0x7fff6d498981 <+97>:  ja     0x7fff6d498970            ; <+80>
//

#if 0
    /*
     * POSIX scheduling policies
     */
    #define SCHED_OTHER                1
    #define SCHED_FIFO                 4
    #define SCHED_RR                   2
#endif

#define PRINT_POLICY 0
#if PRINT_POLICY
static const char *getPolicyName(int policy)
{
    switch (policy)
    {
        case SCHED_OTHER:
        {
            return "SCHED_OTHER";
        }
        case SCHED_FIFO:
        {
            return "SCHED_FIFO";
        }
        case SCHED_RR:
        {
            return "SCHED_RR";
        }
        default:
        {
            return "unknown";
        }
    }
}
#endif

static void setMaxPriority(void)
{
    int policy;
    struct sched_param param;
    pthread_t tid = pthread_self();
    int ret = pthread_getschedparam(tid, &policy, &param);
    if (ret == 0)
    {
        if (euid == 0)
        {
            policy = SCHED_FIFO;
        }
        int max = sched_get_priority_max(policy);
        param.sched_priority = max;
        ret = pthread_setschedparam(tid, policy, &param);
#if PRINT_POLICY
        printf("setting priority %d, policy: %s, (ret: %d)\n", max, getPolicyName(policy), ret);
#endif
    }
}

#if USE_ATOMIC_INCREMENT
    #define getBlockIndex(t, nt, count) atomic_fetch_add(&atomicIndex, 1)
#else
    #define getBlockIndex(t, nt, count) (t + count * nt)
#endif

static void sequentialReadThread(void *p)
{
    setMaxPriority();

    mm_thread_info *ti = (mm_thread_info *)p;
    mm_wait_for_start(ti);
    size_t t = ti->ti;
    size_t nt = ti->nt;
    size_t bs = ti->bs;
    size_t limit = ti->limit / nt;
    memmove_t opFunc = ti->opFunc;
    void *dst = buf + bs * t;
#if 0
    //
    // this workaround doesn't work on old Core 2 Duo Mac. it's still
    // slow with the block size 1MiB.
    //
    // workaround. using 1MiB x 32-thread destination buffer causes
    // the memory cache to be satulated with the "written" data and
    // not get used for the actual read which seems to be impatcting
    // the memmove and rep movsb read performance.
    //
    // this is for sequential read. if we do this for the random
    // read, the performance actually goes down probably because
    // mutlitple threads trying to write to the same memory at the
    // same time.
    //
    void *dst = buf;
#endif
    for (size_t count = 0; count < limit; count++)
    {
        size_t bi = getBlockIndex(t, nt, count);
        opFunc(dst, wired + bs * bi, bs);
    }

    mm_mark_done(ti);
    pthread_exit(0);
}

static void sequentialWriteThread(void *p)
{
    setMaxPriority();

    mm_thread_info *ti = (mm_thread_info *)p;
    mm_wait_for_start(ti);
    size_t t = ti->ti;
    size_t nt = ti->nt;
    size_t bs = ti->bs;
    size_t limit = ti->limit / nt;
    memmove_t opFunc = ti->opFunc;
    const void *src = buf + bs * t;
    for (size_t count = 0; count < limit; count++)
    {
        size_t bi = getBlockIndex(t, nt, count);
        opFunc(wired + bs * bi, src, bs);
    }

    mm_mark_done(ti);
    pthread_exit(0);
}

static void random4KReadThread(void *p)
{
    setMaxPriority();

    mm_thread_info *ti = (mm_thread_info *)p;
    mm_wait_for_start(ti);
    size_t t = ti->ti;
    size_t nt = ti->nt;
    size_t bs = ti->bs;
    size_t limit = ti->limit / nt;
    memmove_t opFunc = ti->opFunc;
    void *dst = buf + t * bs;
    for (size_t count = 0; count < limit; count++)
    {
        size_t bi = getBlockIndex(t, nt, count);
        opFunc(dst, wired + random4KOffsets[bi], bs);
    }

    mm_mark_done(ti);
    pthread_exit(0);
}

static void random4KWriteThread(void *p)
{
    setMaxPriority();

    mm_thread_info *ti = (mm_thread_info *)p;
    mm_wait_for_start(ti);
    size_t t = ti->ti;
    size_t nt = ti->nt;
    size_t bs = ti->bs;
    size_t limit = ti->limit / nt;
    memmove_t opFunc = ti->opFunc;
    const void *src = buf + t * bs;
    for (size_t count = 0; count < limit; count++)
    {
        size_t bi = getBlockIndex(t, nt, count);
        opFunc(wired + random4KOffsets[bi], src, bs);
    }

    mm_mark_done(ti);
    pthread_exit(0);
}

static void shuffleOffsets(off_t *randomOffsets, size_t limit)
{
    // Durstenfeld's shuffle algorithm
    for (size_t i = limit - 1; i > 0; i--)
    {
        // Pick a random index from 0 to i (inclusive)
        size_t j = (size_t)arc4random_uniform((uint32_t)(i + 1));

        // Swap
        off_t tmp = randomOffsets[j];
        randomOffsets[j] = randomOffsets[i];
        randomOffsets[i] = tmp;
    }
#if 0
    //debug
    for (size_t i = 0; i < 10; i++)
    {
        printf("randomOffset(%p)[%d]: %d\n", randomOffsets, (int)i, (int)randomOffsets[i]);
    }
#endif
}

#if MM_DEBUG_LOG
static const char *getTypeName(MM_KIND kind, MM_READ_WRITE readWrite)
{
    switch (kind)
    {
        case MM_MEMMOVE:
        {
#if USE_BZERO
            return (readWrite == MM_READ)? "memmove": "bzero";
#else
            return "memmove";
#endif
        }
        case MM_NON_TEMPORAL:
        {
            return "non-temporal";
        }
        case MM_TEMPORAL:
        {
            return "temporal";
        }
#ifdef __x86_64__
        case MM_REP:
        {
            return (readWrite == MM_READ)? "rep movsb": "rep stosb";
        }
#endif
    }
}

//
// returns an integer number that preceeds the binary prefix
//
// 1024 ==> 1
// 4096 ==> 4
// 65536 ==> 64
// 1048576 ==> 1
//
static int getN(size_t bs)
{
    size_t prefix = 1;
    for (;;)
    {
        size_t prev = prefix;
        prefix *= KiB;
        if (bs < prefix)
        {
            return (int)(bs / prev);
        }
    }
}
#endif

#if 0
//
// returns a binary prefix (unit: byte)
//
static const char *getByteUnit(size_t bs)
{
    // 64-bit only covers up to EiB.
    static const char * const sBinaryPrefix[] = {
        "B", "KiB", "MiB", "GiB", "TiB", "PiB", "EiB", "ZiB", "YiB"
    };
    size_t prefix = 1;
    for (int i = 0;; i++)
    {
        prefix *= KiB;
        if (bs < prefix)
        {
            return sBinaryPrefix[i];
        }
    }
}
#endif

#if MM_DEBUG_LOG
//
// returns a short binary prefix. just K, M, G, ...
//
static const char *getPrefix(size_t bs)
{
    // 64-bit only covers up to EiB.
    static const char * const sShortBinaryPrefix[] = {
        "", "K", "M", "G", "T", "P", "E", "Z", "Y"
    };
    size_t prefix = 1;
    for (int i = 0;; i++)
    {
        prefix *= KiB;
        if (bs < prefix)
        {
            return sShortBinaryPrefix[i];
        }
    }
}
#endif

#if 0
const char *getValueName(MM_VALUE value) {
    return (value == MM_VALUE_RANDOM)? "random": "zero";
}
#endif

#if MM_DEBUG_LOG
const char *getBarString(float v) {
    // 1000 GB/s max. log10f(1000 * 10) = 4
    float w = (v > 0.1)? (log10f(v * 10) / 4): 0;
    static const char * const sBarStrings[] = {
        "", // 0%
        "*", // 1-10%
        "**", // 11-20%
        "***", // 21-30%
        "****", // 31-40%
        "*****", // 41-50%
        "******", // 51-60%
        "*******", // 61-70%
        "********", // 71-80%
        "*********", // 81-90%
        "**********" // 91-100%
    };
    if (w > 1.0) w = 1.0;
    return sBarStrings[(int)(w * 11)];
}
#endif

#ifdef __x86_64__
//
// $ sysctl -a | grep -i cache
// ...
// hw.cacheconfig: 8 2 2 8 0 0 0 0 0 0
// hw.cachesize: 17179869184 32768 262144 6291456 0 0 0 0 0 0
// hw.cachelinesize: 64
// hw.l1icachesize: 32768
// hw.l1dcachesize: 32768
// hw.l2cachesize: 262144
// hw.l3cachesize: 6291456
// ...
//
// $ man sysctlbyname
//
// Name                         Type          Changeable
// hw.cachelinesize             int64_t       no
// hw.cachesize                 uint64_t[]    no
// hw.cpu64bit_capable          int32_t       no
// hw.cpufamily                 int32_t       no
// hw.cpufrequency              int64_t       no
// hw.cpufrequency_max          int64_t       no
// hw.cpufrequency_min          int64_t       no
// hw.cpusubtype                int32_t       no
// hw.cputhreadtype             int32_t       no
// hw.cputype                   int32_t       no
// hw.l1dcachesize              int64_t       no
// hw.l1icachesize              int64_t       no
// hw.l2cachesize               int64_t       no
// hw.l3cachesize               int64_t       no
// hw.logicalcpu                int32_t       no
// hw.logicalcpu_max            int32_t       no
// hw.machine                   char[]        no
// hw.memsize                   int64_t       no
//

static int64_t sysctl_int64(const char *name)
{
    int64_t value = 0;
    size_t len = sizeof(value);
    sysctlbyname(name, &value, &len, NULL, 0);
    return value;
}

//
// $ man sysctlbyname
//
// Name                         Type          Changeable
// hw.logicalcpu                int32_t       no
// hw.logicalcpu_max            int32_t       no
// hw.physicalcpu               int32_t       no
// hw.physicalcpu_max           int32_t       no
//

static int32_t sysctl_int32(const char *name)
{
    int32_t value = 0;
    size_t len = sizeof(value);
    sysctlbyname(name, &value, &len, NULL, 0);
    return value;
}
#endif

#if 0
//
// machdep.cpu.brand_string
//
// the caller must free the string pointer.
//

static const char *sysctl_string(const char *name)
{
    size_t len = 0;
    int r = sysctlbyname(name, NULL, &len, NULL, 0);
    if (r != 0)
    {
        return NULL;
    }
    char *s = malloc(len);
    r = sysctlbyname(name, s, &len, NULL, 0);
    if (r != 0)
    {
        free(s);
        return NULL;
    }
    return s;
}
#endif

#define MEMMOVE_STR "memmove"
#define TEMPORAL_STR "temporal"
#define NON_TEMPORAL_STR "non-temporal"
#define REP_STR "rep"

#if 0
static int isPowerOfTwo(size_t n) {
    return (n != 0) && !(n & (n - 1));
}
#endif

static memmove_t getOpFunc(MM_KIND kind, MM_READ_WRITE readWrite) {
    switch (kind) {
        case MM_MEMMOVE:
        {
#if USE_BZERO
            return (readWrite == MM_READ)? memmove: memzero;
#else
            return (readWrite == MM_READ)? memmove: memmove;
#endif
        }
#ifdef __x86_64__
        case MM_REP:
        {
            return (readWrite == MM_READ)? rbread: rbzero;
        }
#endif
        case MM_TEMPORAL:
        {
            return (readWrite == MM_READ)? tbread_platform: tbwrite_platform;
        }
        case MM_NON_TEMPORAL:
        {
            return (readWrite == MM_READ)? ntbread_platform: ntbwrite_platform;
        }
    }
}

#pragma mark --- memmvark APIs ---

//
// seqRandom: sequential/random
// readWrite: read/write
// size: total size
// nt: number of threads
// bs: block size (4KiB, 128KiB, 1MiB, etc.)
// type: operation type (memmove, temporal, non-temporal)
//
// returns:
//   measurement in GB/s
//
float mm_memmark(MM_SEQ_RANDOM seqRandom, MM_READ_WRITE readWrite, size_t size, size_t nt, size_t bs, MM_KIND kind, MM_VALUE value)
{
    //printf("%s %s %d%s T%-2d (kind: %s, value: %s)...\n", (readWrite == MM_READ)? "reading": "writing", (seqRandom == MM_SEQ)? "SEQ": "RND", getN(bs), getPrefix(bs), (int)nt, getTypeName(kind, readWrite), getValueName(value));
    // fill random bytes for MM_VALUE_RANDOM. fill zero for MM_VALUE_ZERO.
    // The "read" tests copy from the wired buffer, so the value pattern must be
    // prepared there. The "write" tests copy from the shared scratch buffer, so
    // prepare that buffer instead. This keeps the Random / Zero-fill setting
    // meaningful for both directions and avoids copying the full test size for
    // writes (the wired buffer is only a destination there).
    if (readWrite == MM_READ)
    {
        memmove_t setTestValue = (value == MM_VALUE_RANDOM)? memmove: memzero;
        setTestValue(wired, randomBytes, size);
    }
    else if (kind == MM_TEMPORAL || kind == MM_NON_TEMPORAL)
    {
        // Only these write operations read from the scratch buffer. The
        // memmove (bzero) and rep (rbzero) writes always store zeros.
        if (value == MM_VALUE_RANDOM)
        {
            arc4random_buf(buf, MM_MAX_BUF_SIZE);
        }
        else
        {
            bzero(buf, MM_MAX_BUF_SIZE);
        }
    }

    if (isTerminal)
    {
        //printf("%s %s %d%s blocks (%d-thread %s)...\n", (readWrite == MM_READ)? "reading": "writing", (seqRandom == MM_SEQ)? "sequential": "random", getN(bs), getByteUnit(bs), (int)nt, getTypeName(kind));
        //printf("%s %s %d%s T%d (%s)...\n", (readWrite == MM_READ)? "reading": "writing", (seqRandom == MM_SEQ)? "SEQ": "RND", getN(bs), getPrefix(bs), (int)nt, getTypeName(kind, readWrite));
        //
        // CDM 7 foramt:
        //   SEQ1M T8
        //   SEQ1M T1
        //   RND4K T32
        //   RND4K T1
        //
    }
    pthread_t threads[nt];
    mm_thread_info ti[nt];
    size_t limit = size / bs;
    atomic_int startGate = 0;
    size_t doneCount = 0;
    pthread_mutex_t doneMutex;
    pthread_cond_t doneCond;
    pthread_mutex_init(&doneMutex, NULL);
    pthread_cond_init(&doneCond, NULL);
#if USE_ATOMIC_INCREMENT
    atomicIndex = 0;
#endif
    // setup the thread info in advance (outside of the measurement)
    for (size_t count = 0; count < nt; count++)
    {
        ti[count].ti = count;
        ti[count].nt = nt;
        ti[count].bs = bs;
        ti[count].limit = limit;
        ti[count].kind = kind;
        ti[count].opFunc = getOpFunc(kind, readWrite);
        ti[count].startGate = &startGate;
        ti[count].doneCount = &doneCount;
        ti[count].doneMutex = &doneMutex;
        ti[count].doneCond = &doneCond;
    }
    // select the thread function (sequential read, sequential write, random read, or random write)
    void *threadFunc = (seqRandom == MM_SEQ)?
        ((readWrite == MM_READ)? &sequentialReadThread: &sequentialWriteThread):
        ((readWrite == MM_READ)? &random4KReadThread: &random4KWriteThread);
#ifdef __x86_64__
#if USE_MFENCE
    _mm_mfence();
#endif
#endif
    // Spawn the worker threads first. They wait on startGate, so thread
    // creation is not included in the measurement.
    size_t created = 0;
    for (size_t count = 0; count < nt; count++)
    {
        if (pthread_create(&threads[created], NULL, threadFunc, (void *)&ti[count]) == 0)
        {
            created++;
        }
        else
        {
            break;
        }
    }
    if (created != nt)
    {
        // Could not create all threads. Release the ones that exist and bail out.
        atomic_store(&startGate, 1);
        for (size_t count = 0; count < created; count++)
        {
            pthread_join(threads[count], NULL);
        }
        pthread_cond_destroy(&doneCond);
        pthread_mutex_destroy(&doneMutex);
        return 0.0f;
    }

    uint64_t start = mach_absolute_time();
    atomic_store(&startGate, 1);
    // Wait for every worker to finish its work. This excludes pthread_join
    // overhead from the measured interval and avoids a busy-wait that would
    // steal CPU time from the workers.
    pthread_mutex_lock(&doneMutex);
    while (doneCount < created)
    {
        pthread_cond_wait(&doneCond, &doneMutex);
    }
    pthread_mutex_unlock(&doneMutex);
    uint64_t end = mach_absolute_time();

    // Reap the threads (outside of the measurement).
    for (size_t count = 0; count < created; count++)
    {
        pthread_join(threads[count], NULL);
    }
    pthread_cond_destroy(&doneCond);
    pthread_mutex_destroy(&doneMutex);
#ifdef __x86_64__
#if SFENCE_AT_VERY_END
    _mm_sfence();
#endif
#endif
    uint64_t elapsed = end - start;
    // convert absolute time ticks to nanoseconds, then to seconds
    double seconds = elapsed * timebase / 1000000000.0;
    //printf("%s (%s %d%s %d-thread %s): %f GB/s\n", (readWrite == MM_READ)? "read": "write", (seqRandom == MM_SEQ)? "sequential": "random", getN(bs), getByteUnit(bs), (int)nt, getTypeName(kind, readWrite), size / seconds / GB);
#if MM_DEBUG_LOG
    char bsString[10];  // "128K", "4K", "1M" ==> "%-4s" ==> "128K", "4K  ", "1M  "
    sprintf(bsString, "%d%s", getN(bs), getPrefix(bs));
    MM_LOG("%s %s%-4s T%-2d :%6.2f GB/s %-10s (%s)\n", (readWrite == MM_READ)? "read ": "write", (seqRandom == MM_SEQ)? "SEQ": "RND", bsString, (int)nt, size / seconds / GB, getBarString(size / seconds / GB), getTypeName(kind, readWrite));
#endif
#if 0
    MM_LOG("40x fake result...");
    return (size / seconds / GB) * 40;
#else
    return (size / seconds / GB);
#endif
}

//
// old versions of macOS don't include "ERMS" in the machdep.cpu.leaf7_features string.
// so, check the leaf7 feature bit instead.
//
#define LEAF7_ERMS_BIT 0x20  // bit 9

int mm_init(void)
{
    MM_LOG("%s entered\n", __func__);

    // we could set a higher thread priority for a root user.
    euid = geteuid();

    // determine if the output is terminal or file/pipe
    isTerminal = isatty(fileno(stdin));

    // ==== initialize ====

    tbread_platform = tbread;
    ntbread_platform = ntbread;
#if USE_BZERO
    tbwrite_platform = tbzero;
    ntbwrite_platform = ntbzero;
#else
    tbwrite_platform = tbwrite;
    ntbwrite_platform = ntbwrite;
#endif

    //
    // SSE4.1: https://docs.oracle.com/cd/E36784_01/html/E36859/gntbu.html
    // non-temporal load requires SSE4.1 and up. movntdqa.
    //
    // AVX2: https://docs.oracle.com/cd/E36784_01/html/E36859/gntae.html
    // vmovntdqa: ymm (256-bit) registers require AVX2. two vmovaps %ymm loads in one CPU cycle. and non-temporal load vmovntdqa.
    //
    //cpuFamily = sysctl_int32("hw.cpufamily");
#ifdef __x86_64__
    hasSSE41 = (sysctl_int32("hw.optional.sse4_1") != 0);
    hasAVX2 = (sysctl_int32("hw.optional.avx2_0") != 0);
    hasERMS = ((sysctl_int64("machdep.cpu.leaf7_feature_bits") & LEAF7_ERMS_BIT) != 0);
    if (hasSSE41)
    {
        ntbread_platform = ntbread_sse41;
#if USE_BZERO
        ntbwrite_platform = ntbzero_sse41;
#else
        ntbwrite_platform = ntbwrite_sse41;
#endif
    }
    if (hasAVX2)
    {
        tbread_platform = tbread_avx2;
        ntbread_platform = ntbread_avx2;
#if USE_BZERO
        tbwrite_platform = tbzero_avx2;
        ntbwrite_platform = ntbzero_avx2;
#else
        tbwrite_platform = tbwrite_avx2;
        ntbwrite_platform = ntbwrite_avx2;
#endif
    }
#endif

    mach_timebase_info_data_t mti = {1,1};
    kern_return_t kr = mach_timebase_info(&mti);
    timebase = (double)mti.numer / (double)mti.denom;
    KSLog("kr: %d\n", (int)kr);
    KSLog("timebase: %f\n", timebase);
    if (kr != KERN_SUCCESS)
    {
        printf("error: mach_timebase_info() failed. %ld\n", (long int)kr);
        // ignore mach_timebase_info() error. just use 1:1 ratio.
        //return kr;
    }

    return 0;
}

int mm_prep(size_t ts)
{
    MM_LOG("%s entered\n", __func__);

    testSize = ts;

    // ==== allocate/wire necessary memory blocks ====

    int prot = PROT_READ | PROT_WRITE;
    //int flags = MAP_ANON | MAP_PRIVATE | MAP_NOCACHE;
    int flags = MAP_ANON | MAP_PRIVATE;
    wired = mmap(NULL, testSize, prot, flags, VM_MAKE_TAG(VM_MEMORY_APPLICATION_SPECIFIC_1), 0);

    KSLog("wired: %p\n", wired);
    if (MAP_FAILED == wired) {
        int e = errno;
        printf("error: wired: errno: %d \"%s\"\n", e, strerror(e));
        return e;
    }

    buf = mmap(NULL, MM_MAX_BUF_SIZE, prot, flags, VM_MAKE_TAG(VM_MEMORY_APPLICATION_SPECIFIC_1), 0);

    KSLog("buf: %p\n", buf);
    if (MAP_FAILED == buf) {
        int e = errno;
        printf("error: buf: errno: %d \"%s\"\n", e, strerror(e));
        return e;
    }

    // random byte unwired memory
#ifdef __x86_64__
    randomBytes = _mm_malloc(testSize, PAGE_SIZE);
#else
    randomBytes = valloc(testSize);
#endif

    KSLog("randomBytes: %p\n", randomBytes);
    if (randomBytes == NULL) {
        return ENOMEM;
    }

    // fill random bytes
    arc4random_buf(randomBytes, testSize);

    // pre-calculate the random offsets
    size_t limit = testSize / 4096;
    random4KOffsetSize = limit * sizeof(off_t);
    random4KOffsets = mmap(NULL, random4KOffsetSize, prot, flags, VM_MAKE_TAG(VM_MEMORY_APPLICATION_SPECIFIC_1), 0);
    KSLog("randomOffsets: %p\n", random4KOffsets);
    if (MAP_FAILED == random4KOffsets) {
        int e = errno;
        printf("error: random 4K offsets: errno: %d \"%s\"\n", e, strerror(e));
        return e;
    }

    KSLog("calling mlock(random4KOffsets: %p, %llu)...\n", random4KOffsets, (unsigned long long)random4KOffsetSize);
    int r = mlock(random4KOffsets, random4KOffsetSize);
    if (r != 0) {
        printf("error: unable to wire the random 4K offset table. error: %d\n", r);
        return r;
    }

    KSLog("creating random 4K offsets...\n");
    for (size_t count = 0; count < limit; count++) {
        random4KOffsets[count] = count * 4096;
    }
    shuffleOffsets(random4KOffsets, limit);

    KSLog("calling mlock (wired: %p, length: %lld)...\n", wired, (long long)size);
    r = mlock(wired, testSize);
    if (r != 0) {
        printf("error: unable to wire the memory for measurement. error: %d\n", r);
        return r;
    }
    KSLog("mlock(wired): result: %d\n", r);

    KSLog("calling mlock (buf: %p, length: %lld)...\n", buf, (long long)MM_MAX_BUF_SIZE);
    r = mlock(buf, MM_MAX_BUF_SIZE);
    if (r != 0) {
        printf("error: unable to wire the temporary buffer. error: %d\n", r);
        return r;
    }
    KSLog("mlock(buf): result: %d\n", r);

    return r;
}

int mm_cleanup(void)
{
    MM_LOG("%s entered\n", __func__);
    int r = 0;

    // ==== cleanup ====

    if (randomBytes != NULL)
    {
#ifdef __x86_64__
        _mm_free(randomBytes);
#else
        free(randomBytes);
#endif
        randomBytes = NULL;
    }

    if (wired != NULL)
    {
        r = munlock(wired, testSize);
        KSLog("munlock(wired): result: %d\n", r);

        r = munmap(wired, testSize);
        KSLog("munmap(wired): result: %d\n", r);
        wired = NULL;
    }

    if (buf != NULL)
    {
        r = munlock(buf, MM_MAX_BUF_SIZE);
        KSLog("munlock(buf): result: %d\n", r);

        r = munmap(buf, MM_MAX_BUF_SIZE);
        KSLog("munmap(buf): result: %d\n", r);
        buf = NULL;
    }

    if (random4KOffsets != NULL)
    {
        r = munlock(random4KOffsets, random4KOffsetSize);
        KSLog("munlock(randomOffsets): result: %d\n", r);

        r = munmap(random4KOffsets, random4KOffsetSize);
        KSLog("munmap(randomOffsets): result: %d\n", r);
        random4KOffsets = NULL;
        random4KOffsetSize = 0;
    }

    return r;
}
