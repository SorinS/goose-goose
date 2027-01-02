// B2 corpus: if and else. Statements that assign in one arm or both, arms
// of several statements (left as branches), else-if chains, nested ifs,
// guard, early returns from inside nested ifs, if values that become
// selects (cmov) and if values too big for one, return chains of cheap
// values (one select each, as clamp), a block left by break, values live
// across the branches, a value flipped where a bit is set (8, 32 and 64
// bits, the top bit too), and equality tests whose other arm is the same
// value where they hold. main runs the 8-bit functions over every
// argument, the others over edges and random arguments, and prints a
// checksum of each group.
// asm: assign_one assign_both several else_if nested guarded early_nested
// asm: sel_max sel_min sel_abs sel_sign sel_big chain3 chain_mixed
// asm: block_break live_across both_arms_i8 bump_u16 diamond_i64 steps
// asm: pick_u8 pick_i16 swap_if select_bool flip_flop mix b
// asm: flip_u8 flip_i32 flip_u64 same_zero differ_xor main next_random

fn assign_one(a: u32, b: u32) -> u32 { var x = a; if a < b { x = b * 3; } return x + 1; }
fn assign_both(a: i32, b: i32) -> i32 {
    var x: i32 = 0;
    if a > b { x = a - b; x = x * x; } else { x = b - a; x = x + 7; }
    return x;
}
fn several(a: u64, b: u64) -> u64 {
    var s = a;
    if (a ^ b) & 1 == 0 { s = s * 5; s = s ^ (b >> 3); s = s + 11; } else { s = s - b; s = s << 2; }
    return s;
}
fn else_if(a: i16) -> i16 {
    if a < -100 { return a + 100; }
    else if a < 0 { return a * 2; }
    else if a < 100 { return a ^ 0x55; }
    else { return a - 100; }
}
fn nested(a: u8, b: u8) -> u32 {
    var r: u32 = 0;
    if a > 10 {
        if b > 20 { r = (a as u32) * (b as u32); } else { r = (a as u32) + 1000; }
    } else {
        if b == 0 { r = 7; } else { r = (b as u32) << 3; }
    }
    return r;
}
fn guarded(a: u32, b: u32) -> u32 {
    guard a != 0 else { return b; }
    guard b > a else { return a - b; }
    return b - a;
}
fn early_nested(a: i64, b: i64) -> i64 {
    var x = a;
    if a > 0 {
        x = x * 3;
        if b > x { return b - x; }
        x = x + b;
    }
    if x == 0 { return -1; }
    return x;
}
fn sel_max(a: i32, b: i32) -> i32 { return if a > b { a } else { b }; }
fn sel_min(a: u64, b: u64) -> u64 { let m = if a < b { a } else { b }; return m; }
fn sel_abs(a: i64) -> i64 { return if a < 0 { -a } else { a }; }
fn sel_sign(a: i32) -> i32 { if a > 0 { return 1; } if a < 0 { return -1; } return 0; }
fn sel_big(a: u32, b: u32) -> u32 { return if a < b { (a * b) ^ (a + 17) ^ (b << 3) } else { (b - a) * 9 }; }
fn chain3(a: u16) -> u16 {
    if a < 10 { return 10; }
    if a > 1000 { return 1000; }
    if a == 500 { return 0; }
    return a;
}
fn chain_mixed(a: i8, b: i8) -> i8 {
    if a == b { return 0; }
    if a < b { return b - a; }
    return a - b;
}
fn block_break(a: u32) -> u32 {
    var r: u32 = 1;
    block {
        if a == 0 { break; }
        r = r + a;
        if a > 100 { break; }
        r = r * 3;
    }
    return r;
}
fn live_across(a: u32, b: u32, c: u32) -> u32 {
    let p = a * b; let q = b ^ c; let s = a + c;
    var r: u32 = 0;
    if p > q { r = p - q; } else { r = q - p + s; }
    return r ^ p ^ q ^ s;
}
fn both_arms_i8(a: i8, b: i8) -> i8 {
    var x: i8 = 0; var y: i8 = 0;
    if a > b { x = a; y = b; } else { x = b; y = a; }
    return x - y;
}
fn bump_u16(a: u16, b: u16) -> u16 { var x = a; if b & 1 != 0 { x += 1; } if b & 2 != 0 { x += 2; } if b & 4 != 0 { x ^= 0xffff; } return x; }
fn diamond_i64(a: i64, b: i64) -> i64 {
    var x: i64 = 0;
    if a < b { x = a * 7 - b; } else { x = b * 5 + a; }
    var y: i64 = 0;
    if x > 1000 { y = x >> 3; } else { y = x << 2; }
    return x + y;
}
fn steps(a: u32) -> u32 {
    var x = a;
    if x > 1000000 { x = x >> 4; }
    if x > 1000 { x = x >> 2; }
    if x > 10 { x = x - 10; }
    return x;
}
fn pick_u8(a: u8, b: u8, c: bool) -> u8 { if c { return a; } return b; }
fn pick_i16(a: i16, b: i16, c: i16) -> i16 { var r = a; if c < 0 { r = b; } return r; }
fn swap_if(a: u32, b: u32) -> u32 {
    var x = a; var y = b;
    if x > y { let t = x; x = y; y = t; }
    return (y - x) * 3 + x;
}
fn select_bool(a: u32, b: u32) -> bool { return if a > b { a - b > 10 } else { b - a > 20 }; }
fn flip_flop(a: u64, b: u64) -> u64 {
    var x = a; var y = b;
    if (a & 1) == 1 { x = b; y = a; }
    return (x << 1) ^ y;
}
fn flip_u8(a: u8, b: u8) -> u8 { var x = a; if b & 0x80 != 0 { x ^= 0xff; } return x; }
fn flip_i32(a: i32, b: u32) -> i32 { var x = a + 3; if b & 0x80000000 != 0 { x ^= -1; } return x; }
fn flip_u64(a: u64, b: u64) -> u64 { var x = a; if b & 0x400 != 0 { x ^= 0xffffffffffffffff; } return x ^ (b >> 3); }
fn same_zero(a: u64, b: u64) -> u64 { if a == b { return 0; } return a - b; }
fn differ_xor(a: u32, b: u32) -> u32 { return if a != b { a ^ b } else { 0 }; }

var seed: u64 = 0x3C6EF372FE94F82B;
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
    for i in 0..256 {
        let u = i as! u8; let s = i as! i8;
        for j in 0..256 {
            let v = j as! u8; let t = j as! i8;
            h = mix(h, nested(u, v) as u64);
            h = mix(h, chain_mixed(s, t) as! u64);
            h = mix(h, both_arms_i8(s, t) as! u64);
            h = mix(h, pick_u8(u, v, (i ^ j) & 1 == 0) as u64);
            h = mix(h, flip_u8(u, v) as u64);
        }
    }
    print("8-bit ", h);
    h = 0;
    for i in 0..65536 {
        let u = i as! u16; let s = i as! i16;
        h = mix(h, else_if(s) as! u64);
        h = mix(h, chain3(u) as u64);
        h = mix(h, bump_u16(u, (i * 7) as! u16) as u64);
        h = mix(h, pick_i16(s, (i ^ 0x5a5a) as! i16, (i * 3) as! i16) as! u64);
    }
    print("16-bit ", h);
    h = 0;
    let edges: u64[10] = [0, 1, 2, 100, 1000, 0x7fffffff, 0x80000000, 0xffffffff, 0x8000000000000000, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            h = mix(h, assign_one(e as! u32, f as! u32) as u64); h = mix(h, assign_both(e as! i32, f as! i32) as! u64);
            h = mix(h, several(e, f)); h = mix(h, guarded(e as! u32, f as! u32) as u64); h = mix(h, early_nested(e as! i64, f as! i64) as! u64);
            h = mix(h, sel_max(e as! i32, f as! i32) as! u64); h = mix(h, sel_min(e, f)); h = mix(h, sel_abs(e as! i64) as! u64);
            h = mix(h, sel_sign(e as! i32) as! u64); h = mix(h, sel_big(e as! u32, f as! u32) as u64); h = mix(h, block_break(e as! u32) as u64);
            h = mix(h, live_across(e as! u32, f as! u32, (e ^ f) as! u32) as u64); h = mix(h, diamond_i64(e as! i64, f as! i64) as! u64);
            h = mix(h, steps(e as! u32) as u64); h = mix(h, swap_if(e as! u32, f as! u32) as u64); h = mix(h, b(select_bool(e as! u32, f as! u32)));
            h = mix(h, flip_flop(e, f)); h = mix(h, flip_i32(e as! i32, f as! u32) as! u64); h = mix(h, flip_u64(e, f));
            h = mix(h, same_zero(e, f)); h = mix(h, differ_xor(e as! u32, f as! u32) as u64);
        }
    }
    for k in 0..20000 {
        let e = next_random(); let f = next_random();
        h = mix(h, assign_one(e as! u32, f as! u32) as u64); h = mix(h, assign_both(e as! i32, f as! i32) as! u64);
        h = mix(h, several(e, f)); h = mix(h, guarded(e as! u32, f as! u32) as u64); h = mix(h, early_nested(e as! i64, f as! i64) as! u64);
        h = mix(h, sel_max(e as! i32, f as! i32) as! u64); h = mix(h, sel_min(e, f)); h = mix(h, sel_abs(e as! i64) as! u64);
        h = mix(h, sel_sign(e as! i32) as! u64); h = mix(h, sel_big(e as! u32, f as! u32) as u64); h = mix(h, block_break(e as! u32) as u64);
        h = mix(h, live_across(e as! u32, f as! u32, (e ^ f) as! u32) as u64); h = mix(h, diamond_i64(e as! i64, f as! i64) as! u64);
        h = mix(h, steps(e as! u32) as u64); h = mix(h, swap_if(e as! u32, f as! u32) as u64); h = mix(h, b(select_bool(e as! u32, f as! u32)));
        h = mix(h, flip_flop(e, f)); h = mix(h, flip_i32(e as! i32, f as! u32) as! u64); h = mix(h, flip_u64(e, f));
        h = mix(h, same_zero(e, f)); h = mix(h, differ_xor(e as! u32, f as! u32) as u64);
    }
    print("wide ", h);
}
