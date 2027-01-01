// B1 corpus: ChaCha20's quarter round (RFC 8439, section 2.1) on u32, as the
// straight-line steps the first Lean proofs target. qr_step is the first
// line of the round: a += b; d ^= a; d <<<= 16. qr_a..qr_d compute each
// word of a whole round. The block function (section 2.3) stays in C and
// calls the steps; main checks it and the round against the RFC's vectors.
// Since B2.3 the quarter round over the state in memory compiles too, with
// --all (its calls of the steps keep it in C otherwise).
// asm: qr_step qr_b12 qr_d8 qr_b7 add32 qr_a qr_b qr_c qr_d rotl32
// asm: quarter_round main next_random

fn qr_step(a: u32, b: u32, d: u32) -> u32 { let s = a + b; let t = d ^ s; return (t << 16) | (t >> 16); }
fn qr_b12(b: u32, c: u32, d: u32) -> u32 { let t = b ^ (c + d); return (t << 12) | (t >> 20); }
fn qr_d8(a: u32, b: u32, d: u32) -> u32 { let s = a + b; let t = d ^ s; return (t << 8) | (t >> 24); }
fn qr_b7(b: u32, c: u32, d: u32) -> u32 { let t = b ^ (c + d); return (t << 7) | (t >> 25); }
fn add32(a: u32, b: u32) -> u32 { return a + b; }
fn rotl32(x: u32, n: u32) -> u32 { return (x << n) | (x >> (32 - n)); }

fn qr_a(a: u32, b: u32, c: u32, d: u32) -> u32 {
    let a1 = a + b; let d1x = d ^ a1; let d1 = (d1x << 16) | (d1x >> 16);
    let c1 = c + d1; let b1x = b ^ c1; let b1 = (b1x << 12) | (b1x >> 20);
    return a1 + b1;
}
fn qr_b(a: u32, b: u32, c: u32, d: u32) -> u32 {
    let a1 = a + b; let d1x = d ^ a1; let d1 = (d1x << 16) | (d1x >> 16);
    let c1 = c + d1; let b1x = b ^ c1; let b1 = (b1x << 12) | (b1x >> 20);
    let a2 = a1 + b1; let d2x = d1 ^ a2; let d2 = (d2x << 8) | (d2x >> 24);
    let c2 = c1 + d2; let b2x = b1 ^ c2;
    return (b2x << 7) | (b2x >> 25);
}
fn qr_c(a: u32, b: u32, c: u32, d: u32) -> u32 {
    let a1 = a + b; let d1x = d ^ a1; let d1 = (d1x << 16) | (d1x >> 16);
    let c1 = c + d1; let b1x = b ^ c1; let b1 = (b1x << 12) | (b1x >> 20);
    let a2 = a1 + b1; let d2x = d1 ^ a2; let d2 = (d2x << 8) | (d2x >> 24);
    return c1 + d2;
}
fn qr_d(a: u32, b: u32, c: u32, d: u32) -> u32 {
    let a1 = a + b; let d1x = d ^ a1; let d1 = (d1x << 16) | (d1x >> 16);
    let c1 = c + d1; let b1x = b ^ c1; let b1 = (b1x << 12) | (b1x >> 20);
    let a2 = a1 + b1; let d2x = d1 ^ a2;
    return (d2x << 8) | (d2x >> 24);
}

// Left in C: it reads and writes the state through a reference.
fn quarter_round(x: u32[16]&, ia: i64, ib: i64, ic: i64, id: i64) {
    let a = x[ia]; let b = x[ib]; let c = x[ic]; let d = x[id];
    let d1 = qr_step(a, b, d); let a1 = add32(a, b);
    let b1 = qr_b12(b, c, d1); let c1 = add32(c, d1);
    let d2 = qr_d8(a1, b1, d1); let a2 = add32(a1, b1);
    let b2 = qr_b7(b1, c1, d2); let c2 = add32(c1, d2);
    x[ia] = a2; x[ib] = b2; x[ic] = c2; x[id] = d2;
}

var seed: u64 = 0xBF58476D1CE4E5B9;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

fn main() {
    // Section 2.1.1.
    let a = qr_a(0x11111111, 0x01020304, 0x9b8d6f43, 0x01234567);
    let b = qr_b(0x11111111, 0x01020304, 0x9b8d6f43, 0x01234567);
    let c = qr_c(0x11111111, 0x01020304, 0x9b8d6f43, 0x01234567);
    let d = qr_d(0x11111111, 0x01020304, 0x9b8d6f43, 0x01234567);
    print("2.1.1 ", a, " ", b, " ", c, " ", d, " ", a == 0xea2a92f4 && b == 0xcb1cf8ce && c == 0x4581472e && d == 0x5881c4bb);
    // Section 2.3.2: key 00..1f, nonce 000000090000004a00000000, block 1.
    var x: u32[16] = [0x61707865, 0x3320646e, 0x79622d32, 0x6b206574, 0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c, 0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c, 0x00000001, 0x09000000, 0x4a000000, 0x00000000];
    let start = x;
    for round in 0..10 {
        quarter_round(x, 0, 4, 8, 12); quarter_round(x, 1, 5, 9, 13);
        quarter_round(x, 2, 6, 10, 14); quarter_round(x, 3, 7, 11, 15);
        quarter_round(x, 0, 5, 10, 15); quarter_round(x, 1, 6, 11, 12);
        quarter_round(x, 2, 7, 8, 13); quarter_round(x, 3, 4, 9, 14);
    }
    let expected: u32[16] = [0xe4e7f110, 0x15593bd1, 0x1fdd0f50, 0xc47120a3, 0xc7f4d1c7, 0x0368c033, 0x9aaa2204, 0x4e6cd4c3, 0x466482d2, 0x09aa9f07, 0x05d7c214, 0xa2028bd9, 0xd19c12b5, 0xb94e16de, 0xe883d0cb, 0x4e3c50a2];
    var matches = 0;
    for i in 0..16 {
        let word = add32(x[i], start[i]);
        if word == expected[i] { matches++; }
        print("2.3.2 ", i, " ", word);
    }
    print("2.3.2 matches ", matches, " of 16");
    for i in 0..400 {
        let r = next_random(); let s = next_random();
        let p = r as! u32; let q = (r >> 32) as! u32; let u = s as! u32; let v = (s >> 32) as! u32;
        print("r ", qr_step(p, q, u), " ", qr_b12(p, q, u), " ", qr_d8(p, q, u), " ", qr_b7(p, q, u), " ", qr_a(p, q, u, v), " ", qr_b(p, q, u, v), " ", qr_c(p, q, u, v), " ", qr_d(p, q, u, v), " ", rotl32(p, v));
    }
}
