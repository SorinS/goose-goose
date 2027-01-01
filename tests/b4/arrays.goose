// B2.3 corpus: fixed arrays through references. Elements of every width
// read and written at variable and constant indices (each index checked
// against the length as the C's gg_index checks it: converted to int64_t
// as its type converts, compared unsigned), compound assignments, arrays
// inside structs, and `len`. main fills the arrays, runs each function over
// indices inside the bounds (the out-of-bounds panics are bounds.goose's)
// and prints a checksum; difftest's (d) calls each with random contents and
// random indices, the edges among them, in and out of bounds.
// asm: get8 get_i8 get16 get_i16 get32 get_i32 get64 get_i64 get_bool
// asm: put8 put_i16 put32 put64 put_bool bump32 bump_i8 add_into xor_pair
// asm: first_last swap sum4 low_index mixed_sum length inner_get inner_put
// asm: wide_i32 put_const far_pair store_load set_other indirect mix main

struct Box { tag: u8, words: u32[4], n: i16 }

fn get8(a: u8[16]&, i: i64) -> u8 { return a[i]; }
fn get_i8(a: i8[16]&, i: u32) -> i8 { return a[i]; }
fn get16(a: u16[8]&, i: i32) -> u16 { return a[i]; }
fn get_i16(a: i16[8]&, i: u8) -> i16 { return a[i]; }
fn get32(a: u32[16]&, i: i64) -> u32 { return a[i]; }
fn get_i32(a: i32[16]&, i: u64) -> i32 { return a[i]; }
fn get64(a: u64[4]&, i: i64) -> u64 { return a[i]; }
fn get_i64(a: i64[4]&, i: i16) -> i64 { return a[i]; }
fn get_bool(a: bool[8]&, i: u32) -> bool { return a[i]; }
fn put8(a: u8[16]&, i: i64, v: u8) { a[i] = v; }
fn put_i16(a: i16[8]&, i: u32, v: i16) { a[i] = v; }
fn put32(a: u32[16]&, i: i64, v: u32) { a[i] = v; }
fn put64(a: u64[4]&, i: u8, v: u64) { a[i] = v; }
fn put_bool(a: bool[8]&, i: i64, v: bool) { a[i] = v; }
fn bump32(a: u32[16]&, i: i64) -> u32 { a[i] += 1; return a[i]; }
fn bump_i8(a: i8[16]&, i: i64, d: i8) { a[i] -= d; }
fn add_into(a: u32[16]&, i: i64, j: i64) { a[i] = a[i] + a[j]; }
fn xor_pair(a: u64[4]&, i: i64) -> u64 { return a[i] ^ a[3 - i]; }
fn first_last(a: u32[16]&) -> u32 { return a[0] + a[15]; }
fn swap(a: u32[16]&, i: i64, j: i64) { let t = a[i]; a[i] = a[j]; a[j] = t; }
fn sum4(a: u16[8]&) -> u32 { return (a[0] as u32) + (a[1] as u32) + (a[2] as u32) + (a[3] as u32); }
fn low_index(a: u8[16]&, i: u8) -> u8 { return a[i & 15]; }
fn mixed_sum(a: i8[16]&, b: u16[8]&, i: i64) -> i64 { return (a[i] as i64) + (b[i] as i64); }
fn length(a: u32[16]&) -> i64 { return a.len; }
fn inner_get(b: Box&, i: u32) -> u32 { return b.words[i] + (b.n as! u32) + (b.tag as u32); }
fn inner_put(b: Box&, i: i64, v: u32) { b.words[i] = v; b.n = b.n - 1; b.tag = 7; }
fn wide_i32(a: i32[16]&, i: i64) -> i64 { return (a[i] as i64) * 3; }
fn put_const(a: u32[16]&, i: i64) { a[i] = 0xdeadbeef; }
fn far_pair(a: u64[4]&, i: i64) -> u64 { return a[i] ^ a[4 - i]; }
fn store_load(a: u32[16]&, i: i64, j: i64, v: u32) -> u32 { a[i] = v; return a[j]; }
fn set_other(a: u32[16]&, i: i64, j: i64, v: u32) -> u32 { a[i] = v; a[j] = 7; return a[i]; }
fn indirect(a: u32[16]&, b: u8[16]&, i: i64) -> u32 { return a[b[i]]; }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var b8: u8[16] = [0; 16];
    var bi8: i8[16] = [0; 16];
    var b16: u16[8] = [0; 8];
    var bi16: i16[8] = [0; 8];
    var b32: u32[16] = [0; 16];
    var bi32: i32[16] = [0; 16];
    var b64: u64[4] = [0; 4];
    var bi64: i64[4] = [0; 4];
    var bb: bool[8] = [false; 8];
    var bx = Box { tag: 3, words: [10, 20, 30, 40], n: -5 };
    var seed: u64 = 0x9e3779b97f4a7c15;
    for i in 0..16 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        b8[i] = (seed >> 33) as! u8; bi8[i] = (seed >> 41) as! i8; b32[i] = (seed >> 17) as! u32; bi32[i] = (seed >> 9) as! i32;
        if i < 8 { b16[i] = (seed >> 23) as! u16; bi16[i] = (seed >> 29) as! i16; bb[i] = (seed >> 63) == 1; }
        if i < 4 { b64[i] = seed; bi64[i] = (seed ^ 0xff00ff00ff00ff00) as! i64; }
    }
    var h: u64 = 0;
    for i in 0..16 {
        let k = i as i64;
        h = mix(h, get8(b8, k) as u64); h = mix(h, get_i8(bi8, k as! u32) as! u64);
        h = mix(h, get32(b32, k) as u64); h = mix(h, get_i32(bi32, k as! u64) as! u64);
        h = mix(h, low_index(b8, (i * 7) as! u8) as u64);
        put8(b8, k, (i * 3) as! u8); put32(b32, k, (i * 1000) as! u32);
        h = mix(h, bump32(b32, k) as u64); bump_i8(bi8, k, (i - 3) as! i8);
        add_into(b32, k, 15 - k);
        if i < 8 {
            h = mix(h, get16(b16, k as! i32) as u64); h = mix(h, get_i16(bi16, k as! u8) as! u64);
            if get_bool(bb, k as! u32) { h = mix(h, 1); }
            put_i16(bi16, k as! u32, (i * -100) as! i16); put_bool(bb, k, i % 3 == 0);
            h = mix(h, mixed_sum(bi8, b16, k) as! u64);
        }
        if i < 4 {
            h = mix(h, get64(b64, k)); h = mix(h, get_i64(bi64, k as! i16) as! u64);
            h = mix(h, xor_pair(b64, k)); put64(b64, k as! u8, h);
            h = mix(h, inner_get(bx, k as! u32) as u64); inner_put(bx, k, (h >> 7) as! u32);
        }
        swap(b32, k, (k * 5) % 16);
        h = mix(h, wide_i32(bi32, k) as! u64); if i % 4 == 0 { put_const(b32, k); }
        if i >= 1 && i < 4 { h = mix(h, far_pair(b64, k)); }
        h = mix(h, store_load(b32, k, 15 - k, (h >> 3) as! u32) as u64); h = mix(h, set_other(b32, k, (k * 3) % 16, (h >> 5) as! u32) as u64);
        b8[i] = b8[i] & 15; h = mix(h, indirect(b32, b8, k) as u64);
    }
    h = mix(h, first_last(b32) as u64); h = mix(h, sum4(b16) as u64); h = mix(h, length(b32) as! u64);
    for i in 0..16 { h = mix(h, b8[i] as u64); h = mix(h, b32[i] as u64); h = mix(h, bi8[i] as! u64); }
    for i in 0..8 { h = mix(h, bi16[i] as! u64); if bb[i] { h = mix(h, 2); } }
    print("arrays ", h, " ", bx.tag, " ", bx.n);
}
