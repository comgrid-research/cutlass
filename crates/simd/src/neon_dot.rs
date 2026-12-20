use core::arch::aarch64::{int8x16_t, int32x4_t};
use core::arch::asm;

/// Accumulate four signed-byte dot products in each 32-bit lane.
///
#[inline]
#[target_feature(enable = "neon,dotprod")]
pub(crate) fn dot4(acc: int32x4_t, a: int8x16_t, b: int8x16_t) -> int32x4_t {
    let mut acc = acc;
    // SAFETY: `sdot` only reads the supplied vector registers and writes
    // the accumulator; callers reach this kernel only after checking
    // that the CPU supports DotProd.
    #[allow(unsafe_code)]
    unsafe {
        asm!(
            "sdot {acc:v}.4s, {a:v}.16b, {b:v}.16b",
            acc = inout(vreg) acc,
            a = in(vreg) a,
            b = in(vreg) b,
            options(pure, nomem, nostack)
        );
    }
    acc
}

/// Accumulate four signed-byte dot products against one selected group of
/// four bytes from `b`.
///
#[inline]
#[target_feature(enable = "neon,dotprod")]
pub(crate) fn dot4_lane<const L: i32>(acc: int32x4_t, a: int8x16_t, b: int8x16_t) -> int32x4_t {
    let mut acc = acc;
    // SAFETY: `sdot` only reads the supplied vector registers and writes
    // the accumulator; callers reach this kernel only after checking
    // that the CPU supports DotProd. All uses provide a lane in `0..4`.
    #[allow(unsafe_code)]
    unsafe {
        asm!(
            "sdot {acc:v}.4s, {a:v}.16b, {b:v}.4b[{lane}]",
            acc = inout(vreg) acc,
            a = in(vreg) a,
            b = in(vreg) b,
            lane = const L,
            options(pure, nomem, nostack)
        );
    }
    acc
}
