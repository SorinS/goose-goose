// B2.4 corpus: panics inside inlined callees, in the C's order. index_first
// inlines at (a bounds check) before divi (a division), so an index out of
// bounds with a zero divisor panics with "index out of bounds", as
// goose-goose's C does; div_first the other way round, with "division by
// zero". main runs both in bounds, then ends in div_first's panic (exit 1);
// difftest's (d) calls each with indices and divisors in and out of range.
// asm: at divi index_first div_first mix main
// exit: 1

fn at(s: u8[:], i: i64) -> u32 { return s[i] as u32; }
fn divi(a: u32, b: u32) -> u32 { return a / b; }
fn index_first(s: u8[:], a: u32, b: u32, i: i64) -> u32 { let x = at(s, i); return x + divi(a, b); }
fn div_first(s: u8[:], a: u32, b: u32, i: i64) -> u32 { let q = divi(a, b); return q + at(s, i); }
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var bytes: u8[8] = [3, 1, 4, 1, 5, 9, 2, 6];
    var h: u64 = 0;
    for i in 0..8 {
        h = mix(h, index_first(bytes, 1000 + i as! u32, (i + 1) as! u32, i as i64));
        h = mix(h, div_first(bytes, 77, (i | 1) as! u32, (7 - i) as i64));
    }
    print("inline_panic ", h);
    print(div_first(bytes, 5, 0, 99));
}
