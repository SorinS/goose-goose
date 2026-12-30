// goose's standard library through goose-goose: its externs that the
// runtime defines (bits, float bits, math) and the functions built on them,
// several results among them, with their C prototypes.
import std;
import math;

fn main() {
    let hi, lo = mul_wide(0xffffffffffffffff, 3);
    let s, carry = add_carry(0xffffffffffffffff, 1, 1);
    let d, borrow = sub_borrow(0, 1, 0);
    print(hi, " ", lo, " ", s, " ", carry, " ", d, " ", borrow, " ", mul_hi(1 << 40, 1 << 40));
    print(popcount(0xf0f0), " ", clz(1), " ", ctz(8), " ", clz(0), " ", ctz(0));
    let x: u32 = 0x80000001;
    let y: u64 = 0x8000000000000001;
    print(rotl(x, 1), " ", rotr(x, 1), " ", rotl(y, 4), " ", rotr(y, 4), " ", byte_swap(0x1234 as u16), " ", byte_swap(0x11223344 as u32));
    print(sqrt(2.0), " ", floor(2.7), " ", pow(2.0, 10.0), " ", hypot(3.0, 4.0), " ", abs(-1.5));
    let v, ok = parse_int("-42");
    let w, fine = parse_int("x");
    print(v, " ", ok, " ", w, " ", fine, " ", gcd(12, 18));
}
