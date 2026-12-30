// Numbers as goose converts and folds them (spec 3.1, 6.3): an integer
// becomes a float implicitly, a float an integer through a cast (toward
// zero, then modulo 2^64; NaN and the infinities 0); float literals and
// untyped float lets adapt to the type they are wanted at; constant
// integer expressions fold at i64 or u64, wrapping, and adapt; so do named
// constants.
let SZ = 15;
let TWICE = SZ * 2;
let K = 0.25;
const MASK = 0xff00 >> 4;

fn half(x: f32) -> f32 { return x * K; }
fn mean(xs: const i64[:]) -> f64 { var t = 0; for x in xs { t += x; } return t / xs.len; }
fn scaled(n: i64) -> f32 { return n * 0.1; }
fn wrap(x: f64) -> i64 { return x as! i64; }

fn main() {
    let n: i64 = 5;
    let f: f64 = n;
    let u: u64 = 7;
    print(f, " ", n * 0.5, " ", (n - 1) * 2.5, " ", u * 1.5, " ", u / 2.0, " ", n < 5.5);
    print(half(3.0), " ", mean([1, 2, 4]), " ", scaled(3), " ", 2 * half(1.0));
    let inf = 1.0 / 0.0;
    print(wrap(inf), " ", wrap(0.0 - inf), " ", wrap(inf - inf), " ", wrap(1e20), " ", wrap(-2.7), " ", 300.5 as! u8, " ", 3.9 as u8, " ", 1e19 as! i64);
    let small: u8 = SZ;
    let b: u8 = 3;
    let c: u8 = 'a' - 26;
    let d: i8 = -(1 << 7);
    print(small, " ", b + SZ, " ", TWICE, " ", c, " ", d, " ", MASK, " ", 1 << 64, " ", 9223372036854775807 + 1, " ", -7 % 3, " ", -7 / 2);
    var m: u64 = 1 << 40;
    m >>= n - 2;
    print(m, " ", 18446744073709551615 + 1, " ", 0xffffffffffffffff >> 60);
}
