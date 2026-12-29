// B2.3 corpus: slices, a pointer and a length as goose-goose's C passes a
// gg_slice (two registers, or both on the stack where one register is left).
// Elements of every width read and written, `len`, slicing as gg_sub checks
// it (lo, hi, lo.., ..hi, ^ from the end), a slice of a slice, of a fixed
// array through a reference, a slice local rebound, and slices past the
// fifth register. main runs each inside the bounds (slice_bounds.goose and
// bounds.goose panic); difftest's (d) gives each slice a random length,
// the edges among them, and random indices.
// asm: at8 at_i8 at16 at_i16 at32 at_i32 at64 at_i64 at_bool set8 set_i16 set32
// asm: set64 inc8 count pair_sum tail_first window narrowed from_array
// asm: rebound last_byte last_two two_slices fifth sixth mix main

fn at8(s: const u8[:], i: i64) -> u8 { return s[i]; }
fn at_i8(s: const i8[:], i: u32) -> i8 { return s[i]; }
fn at16(s: const u16[:], i: i64) -> u16 { return s[i]; }
fn at_i16(s: const i16[:], i: u16) -> i16 { return s[i]; }
fn at32(s: const u32[:], i: i64) -> u32 { return s[i]; }
fn at_i32(s: const i32[:], i: i32) -> i32 { return s[i]; }
fn at64(s: const u64[:], i: u64) -> u64 { return s[i]; }
fn at_i64(s: const i64[:], i: i64) -> i64 { return s[i]; }
fn at_bool(s: const bool[:], i: i64) -> bool { return s[i]; }
fn set8(s: u8[:], i: i64, v: u8) { s[i] = v; }
fn set_i16(s: i16[:], i: i64, v: i16) { s[i] = v; }
fn set32(s: u32[:], i: u32, v: u32) { s[i] = v; }
fn set64(s: u64[:], i: i64, v: u64) { s[i] = v; }
fn inc8(s: u8[:], i: i64) { s[i] += 1; }
fn count(s: const u32[:]) -> i64 { return s.len; }
fn pair_sum(s: const u32[:], i: i64) -> u32 { return s[i] + s[i + 1]; }
fn tail_first(s: const u8[:], lo: i64) -> u8 { let t = s[lo..]; return t[0]; }
fn window(s: const u16[:], lo: i64, hi: i64, i: i64) -> u16 { let w = s[lo..hi]; return w[i]; }
fn narrowed(s: const u32[:], k: i64) -> i64 { let t = s[..k]; let u = t[1..]; return u.len; }
fn from_array(a: u32[16]&, lo: i64, hi: i64) -> u32 { let t = a[lo..hi]; return t[0] + (t.len as! u32); }
fn rebound(s: const u8[:], k: i64) -> u8 { var t = s; t = t[k..]; return t[0]; }
fn last_byte(s: const u8[:]) -> u8 { let t = s[^1..]; return t[0]; }
fn last_two(s: const u8[:]) -> u32 { let t = s[^2..]; return (t[0] as u32) * 7 + (t[1] as u32) + (t.len as! u32); }
fn two_slices(a: const u8[:], b: const u8[:], i: i64) -> u32 { return (a[i] as u32) * (b[i] as u32); }
fn fifth(a: u64, b: u64, c: u64, d: u64, e: u64, s: const u32[:], i: i64) -> u64 { return a + b + c + d + e + (s[i] as u64); }
fn sixth(a: u64, b: u64, c: u64, d: u64, s: const u32[:], i: i64) -> u64 { return a ^ b ^ c ^ d ^ (s[i] as u64); }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var b8: u8[40] = [0; 40];
    var bi8: i8[40] = [0; 40];
    var b16: u16[40] = [0; 40];
    var bi16: i16[40] = [0; 40];
    var b32: u32[40] = [0; 40];
    var bi32: i32[40] = [0; 40];
    var b64: u64[40] = [0; 40];
    var bi64: i64[40] = [0; 40];
    var bb: bool[40] = [false; 40];
    var arr: u32[16] = [0; 16];
    var seed: u64 = 0x243f6a8885a308d3;
    for i in 0..40 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        b8[i] = (seed >> 33) as! u8; bi8[i] = (seed >> 41) as! i8; b16[i] = (seed >> 23) as! u16; bi16[i] = (seed >> 29) as! i16;
        b32[i] = (seed >> 17) as! u32; bi32[i] = (seed >> 9) as! i32; b64[i] = seed; bi64[i] = (seed ^ 0x5555) as! i64; bb[i] = (seed >> 62) == 1;
        if i < 16 { arr[i] = (seed >> 11) as! u32; }
    }
    var h: u64 = 0;
    for i in 0..39 {
        let k = i as i64;
        h = mix(h, at8(b8, k)); h = mix(h, at_i8(bi8, k as! u32) as! u64); h = mix(h, at16(b16, k));
        h = mix(h, at_i16(bi16, k as! u16) as! u64); h = mix(h, at32(b32, k)); h = mix(h, at_i32(bi32, k as! i32) as! u64);
        h = mix(h, at64(b64, k as! u64)); h = mix(h, at_i64(bi64, k) as! u64);
        if at_bool(bb, k) { h = mix(h, 3); }
        set8(b8, k, (h >> 5) as! u8); set_i16(bi16, k, (h >> 9) as! i16); set32(b32, k as! u32, (h >> 13) as! u32); set64(b64, k, h);
        inc8(b8, k);
        h = mix(h, pair_sum(b32, k)); h = mix(h, tail_first(b8, k)); h = mix(h, window(b16, k / 2, k + 1, k / 2));
        h = mix(h, narrowed(b32, k + 1) as! u64); h = mix(h, rebound(b8, k)); h = mix(h, two_slices(b8, b8[1..], k));
        h = mix(h, fifth(1, 2, 3, 4, h, b32, k)); h = mix(h, sixth(5, 6, 7, h, b32, k));
        if i < 15 { h = mix(h, from_array(arr, k, 16)); }
    }
    h = mix(h, count(b32) as! u64); h = mix(h, last_byte(b8)); h = mix(h, last_two(b8[3..9]) as u64);
    print("slices ", h);
}
