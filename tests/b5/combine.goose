// B2.4 corpus: what the optimizer learned of memory. Adjacent narrow loads
// of one place's bytes, each shifted to its place and combined by | or +,
// read as one wider load (16, 32 and 64 bits; from an array at constant
// indices, from a slice at a checked index, from 16-bit halves); a store a
// later store to the same place overwrites, with no load of it between,
// left out; a load after a store to the same place, past stores to other
// bytes of the same base, the value stored. And the cases that stay as they
// are: a load between two stores, a signed byte, bytes out of order. main
// prints a checksum; difftest's (d) calls each with random buffers and
// indices.
// asm: le16 le32 le64 le16_slice le32_add halves be16 signed_pair gap
// asm: overwrite overwrite_read forward_past twice_bump mix main

fn le16(b: u8[8]&) -> u16 { return (b[0] as u16) | ((b[1] as u16) << 8); }
fn le32(b: u8[8]&) -> u32 { return (b[0] as u32) | ((b[1] as u32) << 8) | ((b[2] as u32) << 16) | ((b[3] as u32) << 24); }
fn le64(b: u8[8]&) -> u64 {
    return (b[0] as u64) | ((b[1] as u64) << 8) | ((b[2] as u64) << 16) | ((b[3] as u64) << 24)
        | ((b[4] as u64) << 32) | ((b[5] as u64) << 40) | ((b[6] as u64) << 48) | ((b[7] as u64) << 56);
}
fn le16_slice(s: u8[:], i: i64) -> u32 { return (s[i] as u32) | ((s[i + 1] as u32) << 8); }
fn le32_add(b: u8[8]&) -> u32 { return (b[4] as u32) + (b[5] as u32) * 256 + (b[6] as u32) * 65536 + (b[7] as u32) * 16777216; }
fn halves(h: u16[4]&) -> u32 { return (h[0] as u32) | ((h[1] as u32) << 16); }
// Big-endian, a signed byte, a gap: no combined load.
fn be16(b: u8[8]&) -> u16 { return ((b[0] as u16) << 8) | (b[1] as u16); }
fn signed_pair(b: i8[8]&) -> i32 { return (b[0] as i32) | ((b[1] as i32) << 8); }
fn gap(b: u8[8]&) -> u32 { return (b[0] as u32) | ((b[2] as u32) << 8); }
// Stores.
fn overwrite(a: u32[4]&, v: u32) { a[1] = v; a[2] = v + 1; a[1] = v * 3; }
fn overwrite_read(a: u32[4]&, v: u32) -> u32 { a[1] = v; let r = a[1] + a[0]; a[1] = v * 3; return r; }
fn forward_past(a: u64[4]&, v: u64) -> u64 { a[0] = v; a[1] = v ^ 5; a[2] = 9; return a[0] + a[1]; }
fn twice_bump(a: u16[8]&, i: i64) { a[i] += 1; a[3] += 2; a[i] += 1; }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var b: u8[8] = [0; 8];
    var sb: i8[8] = [0; 8];
    var h4: u16[4] = [0; 4];
    var w4: u32[4] = [0; 4];
    var d4: u64[4] = [0; 4];
    var h8: u16[8] = [0; 8];
    var bytes: u8[24] = [0; 24];
    var seed: u64 = 0x452821e638d01377;
    var h: u64 = 0;
    for n in 0..3000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        for i in 0..8 { b[i] = (seed >> (i * 7)) as! u8; sb[i] = (seed >> (i * 5)) as! i8; h8[i] = (seed >> (i * 3)) as! u16; }
        for i in 0..4 { h4[i] = (seed >> (i * 11)) as! u16; }
        bytes[n % 24] = seed as! u8;
        h = mix(h, le16(b)); h = mix(h, le32(b)); h = mix(h, le64(b)); h = mix(h, le16_slice(bytes, ((seed >> 40) % 23) as! i64));
        h = mix(h, le32_add(b)); h = mix(h, halves(h4)); h = mix(h, be16(b)); h = mix(h, signed_pair(sb) as! u64); h = mix(h, gap(b));
        overwrite(w4, seed as! u32); h = mix(h, w4[1] ^ w4[2]); h = mix(h, overwrite_read(w4, (seed >> 7) as! u32));
        h = mix(h, forward_past(d4, seed)); twice_bump(h8, ((seed >> 30) & 7) as i64); h = mix(h, h8[3] ^ h8[5]);
    }
    print("combine ", h);
}
