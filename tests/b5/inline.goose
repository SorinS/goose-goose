// B2.4 corpus: goose-goose's own inlining. Callees the C compilers inline
// (called from one place, or small) are lowered in place in their callers:
// straight ones (no branch but selects, no loop) in the caller's block,
// others with their branches, loops and early returns as blocks of the
// caller; nested inlining; a parameter of a constant argument; a reference
// and a slice handed on; a void callee of memory. fib is recursive and stays
// a call (and its caller fibs stays in C without --all: GCC makes fib's
// second call a loop, 1.12 times faster). Panics in inlined callees keep
// the C's order (inline_panic.goose).
// main runs each over many arguments and prints a checksum; difftest's (d)
// calls each with random arguments.
// asm: add3 twice rot clamp pick sum_to early nested uses_nested with_clamp
// asm: loopy earlies picks fib fibs bump bumps get2 gets at ats divi order
// asm: consts mix main

fn add3(a: u32, b: u32, c: u32) -> u32 { return a + b + c; }
fn twice(x: u64) -> u64 { return x * 2; }
fn rot(x: u32, n: u32) -> u32 { return (x << n) | (x >> (32 - n)); }
fn clamp(x: i32, lo: i32, hi: i32) -> i32 { if x < lo { return lo; } if x > hi { return hi; } return x; }
fn pick(c: bool, a: u64, b: u64) -> u64 { if c { return a; } return b; }
fn sum_to(n: u32) -> u32 { var s: u32 = 0; for i in 0..(n & 63) { s += i * 3 + 1; } return s; }
fn early(x: u32) -> u32 {
    if x > 100 { return x - 100; }
    let y = x * 7;
    if y > 300 { return y; }
    return y + 1;
}
fn nested(a: u32, b: u32) -> u32 { return add3(a, rot(b, 7), twice(a) as! u32); }
fn uses_nested(a: u32, b: u32) -> u32 { return nested(a, b) ^ nested(b, a); }
fn with_clamp(a: i32, b: i32) -> i32 { return clamp(a, -100, 100) + clamp(b, 0, 10) * 3; }
fn loopy(a: u32) -> u32 { return sum_to(a & 15) + sum_to((a >> 4) & 7); }
fn earlies(a: u32, b: u32) -> u32 { return early(a & 255) * 3 + early(b & 511); }
fn picks(a: u64, b: u64) -> u64 { return pick(a > b, a, b) - pick(a & 1 == 0, b, 7); }
recursive fn fib(n: u32) -> u32 { let m = n & 15; if m < 2 { return m; } return fib(m - 1) + fib(m - 2); }
fn fibs(n: u32) -> u32 { return fib(n) + 1; }
fn bump(x: u32[4]&, i: i64) { x[i] += 1; }
fn bumps(x: u32[4]&) { bump(x, 0); bump(x, 3); bump(x, 0); }
fn get2(x: u32[4]&, i: i64, j: i64) -> u32 { return x[i] ^ x[j]; }
fn gets(x: u32[4]&, k: i64) -> u32 { return get2(x, k & 3, (k + 1) & 3) + get2(x, 0, 2); }
fn at(s: u8[:], i: i64) -> u8 { return s[i]; }
fn ats(s: u8[:], i: i64, j: i64) -> u32 { let x: u32 = at(s, i); let y: u32 = at(s, j); return x + y; }
fn divi(a: u32, b: u32) -> u32 { return a / b; }
fn order(s: u8[:], a: u32, b: u32, i: i64) -> u32 { let x: u32 = at(s, i); return divi(a, b) + x; }
// Constant arguments: the callee's parameters constants wherever read.
fn consts(a: u32) -> u32 { return rot(a, 5) + add3(a, 3, 4) + rot(a, 27); }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var words: u32[4] = [1, 2, 3, 4];
    var bytes: u8[32] = [0; 32];
    var seed: u64 = 0x9e3779b97f4a7c15;
    for i in 0..32 { seed = seed * 6364136223846793005 + 1442695040888963407; bytes[i] = (seed >> 35) as! u8; }
    var h: u64 = 0;
    for n in 0..3000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        let a = (seed >> 17) as! u32; let b = (seed >> 29) as! u32;
        h = mix(h, uses_nested(a, b)); h = mix(h, with_clamp(a as! i32 >> 22, b as! i32 >> 26) as! u64);
        h = mix(h, loopy(a)); h = mix(h, earlies(a, b)); h = mix(h, picks(seed, seed >> 3));
        h = mix(h, consts(a));
        if n % 64 == 0 { h = mix(h, fibs(a)); }
        bumps(words); h = mix(h, gets(words, (seed >> 7) as! i64));
        let i = ((seed >> 40) & 31) as i64; let j = ((seed >> 50) & 31) as i64;
        h = mix(h, ats(bytes, i, j)); h = mix(h, order(bytes, a, b | 1, i));
    }
    print("inline ", h);
}
