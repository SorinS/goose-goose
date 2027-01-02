// B2 corpus: booleans. Parameters (0 or 1, extended to 32 bits as C
// callers pass a uint8_t), results (the low byte), locals assigned in
// branches, !, short-circuit && and || in conditions (jumps) and as values
// (and, or), == and != of booleans, nested and mixed, and conditions whose
// operands are side-effect free, so that computing the right operand of
// && or || whether or not it is needed gives the same result. main runs
// every function over every combination of its booleans and over edges
// and random integers, and prints a checksum.
// asm: not_b and_b or_b xor_b eq_b ne_b implies all3 any3 majority
// asm: cond_and cond_or cond_not cond_mixed val_and val_or val_not
// asm: in_range out_range between_i8 local_flag flag_loop picks both_or
// asm: de_morgan short_u64 bools_to_int count_true mix b main next_random

fn not_b(a: bool) -> bool { return !a; }
fn and_b(a: bool, b: bool) -> bool { return a && b; }
fn or_b(a: bool, b: bool) -> bool { return a || b; }
fn xor_b(a: bool, b: bool) -> bool { return a != b; }
fn eq_b(a: bool, b: bool) -> bool { return a == b; }
fn ne_b(a: bool, b: bool) -> bool { return !(a == b); }
fn implies(a: bool, b: bool) -> bool { return !a || b; }
fn all3(a: bool, b: bool, c: bool) -> bool { return a && b && c; }
fn any3(a: bool, b: bool, c: bool) -> bool { return a || b || c; }
fn majority(a: bool, b: bool, c: bool) -> bool { return (a && b) || (a && c) || (b && c); }
fn cond_and(a: u32, b: u32) -> u32 { if a > 10 && b < 20 { return a + b; } return a ^ b; }
fn cond_or(a: i32, b: i32) -> i32 { if a < 0 || b < 0 { return a * b; } return a - b; }
fn cond_not(a: u64) -> u64 { if !(a > 100) { return a * 3; } return a >> 1; }
fn cond_mixed(a: i16, b: i16, c: bool) -> i16 { if (a < b && c) || (a == 0 && !c) { return a; } return b; }
fn val_and(a: u8, b: u8) -> bool { return a > 3 && b != 7; }
fn val_or(a: i64, b: i64) -> bool { return a == b || a < -5; }
fn val_not(a: u16) -> bool { return !(a >= 1000); }
fn in_range(a: i32, lo: i32, hi: i32) -> bool { return a >= lo && a < hi; }
fn out_range(a: u32, lo: u32, hi: u32) -> bool { return !(a >= lo && a <= hi); }
fn between_i8(a: i8) -> bool { return a > -10 && a < 10; }
fn local_flag(a: u32, b: u32) -> u32 {
    var f = false;
    if a > b { f = true; }
    var g = a & 1 == 1;
    if f && g { return 1; }
    if f || g { return 2; }
    return 3;
}
fn flag_loop(a: u32) -> bool {
    var seen = false;
    for i in 0..(a & 15) { if (a >> i) & 3 == 3 { seen = true; } }
    return seen;
}
fn picks(a: bool, b: u32, c: u32) -> u32 { return if a { b } else { c }; }
fn both_or(a: bool, b: bool, x: u32) -> u32 { var r = x; if a || b { r = r + 1; } if a && b { r = r * 2; } return r; }
fn de_morgan(a: u32, b: u32) -> bool { return !(a < 5 || b > 9) == (a >= 5 && b <= 9); }
fn short_u64(a: u64, b: u64) -> u64 { if a != 0 && (b >> (a & 63)) > 0 { return a; } return b; }
fn bools_to_int(a: bool, b: bool) -> u32 { var r: u32 = 0; if a { r = r | 1; } if b { r = r | 2; } return r; }
fn count_true(a: bool, b: bool, c: bool) -> u8 { var n: u8 = 0; if a { n += 1; } if b { n += 1; } if c { n += 1; } return n; }

var seed: u64 = 0xA54FF53A5F1D36F1;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }
fn b(v: bool) -> u64 { if v { return 1; } return 0; }

fn main() {
    var h: u64 = 0;
    for m in 0..8 {
        let x = m & 1 != 0; let y = m & 2 != 0; let z = m & 4 != 0;
        h = mix(h, b(not_b(x))); h = mix(h, b(and_b(x, y))); h = mix(h, b(or_b(x, y))); h = mix(h, b(xor_b(x, y)));
        h = mix(h, b(eq_b(x, y))); h = mix(h, b(ne_b(x, y))); h = mix(h, b(implies(x, y))); h = mix(h, b(all3(x, y, z)));
        h = mix(h, b(any3(x, y, z))); h = mix(h, b(majority(x, y, z))); h = mix(h, picks(x, 5, 9) as u64);
        h = mix(h, both_or(x, y, 100) as u64); h = mix(h, bools_to_int(x, y) as u64); h = mix(h, count_true(x, y, z) as u64);
    }
    print("bools ", h);
    h = 0;
    for i in 0..256 {
        for j in 0..256 {
            h = mix(h, b(val_and(i as! u8, j as! u8)));
            h = mix(h, cond_mixed((i - 128) as! i16, (j - 128) as! i16, (i ^ j) & 1 == 0) as! u64);
        }
        h = mix(h, b(between_i8(i as! i8)));
    }
    print("8-bit ", h);
    h = 0;
    let edges: u64[10] = [0, 1, 5, 9, 10, 20, 100, 0x7fffffff, 0x80000000, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            h = mix(h, cond_and(e as! u32, f as! u32) as u64); h = mix(h, cond_or(e as! i32, f as! i32) as! u64); h = mix(h, cond_not(e));
            h = mix(h, b(val_or(e as! i64, f as! i64))); h = mix(h, b(val_not(e as! u16))); h = mix(h, b(in_range(e as! i32, f as! i32, 50)));
            h = mix(h, b(out_range(e as! u32, f as! u32, 100))); h = mix(h, local_flag(e as! u32, f as! u32) as u64); h = mix(h, b(flag_loop(e as! u32)));
            h = mix(h, b(de_morgan(e as! u32, f as! u32))); h = mix(h, short_u64(e, f));
        }
    }
    for k in 0..20000 {
        let e = next_random(); let f = if k % 4 == 0 { e } else { next_random() };
        h = mix(h, cond_and(e as! u32, f as! u32) as u64); h = mix(h, cond_or(e as! i32, f as! i32) as! u64); h = mix(h, cond_not(e & 255));
        h = mix(h, b(val_or(e as! i64, f as! i64))); h = mix(h, b(val_not(e as! u16))); h = mix(h, b(in_range(e as! i32, f as! i32, (e >> 32) as! i32)));
        h = mix(h, b(out_range(e as! u32, f as! u32, (e >> 32) as! u32))); h = mix(h, local_flag(e as! u32, f as! u32) as u64); h = mix(h, b(flag_loop(e as! u32)));
        h = mix(h, b(de_morgan((e & 15) as! u32, (f & 15) as! u32))); h = mix(h, short_u64(e & 1, f));
    }
    print("wide ", h);
}
