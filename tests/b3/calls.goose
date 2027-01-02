// B2.2 corpus: calls. Assembly calling assembly with 1 to 10 arguments of
// every width (the first six in registers, the stack base among them, the
// rest on the stack), 8- and 16-bit arguments and results extended as C
// callers and callees take them, booleans, results of every width; calls
// into a function that formats a float (gg_float's snprintf saves xmm
// registers with movaps: it crashes unless the stack is 16-byte aligned
// at the call), values kept across calls in the registers
// the callee saves, calls as statements, and arguments that are calls.
// main runs each over edges and random arguments and prints a checksum.
// asm: one two three four five six seven eight nine ten
// asm: call_one call_six call_seven call_ten nested_args statement_call
// asm: keeps_across mixed_widths call_c aligned_odd aligned_even aligned_args
// asm: narrow_results small smaller flag pick_flag bool_args chain mix
// asm: table main next_random float_len

fn one(a: u8) -> u32 { return (a as u32) * 3 + 1; }
fn two(a: i8, b: u16) -> i32 { return (a as i32) * 5 - (b as i32); }
fn three(a: u16, b: i16, c: u32) -> u32 { return (a as u32) ^ ((b as i32) as! u32) ^ (c >> 3); }
fn four(a: i32, b: u64, c: i64, d: u8) -> i64 { return (a as i64) + (b as! i64) - c + (d as i64); }
fn five(a: u32, b: u32, c: u32, d: u32, e: u32) -> u32 { return a * 3 + b * 5 + c * 7 + d * 9 + e; }
fn six(a: u64, b: i8, c: u16, d: i32, e: u64, f: u8) -> u64 { return a ^ (b as! u64) ^ (c as u64) ^ (d as! u64) ^ e ^ (f as u64); }
fn seven(a: u8, b: u8, c: u8, d: u8, e: u8, f: u8, g: u8) -> u32 { return (a as u32) + (b as u32) * 2 + (c as u32) * 3 + (d as u32) * 4 + (e as u32) * 5 + (f as u32) * 6 + (g as u32) * 7; }
fn eight(a: i16, b: i16, c: i16, d: i16, e: i16, f: i16, g: i16, h: i16) -> i32 { return (a as i32) - (b as i32) + (c as i32) - (d as i32) + (e as i32) - (f as i32) + (g as i32) * 3 - (h as i32) * 5; }
fn nine(a: u64, b: u32, c: u16, d: u8, e: i64, f: i32, g: i16, h: i8, i: bool) -> u64 {
    var r = a ^ (b as u64) ^ (c as u64) ^ (d as u64);
    r = r + (e as! u64) + (f as! u64) + (g as! u64) + (h as! u64);
    if i { r = r * 3; }
    return r;
}
fn ten(a: u8, b: i8, c: u16, d: i16, e: u32, f: i32, g: u64, h: i64, i: bool, j: u8) -> u64 {
    var r = (a as u64) + (b as! u64) * 3 + (c as u64) * 5 + (d as! u64) * 7 + (e as u64) * 11 + (f as! u64) * 13 + g * 17 + (h as! u64) * 19;
    if i { r = r ^ (j as u64); }
    return r;
}
fn call_one(x: u32) -> u32 { return one(x as! u8) + one((x >> 8) as! u8); }
fn call_six(x: u64) -> u64 { return six(x, x as! i8, (x >> 8) as! u16, (x >> 16) as! i32, x * 3, (x >> 40) as! u8) + 1; }
fn call_seven(x: u32) -> u32 { return seven(x as! u8, (x >> 4) as! u8, (x >> 8) as! u8, (x >> 12) as! u8, (x >> 16) as! u8, (x >> 20) as! u8, (x >> 24) as! u8); }
fn call_ten(x: u64, y: u32) -> u64 { return ten(y as! u8, x as! i8, (x >> 8) as! u16, (y >> 8) as! i16, y, (x >> 32) as! i32, x, x as! i64, (y & 1) == 1, (x >> 56) as! u8); }
// Arguments that are calls, each value kept across the calls after it.
fn nested_args(x: u32, y: u32) -> u32 { return five(one(x as! u8), x + 1, one(y as! u8), y, two(x as! i8, y as! u16) as! u32); }
// A call for what it does not return: a statement, its value unused.
fn statement_call(x: u32) -> u32 { one(x as! u8); return x + 1; }
// Values live across calls, in rbx and r12 to r15.
fn keeps_across(a: u32, b: u32, c: u32) -> u32 {
    let p = a * 3; let q = b ^ c; let r = a + c;
    let s = one(p as! u8);
    let t = one(q as! u8);
    return p + q + r + s + t;
}
fn mixed_widths(a: i8, b: u16) -> i64 { return four(two(a, b), (b as u64) << 33, (a as i64) * 1000, (b >> 8) as! u8); }
// A function that stays in C (an array is memory) called from assembly.
// (B2.4) A constant local table, in the frame: the eligibility rule keeps
// table and call_c in C without --all (the C reads it from .rodata).
fn table(i: u32) -> u32 { let t: u32[8] = [3, 1, 4, 1, 5, 9, 2, 6]; return t[(i & 7) as i64]; }
fn call_c(x: u32) -> u32 { return table(x) + table(x >> 3) * 10; }
// A callee that formats a float: gg_float's snprintf saves xmm registers with movaps.
// (Its text is not the result: goose prints floats its own way.)
fn float_len(x: u32) -> u64 { let s = str((x as f64) * 0.5); return (x as u64) + ((s.len as u64) & 0); }
// From a frame of an odd and of an even number of pushed registers, and
// with arguments on the stack.
fn aligned_odd(x: u32) -> u64 { return float_len(x) + (x as u64); }
fn aligned_even(x: u32, y: u32) -> u64 { let a = float_len(x); let b = float_len(y); return a * 100 + b + (x as u64) + (y as u64); }
fn aligned_args(x: u32) -> u64 { return seven(x as! u8, 1, 2, 3, 4, 5, 6) as u64 + float_len(x); }
// Results of 8 and 16 bits, which the caller extends.
fn small(a: u32) -> u8 { return (a * 7) as! u8; }
fn smaller(a: u32) -> i16 { return (a * 9) as! i16; }
fn narrow_results(a: u32) -> i64 { return (small(a) as i64) + (smaller(a) as i64) * 3; }
fn flag(a: u32) -> bool { return a & 4 == 4; }
fn pick_flag(c: bool, a: u32, b: u32) -> u32 { return if c { a } else { b }; }
fn bool_args(a: u32, b: u32) -> u32 { return pick_flag(flag(a), a, b) + pick_flag(flag(b), b, 1); }
fn chain(a: u64) -> u64 { return six(four(a as! i32, a, 7, 3) as! u64, 1, 2, 3, a, 4) ^ nine(a, 1, 2, 3, 4, 5, 6, 7, true); }

var seed: u64 = 0x2545F4914F6CDD1D;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    let edges: u64[9] = [0, 1, 2, 0x7f, 0x80, 0xff, 0x7fffffff, 0x80000000, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            let x = e as! u32; let y = f as! u32;
            h = mix(h, call_one(x) as u64); h = mix(h, call_six(e)); h = mix(h, call_seven(x) as u64);
            h = mix(h, call_ten(e, y)); h = mix(h, nested_args(x, y) as u64); h = mix(h, statement_call(x) as u64);
            h = mix(h, keeps_across(x, y, x ^ y) as u64); h = mix(h, mixed_widths(x as! i8, y as! u16) as! u64);
            h = mix(h, call_c(x) as u64); h = mix(h, aligned_odd(x)); h = mix(h, aligned_even(x, y)); h = mix(h, aligned_args(x));
            h = mix(h, narrow_results(x) as! u64); h = mix(h, bool_args(x, y) as u64); h = mix(h, chain(e));
            h = mix(h, three(x as! u16, y as! i16, x) as u64); h = mix(h, eight(x as! i16, y as! i16, 1, 2, 3, 4, 5, 6) as! u64);
        }
    }
    for k in 0..3000 {
        let e = next_random(); let f = next_random();
        let x = e as! u32; let y = f as! u32;
        h = mix(h, call_one(x) as u64); h = mix(h, call_six(e)); h = mix(h, call_seven(x) as u64);
        h = mix(h, call_ten(e, y)); h = mix(h, nested_args(x, y) as u64); h = mix(h, statement_call(x) as u64);
        h = mix(h, keeps_across(x, y, x ^ y) as u64); h = mix(h, mixed_widths(x as! i8, y as! u16) as! u64);
        h = mix(h, call_c(x) as u64); h = mix(h, aligned_odd(x)); h = mix(h, aligned_even(x, y)); h = mix(h, aligned_args(x));
        h = mix(h, narrow_results(x) as! u64); h = mix(h, bool_args(x, y) as u64); h = mix(h, chain(e));
    }
    print("calls ", h);
}
