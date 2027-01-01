// B2 corpus: loops. while, loop and for over integer ranges of every
// width and signedness (constant and argument bounds, empty ranges, lo
// above hi, negative bounds, `for i in n`), break and continue, block,
// nested loops, loops left from the middle and by an early return, loops
// whose bound is computed once though the body changes what it was
// computed from, and variables live through a loop. Every trip count that
// depends on an argument is kept small (masked), so that random arguments
// end quickly. main runs each function over edges and random arguments
// and prints a checksum.
// asm: while_sum loop_break for_u8 for_i8 for_u16 for_i16 for_u32 for_i32
// asm: for_u64 for_i64 for_n for_const for_empty for_neg for_down skip_odd
// asm: nested_mul nested_break mid_exit early_return find_bit bound_once
// asm: live_through count_down do_while block_loop continue_while
// asm: triangle two_loops loop_select mix main next_random

fn while_sum(n: u32) -> u32 { var i: u32 = 0; var s: u32 = 0; while i < (n & 31) { s = s + i * i; i += 1; } return s; }
fn loop_break(a: u32) -> u32 { var x = a; var k: u32 = 0; loop { if x < 10 { break; } x = x >> 1; k += 1; } return k * 100 + x; }
fn for_u8(a: u8) -> u32 { var s: u32 = 0; for i in 0..(a & 15) { s = s * 3 + (i as u32); } return s; }
fn for_i8(a: i8) -> i32 { var s: i32 = 0; for i in (a >> 3)..(a >> 2) { s = s * 5 + (i as i32); } return s; }
fn for_u16(a: u16, b: u16) -> u16 { var s: u16 = 1; for i in (a & 7)..(b & 15) { s = s * 7 + i; } return s; }
fn for_i16(a: i16) -> i16 { var s: i16 = 0; for i in -3..(a & 7) { s = (s << 1) ^ i; } return s; }
fn for_u32(a: u32, b: u32) -> u32 { var s = b; for i in a..(a + (b & 15)) { s = (s ^ i) * 0x9e3779b1; } return s; }
fn for_i32(a: i32) -> i32 { var s: i32 = 0; for i in (a & 7) - 4..4 { s = s * 2 - i; } return s; }
fn for_u64(a: u64, b: u64) -> u64 { var s: u64 = 0; for i in b..(b + (a & 15)) { s = s + (i ^ a); } return s; }
fn for_i64(a: i64) -> i64 { var s: i64 = 0; for i in (a & 15) - 8..(a & 15) { s = s ^ (i * 977); } return s; }
fn for_n(n: u8) -> u32 { var s: u32 = 0; let m = n & 15; for i in m { s = s + (i as u32) * 3; } return s; }
fn for_const(a: u32) -> u32 { var s = a; for i in 0..8 { s = (s << 3) ^ (s >> 5) ^ (i as u32); } return s; }
fn for_empty(a: u32) -> u32 { let five: u32 = 5; let nine: u32 = 9; let three: u32 = 3; var s = a; for i in five..five { s = s + i; } for j in nine..three { s = s * j; } return s; }
fn for_neg(a: i32) -> i32 { var s: i32 = 0; for i in -10..-(a & 7) { s = s + i; } return s; }
fn for_down(a: u32) -> u32 { var s: u32 = 0; var i = a & 31; while i > 0 { i -= 1; s = s * 2 + i; } return s; }
fn skip_odd(a: u32) -> u32 { var s: u32 = 0; for i in 0..(a & 31) { if i & 1 == 1 { continue; } s = s + i; } return s; }
fn nested_mul(a: u32, b: u32) -> u32 {
    var s: u32 = 0;
    for i in 0..(a & 7) { for j in 0..(b & 7) { s = s + i * j + 1; } }
    return s;
}
fn nested_break(a: u32) -> u32 {
    var s: u32 = 0;
    for i in 0..(a & 7) {
        var j: u32 = 0;
        while true { if j >= i { break; } s = s * 3 + j; j += 1; }
    }
    return s;
}
fn mid_exit(a: u64) -> u64 { var x = a; var n: u64 = 0; while n < 40 { x = x * 6364136223846793005 + 1442695040888963407; if x >> 60 == 15 { break; } n += 1; } return x ^ n; }
fn early_return(a: u32, b: u32) -> u32 { for i in 0..(a & 31) { if (i * b) & 7 == 5 { return i; } } return 99; }
fn find_bit(v: u64) -> u32 { var i: u32 = 0; while i < 64 { if (v >> i) & 1 != 0 { return i; } i += 1; } return 64; }
fn bound_once(a: u32) -> u32 { var n = a & 15; var s: u32 = 0; for i in 0..n { n = n + 1; s = s + i; } return s * 100 + n; }
fn live_through(a: u32, b: u32) -> u32 { let k = a * 7 + b; var s: u32 = 0; for i in 0..(b & 15) { s = s + (i ^ k); } return s + k; }
fn count_down(a: i32) -> i32 { var i = a & 63; var s: i32 = 0; while i != 0 { s = s + i; i -= 1; } return s; }
fn do_while(a: u32) -> u32 { var x = a; loop { x = (x >> 1) ^ (x & 1) * 0xedb88320; if x & 255 < 40 { break; } } return x; }
fn block_loop(a: u32) -> u32 {
    var s: u32 = 0;
    for i in 0..(a & 15) {
        block {
            if i == 3 { break; }
            s = s + i;
            if i > 10 { break; }
            s = s * 2;
        }
    }
    return s;
}
fn continue_while(a: u32) -> u32 { var i: u32 = 0; var s: u32 = 0; while i < (a & 31) { i += 1; if i & 3 == 0 { continue; } s = s + i; } return s; }
fn triangle(a: u8) -> u32 { var s: u32 = 0; for i in 0..(a & 15) { for j in 0..i { s = s + (j as u32); } } return s; }
fn two_loops(a: u32) -> u32 {
    var s: u32 = 0;
    for i in 0..(a & 7) { s = s + i; }
    for j in 0..(a & 15) { s = s ^ (j << 2); }
    return s;
}
fn loop_select(a: u32, b: u32) -> u32 { var m: u32 = 0; for i in 0..(a & 15) { let v = (i * b) ^ a; if v > m { m = v; } } return m; }

var seed: u64 = 0x510E527FADE682D1;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    for i in 0..256 {
        h = mix(h, for_u8(i as! u8) as u64); h = mix(h, for_i8(i as! i8) as! u64); h = mix(h, for_n(i as! u8) as u64); h = mix(h, triangle(i as! u8) as u64);
        for j in 0..32 { h = mix(h, for_u16(i as! u16, j as! u16) as u64); }
        h = mix(h, for_i16((i - 128) as! i16) as! u64);
    }
    print("small ", h);
    h = 0;
    let edges: u64[9] = [0, 1, 2, 7, 15, 31, 0x7fffffff, 0x80000000, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            let a = e as! u32; let b = f as! u32;
            h = mix(h, while_sum(a) as u64); h = mix(h, loop_break(a) as u64); h = mix(h, for_u32(a, b) as u64); h = mix(h, for_i32(e as! i32) as! u64);
            h = mix(h, for_u64(e, f)); h = mix(h, for_i64(e as! i64) as! u64); h = mix(h, for_const(a) as u64); h = mix(h, for_empty(a) as u64);
            h = mix(h, for_neg(e as! i32) as! u64); h = mix(h, for_down(a) as u64); h = mix(h, skip_odd(a) as u64); h = mix(h, nested_mul(a, b) as u64);
            h = mix(h, nested_break(a) as u64); h = mix(h, mid_exit(e)); h = mix(h, early_return(a, b) as u64); h = mix(h, find_bit(e) as u64);
            h = mix(h, bound_once(a) as u64); h = mix(h, live_through(a, b) as u64); h = mix(h, count_down(e as! i32) as! u64); h = mix(h, do_while(a) as u64);
            h = mix(h, block_loop(a) as u64); h = mix(h, continue_while(a) as u64); h = mix(h, two_loops(a) as u64); h = mix(h, loop_select(a, b) as u64);
        }
    }
    for k in 0..20000 {
        let e = next_random(); let f = next_random();
        let a = e as! u32; let b = f as! u32;
        h = mix(h, while_sum(a) as u64); h = mix(h, loop_break(a) as u64); h = mix(h, for_u32(a, b) as u64); h = mix(h, for_i32(e as! i32) as! u64);
        h = mix(h, for_u64(e, f)); h = mix(h, for_i64(e as! i64) as! u64); h = mix(h, for_const(a) as u64); h = mix(h, for_empty(a) as u64);
        h = mix(h, for_neg(e as! i32) as! u64); h = mix(h, for_down(a) as u64); h = mix(h, skip_odd(a) as u64); h = mix(h, nested_mul(a, b) as u64);
        h = mix(h, nested_break(a) as u64); h = mix(h, mid_exit(e)); h = mix(h, early_return(a, b) as u64); h = mix(h, find_bit(e) as u64);
        h = mix(h, bound_once(a) as u64); h = mix(h, live_through(a, b) as u64); h = mix(h, count_down(e as! i32) as! u64); h = mix(h, do_while(a) as u64);
        h = mix(h, block_loop(a) as u64); h = mix(h, continue_while(a) as u64); h = mix(h, two_loops(a) as u64); h = mix(h, loop_select(a, b) as u64);
    }
    print("wide ", h);
}
