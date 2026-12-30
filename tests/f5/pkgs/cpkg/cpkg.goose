// F5's package with C of its own (goose's docs/packages.md): its sidecar,
// cpkg.build, puts include/cpkg_inline.h in the program's C, whose static
// functions implement some of these externs against the generated types,
// and compiles src/cpkg.c, which implements the others with types of its
// own of the same layouts (spec 7.10, C.2).
namespace cpkg;

struct Pair { lo: u32, hi: u32 }
struct Wide { tag: u8, p: Pair, w: u64[2], f: f64 }

// In the header, static.
extern fn add3(a: u64, b: u64, c: u64) -> u64 = "cpkg_add3";
extern fn swap(p: Pair&) = "cpkg_swap";
extern fn sum_pairs(ps: const Pair[:]) -> u64 = "cpkg_sum_pairs";
extern fn bump_all(xs: u32[:], by: u32) = "cpkg_bump_all";
extern fn total4(a: u32[4]) -> u64 = "cpkg_total4";
extern fn reversed4(a: u32[4]) -> u32[4] = "cpkg_reversed4";
extern fn widen(p: Pair, tag: u8) -> Wide = "cpkg_widen";
extern fn wide_sum(w: const Wide&) -> f64 = "cpkg_wide_sum";
extern fn short_len(s: const u8[..8]&) -> i64 = "cpkg_short_len";
extern fn negate(x: i16, y: i32) -> i32 = "cpkg_negate";
extern fn platform() -> u8 = "cpkg_platform";
// Declared and never called: the header still implements it, so its types
// are in the C (spec 7.10).
extern fn unused_scale(v: const f32&) -> f32 = "cpkg_unused_scale";

// In src/cpkg.c, compiled with the sidecar's include, define and flag.
extern fn scaled(x: i32) -> i32 = "cpkg_scaled";
extern fn count(s: const u8[:], c: u8) -> i64 = "cpkg_count";
extern fn make_pair(lo: u32, hi: u32) -> Pair = "cpkg_make_pair";
extern fn mix(a: f32, b: f64, flag: bool) -> f64 = "cpkg_mix";
extern fn fill(out: u8[:], v: u8) -> bool = "cpkg_fill";
