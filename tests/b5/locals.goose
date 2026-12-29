// B2.4 corpus: local arrays. Kept in variables, one for each element, where
// every index is constant here (after inlining and unrolling); in an area of
// the frame where one is not, or the array is long, or its address goes to
// a call or a slice. Literals, fills, copies from a reference and from
// another local, a whole array assigned, a local handed by reference to an
// inlined callee (its variables) and to a recursive one (its address), a
// slice of a local, and an index out of bounds of a local (difftest's (d)
// calls oob_at with indices in and out of bounds; the program's own run
// stays in them). main prints a checksum.
// asm: lit4 lookup oob_at copy_sum assign_all through_inline set_two
// asm: through_call rmark slice_sum sum_of long_local fill_sum mix main

fn lit4(a: u32, b: u32) -> u32 {
    var t: u32[4] = [a, b, a ^ b, a + b];
    t[1] += t[0];
    t[3] = t[3] * 5;
    return t[0] + t[1] * 2 + t[2] + t[3];
}
// A constant table: the eligibility rule keeps lookup in C without --all
// (the C reads it from .rodata; the gate timed it 1.54 times clang's code).
fn lookup(i: i64) -> u32 {
    let t: u32[8] = [3, 1, 4, 1, 5, 9, 2, 6];
    return t[i & 7] * 10 + t[(i >> 3) & 7];
}
fn oob_at(i: i64, v: u16) -> u16 {
    var t: u16[4] = [v; 4];
    t[2] = v ^ 7;
    return t[i];
}
fn copy_sum(s: u32[8]&) -> u32 {
    var t = s;
    t[0] = 0;
    var acc: u32 = 0;
    for v in t { acc = acc * 3 + v; }
    return acc;
}
fn assign_all(a: u64, b: u64) -> u64 {
    var x: u64[4] = [a, b, a + b, a * b];
    var y: u64[4] = [0; 4];
    y = x;
    y[1] = 9;
    return x[1] + y[1] + y[3];
}
fn set_two(t: u32[4]&, a: u32) { t[1] = a; t[2] = a * 3; }
fn through_inline(a: u32) -> u32 {
    var t: u32[4] = [1, 2, 3, 4];
    set_two(t, a);
    return t[0] + t[1] + t[2] + t[3];
}
recursive fn rmark(t: u32[4]&, i: i64) {
    if i < 0 || i >= 4 { return; }
    t[i] = t[i] * 7 + 1;
    rmark(t, i + 2);
}
fn through_call(a: u32) -> u32 {
    var t: u32[4] = [a, a + 1, a + 2, a + 3];
    rmark(t, (a & 1) as i64);
    return t[0] ^ t[1] ^ t[2] ^ t[3];
}
fn sum_of(s: u8[:]) -> u32 { var n: u32 = 0; for x in s { n = n * 5 + x; } return n; }
fn slice_sum(a: u32) -> u32 {
    var t: u8[12] = [a as! u8, (a >> 8) as! u8, (a >> 16) as! u8, (a >> 24) as! u8, 5, 6, 7, 8, 9, 10, 11, 12];
    return sum_of(t[1..9]) + sum_of(t[(a & 3)..]);
}
fn long_local(k: i64) -> u64 {
    var big: u8[48] = [0; 48];
    for i in 0..48 { big[i] = (i * 3 + k) as! u8; }
    var h: u64 = 0;
    for i in 0..48 { h = h * 31 + big[(i * 7 + k) & 47]; }
    return h;
}
fn fill_sum(v: u32) -> u32 {
    var t: u32[6] = [v; 6];
    var s: u32 = 0;
    for i in 0..6 { t[i] += i as! u32; s += t[i]; }
    return s;
}

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var cells: u32[8] = [0; 8];
    var seed: u64 = 0x13198a2e03707344;
    var h: u64 = 0;
    for n in 0..3000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        let a = (seed >> 21) as! u32; let b = (seed >> 33) as! u32;
        cells[n & 7] = a;
        h = mix(h, lit4(a, b)); h = mix(h, lookup((seed >> 5) as! i64)); h = mix(h, oob_at(((seed >> 40) & 3) as! i64, b as! u16));
        h = mix(h, copy_sum(cells)); h = mix(h, assign_all(seed, seed >> 7)); h = mix(h, through_inline(a));
        h = mix(h, through_call(a)); h = mix(h, slice_sum(a)); h = mix(h, long_local((seed >> 50) as! i64));
        h = mix(h, fill_sum(b));
    }
    print("locals ", h);
}
