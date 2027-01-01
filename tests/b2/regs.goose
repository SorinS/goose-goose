// B2 corpus: registers across blocks. Many variables live through a loop
// at once (more than the caller saves, so that rbx and r12 to r15 are
// pushed on entry and popped before the return), variables swapped and
// rotated at a block's end (a parallel move with a cycle), shifts and
// rotates by a variable count in a loop (cl is the counts', and the
// fourth argument leaves rcx), five arguments live through branches, and
// a variable whose value moves between registers. main runs each over
// edges and random arguments and prints a checksum.
// asm: many_live swap2 rotate3 fib_pair shift_loop rcx_loop five_args
// asm: pressure_if spill_free mix main next_random

fn many_live(a: u64, b: u64, n: u32) -> u64 {
    var x0 = a; var x1 = b; var x2 = a ^ b; var x3 = a + 1; var x4 = b + 2; var x5 = a * 3;
    var x6 = b * 5; var x7 = a ^ 7; var x8 = b ^ 11; var x9 = a + b; var x10 = a - b;
    for i in 0..(n & 7) {
        x0 = x0 + x1; x1 = x1 ^ x2; x2 = x2 + x3; x3 = x3 ^ x4; x4 = x4 + x5; x5 = x5 ^ x6;
        x6 = x6 + x7; x7 = x7 ^ x8; x8 = x8 + x9; x9 = x9 ^ x10; x10 = x10 ^ (i as u64);
    }
    return x0 ^ x1 ^ x2 ^ x3 ^ x4 ^ x5 ^ x6 ^ x7 ^ x8 ^ x9 ^ x10;
}
fn swap2(a: u32, b: u32, n: u32) -> u32 { var x = a; var y = b; for i in 0..(n & 15) { let t = x; x = y; y = t + i; } return x * 3 + y; }
fn rotate3(a: u32, b: u32, c: u32, n: u32) -> u32 { var x = a; var y = b; var z = c; for i in 0..(n & 15) { let t = x; x = y; y = z; z = t ^ i; } return x ^ (y << 1) ^ (z << 2); }
fn fib_pair(n: u32) -> u64 { var a: u64 = 0; var b: u64 = 1; for i in 0..(n & 63) { let t = a + b; a = b; b = t; } return a; }
fn shift_loop(a: u64, n: u32) -> u64 { var x = a; for i in 0..(n & 15) { x = (x << i) ^ (x >> (i + 1)); } return x; }
fn rcx_loop(a: u32, b: u32, c: u32, d: u32) -> u32 { var x = a; for i in 0..(b & 7) { x = (x << (d & 7)) | (x >> c); } return x ^ d; }
fn five_args(a: u32, b: u32, c: u32, d: u32, e: u32) -> u32 {
    var r: u32 = 0;
    if a > b { r = c * d; } else { r = d ^ e; }
    if c > e { r = r + a; } else { r = r - b; }
    return r ^ e;
}
fn pressure_if(a: u64, b: u64, c: u64) -> u64 {
    let p = a * b; let q = b * c; let r = a * c; let s = a + b + c; let t = a ^ b ^ c;
    var x: u64 = 0;
    if p > q { x = p - q + r; } else { x = q - p + s; }
    return x ^ t ^ p ^ q ^ r ^ s;
}
fn spill_free(a: u32, n: u32) -> u32 { var s = a; var k: u32 = 1; for i in 0..(n & 15) { s = s * 3 + k; k = k * 5 + i; } return s ^ k; }

var seed: u64 = 0x1F83D9ABFB41BD6B;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    let edges: u64[9] = [0, 1, 2, 7, 15, 0x7fffffff, 0x80000000, 0xffffffff, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            let a = e as! u32; let b = f as! u32;
            h = mix(h, many_live(e, f, b)); h = mix(h, swap2(a, b, a ^ b) as u64); h = mix(h, rotate3(a, b, a + b, b) as u64);
            h = mix(h, fib_pair(a) as u64); h = mix(h, shift_loop(e, b) as u64); h = mix(h, rcx_loop(a, b, a ^ b, b) as u64);
            h = mix(h, five_args(a, b, a + 1, b + 2, a ^ b) as u64); h = mix(h, pressure_if(e, f, e ^ f)); h = mix(h, spill_free(a, b) as u64);
        }
    }
    for k in 0..20000 {
        let e = next_random(); let f = next_random(); let g = next_random();
        let a = e as! u32; let b = f as! u32; let c = g as! u32;
        h = mix(h, many_live(e, f, b)); h = mix(h, swap2(a, b, c) as u64); h = mix(h, rotate3(a, b, c, b) as u64);
        h = mix(h, fib_pair(a) as u64); h = mix(h, shift_loop(e, b) as u64); h = mix(h, rcx_loop(a, b, c, (g >> 32) as! u32) as u64);
        h = mix(h, five_args(a, b, c, (e >> 32) as! u32, (f >> 32) as! u32) as u64); h = mix(h, pressure_if(e, f, g)); h = mix(h, spill_free(a, b) as u64);
    }
    print("regs ", h);
}
