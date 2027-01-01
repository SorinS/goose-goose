// B2.4 corpus: loops that more variables live through than the 15
// registers hold. The variables past the registers live in stack slots,
// rbp one of the registers; a register still holding a slot's value is read
// again, not the slot; a count in a slot is decremented in place, its
// branch the flags of that. blake_rounds: BLAKE2s's rounds over a local
// state of sixteen words (kept in variables), its G inlined, the message
// words read at constant indices; crowd: seventeen words through an ARX
// round, the count of turns a u8 argument that may be 0; crowd_call: a call
// in the loop; flat: as many words and no loop; and roomy, whose eleven
// words and count fit the registers. The eligibility rule keeps them in C
// without --all (a loop: roomy timed 7% and 12% slower than clang's and
// GCC's code, crowd 16% and blake_rounds 4% to 6% slower than clang's;
// flat, stack slots). main prints a checksum.
// asm: rotr g blake_rounds roomy crowd spin crowd_call flat mix main

fn rotr(x: u32, n: u32) -> u32 { return (x >> n) | (x << (32 - n)); }
fn g(v: u32[16]&, a: i64, b: i64, c: i64, d: i64, x: u32, y: u32) {
    v[a] = v[a] + v[b] + x; v[d] = rotr(v[d] ^ v[a], 16);
    v[c] = v[c] + v[d]; v[b] = rotr(v[b] ^ v[c], 12);
    v[a] = v[a] + v[b] + y; v[d] = rotr(v[d] ^ v[a], 8);
    v[c] = v[c] + v[d]; v[b] = rotr(v[b] ^ v[c], 7);
}
fn blake_rounds(h: u32[8]&, m: u32[16]&, rounds: u8) -> u32 {
    var v: u32[16] = [h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
    for r in 0..(rounds & 15) {
        g(v, 0, 4, 8, 12, m[0], m[1]); g(v, 1, 5, 9, 13, m[2], m[3]);
        g(v, 2, 6, 10, 14, m[4], m[5]); g(v, 3, 7, 11, 15, m[6], m[7]);
        g(v, 0, 5, 10, 15, m[8], m[9]); g(v, 1, 6, 11, 12, m[10], m[11]);
        g(v, 2, 7, 8, 13, m[12], m[13]); g(v, 3, 4, 9, 14, m[14], m[15]);
    }
    var x: u32 = 0;
    for i in 0..16 { x = (x ^ v[i]) * 3; }
    return x;
}
// Eleven words and a count: they fit the registers.
fn roomy(s: u32[11]&, n: u8) -> u32 {
    var a0 = s[0]; var a1 = s[1]; var a2 = s[2]; var a3 = s[3]; var a4 = s[4]; var a5 = s[5];
    var a6 = s[6]; var a7 = s[7]; var a8 = s[8]; var a9 = s[9]; var a10 = s[10];
    for i in 0..n {
        a0 += a4; a8 = rotr(a8 ^ a0, 16); a1 += a8; a4 = rotr(a4 ^ a1, 20);
        a2 += a5; a9 = rotr(a9 ^ a2, 24); a3 += a9; a5 = rotr(a5 ^ a3, 25);
        a6 += a7; a10 = rotr(a10 ^ a6, 16); a0 += a10; a7 = rotr(a7 ^ a0, 20);
        a1 += a5; a9 = rotr(a9 ^ a1, 24); a2 += a9; a5 = rotr(a5 ^ a2, 25);
        a3 += a4; a8 = rotr(a8 ^ a3, 16); a6 += a8; a4 = rotr(a4 ^ a6, 20);
    }
    return a0 ^ a1 ^ a2 ^ a3 ^ (a4 + a5 + a6) ^ (a7 - a8) ^ (a9 * 3) ^ a10;
}
fn crowd(s: u32[17]&, n: u8) -> u32 {
    var a0 = s[0]; var a1 = s[1]; var a2 = s[2]; var a3 = s[3]; var a4 = s[4]; var a5 = s[5];
    var a6 = s[6]; var a7 = s[7]; var a8 = s[8]; var a9 = s[9]; var a10 = s[10]; var a11 = s[11];
    var a12 = s[12]; var a13 = s[13]; var a14 = s[14]; var a15 = s[15]; var a16 = s[16];
    for i in 0..n {
        a0 += a4; a12 = rotr(a12 ^ a0, 16); a8 += a12; a4 = rotr(a4 ^ a8, 20);
        a1 += a5; a13 = rotr(a13 ^ a1, 24); a9 += a13; a5 = rotr(a5 ^ a9, 25);
        a2 += a6; a14 = rotr(a14 ^ a2, 16); a10 += a14; a6 = rotr(a6 ^ a10, 20);
        a3 += a7; a15 = rotr(a15 ^ a3, 24); a11 += a15; a7 = rotr(a7 ^ a11, 25);
        a16 = rotr(a16 + (a0 ^ a5 ^ a10 ^ a15), 29); a0 ^= a16;
        a0 += a5; a15 = rotr(a15 ^ a0, 16); a10 += a15; a5 = rotr(a5 ^ a10, 20);
        a1 += a6; a12 = rotr(a12 ^ a1, 24); a11 += a12; a6 = rotr(a6 ^ a11, 25);
    }
    return a0 ^ a1 ^ a2 ^ a3 ^ a4 ^ a5 ^ a6 ^ a7 ^ (a8 + a9 + a10 + a11) ^ (a12 - a13) ^ (a14 * 3) ^ a15 ^ a16;
}
recursive fn spin(x: u32, k: u8) -> u32 { if k == 0 { return x; } return spin(x * 3 + 1, k - 1) ^ 1; }
fn crowd_call(s: u32[8]&, n: u8) -> u32 {
    var a0 = s[0]; var a1 = s[1]; var a2 = s[2]; var a3 = s[3]; var a4 = s[4]; var a5 = s[5]; var a6 = s[6]; var a7 = s[7];
    for i in 0..(n & 15) {
        a0 = spin(a0 ^ a7, 2);
        a1 += a0; a2 = rotr(a2 ^ a1, 7); a3 += a2; a4 = rotr(a4 ^ a3, 9); a5 += a4; a6 = rotr(a6 ^ a5, 13); a7 += a6;
        a1 = rotr(a1 + a7, 18); a2 ^= a1; a3 = rotr(a3 + a2, 11); a4 ^= a3; a5 = rotr(a5 + a4, 5); a6 ^= a5; a7 = rotr(a7 + a6, 3);
    }
    return a0 ^ a1 ^ a2 ^ a3 ^ a4 ^ a5 ^ a6 ^ a7;
}
fn flat(s: u32[20]&) -> u32 {
    let a0 = s[0]; let a1 = s[1]; let a2 = s[2]; let a3 = s[3]; let a4 = s[4]; let a5 = s[5]; let a6 = s[6];
    let a7 = s[7]; let a8 = s[8]; let a9 = s[9]; let a10 = s[10]; let a11 = s[11]; let a12 = s[12]; let a13 = s[13];
    let a14 = s[14]; let a15 = s[15]; let a16 = s[16]; let a17 = s[17]; let a18 = s[18]; let a19 = s[19];
    s[0] = 0;
    let b = (a0 * a19) ^ (a1 * a18) ^ (a2 * a17) ^ (a3 * a16) ^ (a4 * a15) ^ (a5 * a14) ^ (a6 * a13) ^ (a7 * a12) ^ (a8 * a11) ^ (a9 * a10);
    return b + (a0 ^ a1 ^ a2 ^ a3 ^ a4 ^ a5 ^ a6 ^ a7 ^ a8 ^ a9) * (a10 + a11 + a12 + a13 + a14 + a15 + a16 + a17 + a18 + a19);
}

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var hs: u32[8] = [0; 8];
    var m: u32[16] = [0; 16];
    var s11: u32[11] = [0; 11];
    var s17: u32[17] = [0; 17];
    var s20: u32[20] = [0; 20];
    var seed: u64 = 0xbb67ae8584caa73b;
    var h: u64 = 0;
    for n in 0..2000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        hs[n & 7] = (seed >> 17) as! u32; m[n & 15] = (seed >> 29) as! u32; s17[n % 17] = (seed >> 11) as! u32; s11[n % 11] = (seed >> 3) as! u32; s20[n % 20] = (seed >> 23) as! u32;
        let k = (seed >> 50) as! u8;
        h = mix(h, blake_rounds(hs, m, k)); h = mix(h, roomy(s11, k & 31)); h = mix(h, crowd(s17, k & 31)); h = mix(h, crowd_call(hs, k)); h = mix(h, flat(s20));
    }
    print("crowded ", h);
}
