// B2.2 corpus: spills. More values live at once than the registers hold,
// which take aligned stack slots instead of keeping the function in C:
// sixteen variables live through a branch, twelve values each read twice
// as written (tests/b1/shapes.goose's too_many_live), seven values live
// across a call (two more than the registers the callee saves), and nine
// parameters, three of them on the stack (the stack base after them),
// live across calls, and five parameters live across two calls with the
// stack base (six values for five registers the callee saves: a register
// argument stored to its slot on entry). main runs each over edges and
// random arguments and prints a checksum.
// asm: sixteen twelve across_call stack_params leaf mix keep_params main
// asm: next_random

fn sixteen(a: u64, b: u64, n: u32) -> u64 {
    var x0 = a; var x1 = b; var x2 = a ^ b; var x3 = a + 1; var x4 = b + 2; var x5 = a * 3;
    var x6 = b * 5; var x7 = a ^ 7; var x8 = b ^ 11; var x9 = a + b; var x10 = a - b;
    var x11 = a * 7; var x12 = b * 9; var x13 = a ^ 13; var x14 = b + 14; var x15 = a - 15;
    if n > 3 {
        x0 = x0 + x1; x1 = x1 ^ x2; x2 = x2 + x3; x3 = x3 ^ x4; x4 = x4 + x5; x5 = x5 ^ x6;
        x6 = x6 + x7; x7 = x7 ^ x8; x8 = x8 + x9; x9 = x9 ^ x10; x10 = x10 ^ x11; x11 = x11 + x12;
        x12 = x12 ^ x13; x13 = x13 + x14; x14 = x14 ^ x15; x15 = x15 + x0;
    }
    return x0 ^ x1 ^ x2 ^ x3 ^ x4 ^ x5 ^ x6 ^ x7 ^ x8 ^ x9 ^ x10 ^ x11 ^ x12 ^ x13 ^ x14 ^ x15;
}
fn twelve(a: u64, b: u64) -> u64 {
    let c1 = a ^ 3; let c2 = a ^ 5; let c3 = a ^ 7; let c4 = a ^ 11; let c5 = a ^ 13; let c6 = a ^ 17;
    let c7 = b ^ 3; let c8 = b ^ 5; let c9 = b ^ 7; let c10 = b ^ 11; let c11 = b ^ 13; let c12 = b ^ 17;
    return (c1 ^ c2 ^ c3 ^ c4 ^ c5 ^ c6 ^ c7 ^ c8 ^ c9 ^ c10 ^ c11 ^ c12) * (c1 + c2 + c3 + c4 + c5 + c6 + c7 + c8 + c9 + c10 + c11 + c12);
}
fn leaf(x: u64) -> u64 { return x * 0x9E3779B97F4A7C15 + 1; }
fn across_call(a: u64, b: u64) -> u64 {
    let p = a + 1; let q = a ^ b; let r = b * 3; let s = a - b; let t = a * 5; let u = b + 7; let v = a ^ 99;
    let w = leaf(p ^ v);
    return p + q * 3 + r * 5 + s * 7 + t * 9 + u * 11 + v * 13 + w;
}
fn keep_params(a: u64, b: u64, c: u64, d: u64, e: u64) -> u64 {
    let x = leaf(a);
    let y = leaf(b);
    return x + y + a * 3 + b * 5 + c * 7 + d * 11 + e * 13;
}
fn stack_params(a: u32, b: u32, c: u32, d: u32, e: u32, f: u32, g: u32, h: u32, i: u32) -> u64 {
    let x = leaf((a ^ b) as u64);
    let y = leaf((c + d) as u64);
    return x ^ y ^ (e as u64) ^ ((f as u64) << 8) ^ ((g as u64) << 16) ^ ((h as u64) << 24) ^ ((i as u64) << 32);
}

var seed: u64 = 0xD1B54A32D192ED03;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    let edges: u64[8] = [0, 1, 2, 7, 0x7fffffff, 0x80000000, 0xffffffff, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            let x = e as! u32; let y = f as! u32;
            h = mix(h, sixteen(e, f, y)); h = mix(h, twelve(e, f)); h = mix(h, across_call(e, f));
            h = mix(h, stack_params(x, y, x + 1, y + 2, x ^ y, x * 3, y * 5, x + y, x - y));
            h = mix(h, keep_params(e, f, e ^ f, e + f, e - f));
        }
    }
    for k in 0..20000 {
        let e = next_random(); let f = next_random();
        let x = e as! u32; let y = f as! u32;
        h = mix(h, sixteen(e, f, y)); h = mix(h, twelve(e, f)); h = mix(h, across_call(e, f));
        h = mix(h, stack_params(x, y, x + 1, y + 2, x ^ y, x * 3, y * 5, x + y, x - y));
        h = mix(h, keep_params(e, f, e ^ f, e + f, e - f));
    }
    print("spills ", h);
}
