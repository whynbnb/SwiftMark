import Foundation

typealias CMSeqRandom = UInt32
typealias CMReadWrite = UInt32
typealias CMValue = UInt32
typealias CMKind = UInt32

let CM_SEQ: CMSeqRandom = 0
let CM_RANDOM: CMSeqRandom = 1
let CM_READ: CMReadWrite = 0
let CM_WRITE: CMReadWrite = 1
let CM_VALUE_RANDOM: CMValue = 0
let CM_VALUE_ZERO: CMValue = 1

let CM_MEMMOVE: CMKind = 0
let CM_NON_TEMPORAL: CMKind = 1
let CM_TEMPORAL: CMKind = 2
#if arch(x86_64)
let CM_REP: CMKind = 3
#endif

@_silgen_name("mm_init")
func cm_init() -> Int32

@_silgen_name("mm_prep")
func cm_prep(_ size: Int) -> Int32

@_silgen_name("mm_cleanup")
func cm_cleanup() -> Int32

@_silgen_name("mm_memmark")
func cm_memmark(
    _ seqRandom: CMSeqRandom,
    _ readWrite: CMReadWrite,
    _ size: Int,
    _ nt: Int,
    _ bs: Int,
    _ kind: CMKind,
    _ value: CMValue
) -> Float
