// B2.3 corpus: ChaCha20 (RFC 8439) over a u32[16] state in memory. The
// quarter round written out over the state, with variable indices (each
// checked against 16) and with constant ones (no check); a double round of
// eight constant quarter rounds, straight-line, its sixteen words and the
// pointer more than the registers hold (stack slots keep it in C but with
// --all); and the block function, which stayed in C even with --all until
// B2.6 (its loop of eight quarter rounds over memory, double_round inlined,
// did not fit the registers; since B2.6 values spill inside the block).
// main checks section 2.3.2's block and prints a checksum of more blocks.
// asm: quarter column_qr double_round chacha_block mix main

fn quarter(x: u32[16]&, ia: i64, ib: i64, ic: i64, id: i64) {
    var a = x[ia]; var b = x[ib]; var c = x[ic]; var d = x[id];
    a += b; d ^= a; d = (d << 16) | (d >> 16);
    c += d; b ^= c; b = (b << 12) | (b >> 20);
    a += b; d ^= a; d = (d << 8) | (d >> 24);
    c += d; b ^= c; b = (b << 7) | (b >> 25);
    x[ia] = a; x[ib] = b; x[ic] = c; x[id] = d;
}
// The first column's quarter round, its indices constant.
fn column_qr(x: u32[16]&) {
    var a = x[0]; var b = x[4]; var c = x[8]; var d = x[12];
    a += b; d ^= a; d = (d << 16) | (d >> 16);
    c += d; b ^= c; b = (b << 12) | (b >> 20);
    a += b; d ^= a; d = (d << 8) | (d >> 24);
    c += d; b ^= c; b = (b << 7) | (b >> 25);
    x[0] = a; x[4] = b; x[8] = c; x[12] = d;
}
// Two rounds: the columns, then the diagonals.
fn double_round(x: u32[16]&) {
    var x0 = x[0]; var x1 = x[1]; var x2 = x[2]; var x3 = x[3];
    var x4 = x[4]; var x5 = x[5]; var x6 = x[6]; var x7 = x[7];
    var x8 = x[8]; var x9 = x[9]; var x10 = x[10]; var x11 = x[11];
    var x12 = x[12]; var x13 = x[13]; var x14 = x[14]; var x15 = x[15];
    x0 += x4; x12 ^= x0; x12 = (x12 << 16) | (x12 >> 16); x8 += x12; x4 ^= x8; x4 = (x4 << 12) | (x4 >> 20);
    x0 += x4; x12 ^= x0; x12 = (x12 << 8) | (x12 >> 24); x8 += x12; x4 ^= x8; x4 = (x4 << 7) | (x4 >> 25);
    x1 += x5; x13 ^= x1; x13 = (x13 << 16) | (x13 >> 16); x9 += x13; x5 ^= x9; x5 = (x5 << 12) | (x5 >> 20);
    x1 += x5; x13 ^= x1; x13 = (x13 << 8) | (x13 >> 24); x9 += x13; x5 ^= x9; x5 = (x5 << 7) | (x5 >> 25);
    x2 += x6; x14 ^= x2; x14 = (x14 << 16) | (x14 >> 16); x10 += x14; x6 ^= x10; x6 = (x6 << 12) | (x6 >> 20);
    x2 += x6; x14 ^= x2; x14 = (x14 << 8) | (x14 >> 24); x10 += x14; x6 ^= x10; x6 = (x6 << 7) | (x6 >> 25);
    x3 += x7; x15 ^= x3; x15 = (x15 << 16) | (x15 >> 16); x11 += x15; x7 ^= x11; x7 = (x7 << 12) | (x7 >> 20);
    x3 += x7; x15 ^= x3; x15 = (x15 << 8) | (x15 >> 24); x11 += x15; x7 ^= x11; x7 = (x7 << 7) | (x7 >> 25);
    x0 += x5; x15 ^= x0; x15 = (x15 << 16) | (x15 >> 16); x10 += x15; x5 ^= x10; x5 = (x5 << 12) | (x5 >> 20);
    x0 += x5; x15 ^= x0; x15 = (x15 << 8) | (x15 >> 24); x10 += x15; x5 ^= x10; x5 = (x5 << 7) | (x5 >> 25);
    x1 += x6; x12 ^= x1; x12 = (x12 << 16) | (x12 >> 16); x11 += x12; x6 ^= x11; x6 = (x6 << 12) | (x6 >> 20);
    x1 += x6; x12 ^= x1; x12 = (x12 << 8) | (x12 >> 24); x11 += x12; x6 ^= x11; x6 = (x6 << 7) | (x6 >> 25);
    x2 += x7; x13 ^= x2; x13 = (x13 << 16) | (x13 >> 16); x8 += x13; x7 ^= x8; x7 = (x7 << 12) | (x7 >> 20);
    x2 += x7; x13 ^= x2; x13 = (x13 << 8) | (x13 >> 24); x8 += x13; x7 ^= x8; x7 = (x7 << 7) | (x7 >> 25);
    x3 += x4; x14 ^= x3; x14 = (x14 << 16) | (x14 >> 16); x9 += x14; x4 ^= x9; x4 = (x4 << 12) | (x4 >> 20);
    x3 += x4; x14 ^= x3; x14 = (x14 << 8) | (x14 >> 24); x9 += x14; x4 ^= x9; x4 = (x4 << 7) | (x4 >> 25);
    x[0] = x0; x[1] = x1; x[2] = x2; x[3] = x3; x[4] = x4; x[5] = x5; x[6] = x6; x[7] = x7;
    x[8] = x8; x[9] = x9; x[10] = x10; x[11] = x11; x[12] = x12; x[13] = x13; x[14] = x14; x[15] = x15;
}
// The block: the state copied into out, ten double rounds, the state added.
fn chacha_block(state: u32[16]&, out: u32[16]&) {
    for i in 0..16 { out[i] = state[i]; }
    for r in 0..10 { double_round(out); }
    for i in 0..16 { out[i] += state[i]; }
}

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var state: u32[16] = [0x61707865, 0x3320646e, 0x79622d32, 0x6b206574, 0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c, 0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c, 0x00000001, 0x09000000, 0x4a000000, 0x00000000];
    var out: u32[16] = [0; 16];
    chacha_block(state, out);
    let expected: u32[16] = [0xe4e7f110, 0x15593bd1, 0x1fdd0f50, 0xc47120a3, 0xc7f4d1c7, 0x0368c033, 0x9aaa2204, 0x4e6cd4c3, 0x466482d2, 0x09aa9f07, 0x05d7c214, 0xa2028bd9, 0xd19c12b5, 0xb94e16de, 0xe883d0cb, 0x4e3c50a2];
    var matches = 0;
    for i in 0..16 { if out[i] == expected[i] { matches++; } }
    print("2.3.2 matches ", matches, " of 16");
    var h: u64 = 0;
    var x: u32[16] = [0; 16];
    for n in 0..64 {
        state[12] = n as! u32;
        chacha_block(state, out);
        for i in 0..16 { h = mix(h, out[i] as u64); x[i] = out[i]; }
        quarter(x, 0, 4, 8, 12); quarter(x, 1, 6, 11, 12); column_qr(x);
        for i in 0..16 { h = mix(h, x[i] as u64); }
    }
    print("chacha ", h);
}
