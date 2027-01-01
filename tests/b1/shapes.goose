// B1 corpus: the shapes of function the backend takes and the ones it
// leaves in C. Taken: no parameters to five, unused parameters, constants
// that need each way of loading one, a tail value instead of a return, var
// bindings, grouping, an operand used twice, many values live at once, both
// instances of a generic function, (B2.1) an if, booleans, assignments,
// and (B2.2) a call, a division, six parameters (the stack base on the
// stack), and more values live at once than the registers hold (spilled).
// asm: zero seven big_const neg_const imm_const u32_const ident second
// asm: none_used five tail vars parens twice sum_sq live8 gadd dead sums_live
// asm: chooses compares assigns takes_bool calls divides six_params too_many_live
// asm: reads_global from_slot inner main nested next_random
// (B2.4) a global constant, as the constant it is. (B3) nested, inner and
// from_slot too, with --all.

fn zero() -> u32 { return 0; }
fn seven() -> i8 { return -7; }
fn big_const() -> u64 { return 0x123456789abcdef0; }
fn neg_const() -> i64 { return -2147483649; }
fn imm_const() -> i64 { return -2147483648; }
fn u32_const() -> u32 { return 4294967295; }
fn ident(a: i16) -> i16 { return a; }
fn second(a: u64, b: u64) -> u64 { return b; }
fn none_used(a: u32, b: u32) -> u32 { return 5; }
fn five(a: i8, b: u16, c: i32, d: u64, e: i64) -> i64 {
    let x = a * e;
    let y = b - c;
    return x + y + (d as! i64);
}
fn tail(a: u32, b: u32) -> u32 { a * b + 1 }
fn vars(a: i32) -> i32 { var x = a + 1; var y: i32 = x * x; return y - x; }
fn parens(a: u8, b: u8) -> u8 { return ((a + b) * (a - b)) ^ ((a)); }
fn twice(a: i64) -> i64 { return (a + a) - (a * a) + (a ^ a) + (a - a); }
fn sum_sq(a: i64, b: i64) -> i64 { return a * a + b * b; }
// Eight values live at once, the most the backend keeps in registers.
fn live8(a: u64, b: u64) -> u64 {
    let c = a + 1; let d = a + 2; let e = a + 3; let f = a + 4; let g = a + 5; let h = b + 6;
    return (a ^ b ^ c ^ d) + (e ^ f ^ g ^ h);
}
fn gadd<T>(a: T, b: T) -> T { return a + b; }
// Bindings nothing reads.
fn dead(a: u32, b: u32) -> u32 { let unused = a * b; let k = b << a; return a + 1; }

// Twelve values live at once as written, which fit in the registers once
// each sum is computed just before its product reads it.
fn sums_live(a: u64, b: u64) -> u64 {
    let c1 = a + 1; let c2 = a + 2; let c3 = a + 3; let c4 = a + 4; let c5 = a + 5; let c6 = a + 6;
    let c7 = b + 7; let c8 = b + 8; let c9 = b + 9; let c10 = b + 10;
    return c1 + c2 * c3 + c4 * c5 + c6 * c7 + c8 * c9 + c10 * a * b;
}
// Twelve values each read twice, by a chain of ^ and by one of +: live at
// once in any order, more than the registers hold.
fn too_many_live(a: u64, b: u64) -> u64 {
    let c1 = a ^ 3; let c2 = a ^ 5; let c3 = a ^ 7; let c4 = a ^ 11; let c5 = a ^ 13; let c6 = a ^ 17;
    let c7 = b ^ 3; let c8 = b ^ 5; let c9 = b ^ 7; let c10 = b ^ 11; let c11 = b ^ 13; let c12 = b ^ 17;
    return (c1 ^ c2 ^ c3 ^ c4 ^ c5 ^ c6 ^ c7 ^ c8 ^ c9 ^ c10 ^ c11 ^ c12) * (c1 + c2 + c3 + c4 + c5 + c6 + c7 + c8 + c9 + c10 + c11 + c12);
}
fn calls(a: u32) -> u32 { return zero() + a * 2; }
fn divides(a: u32, b: u32) -> u32 { return a / (b | 1); }
fn chooses(a: i32) -> i32 { return if a > 0 { a } else { -a }; }
fn compares(a: u8, b: u8) -> bool { return a < b; }
const K: u32 = 77;
fn reads_global(a: u32) -> u32 { return a + K; }
fn assigns(a: u32) -> u32 { var x = a; x += 1; return x; }
fn nested(a: u32) -> u32 { fn inner(b: u32) -> u32 { return b + 1; } return inner(a) + 1; }
fn six_params(a: u32, b: u32, c: u32, d: u32, e: u32, f: u32) -> u32 { return a + b + c + d + e + f; }
fn takes_bool(a: bool, b: u32) -> u32 { return b; }
var table: u32[>..] = [1, 2, 3, 4, 5, 6, 7, 8];
type Slot = u32 in table;
fn from_slot(s: Slot) -> u32 { return s + 1; }

var seed: u64 = 0xA0761D6478BD642F;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

fn main() {
    print("constants ", zero(), " ", seven(), " ", big_const(), " ", neg_const(), " ", imm_const(), " ", u32_const());
    print("generic ", gadd(200 as u8, 100), " ", gadd(9223372036854775807, 1));
    print("in C ", calls(5), " ", divides(100, 6), " ", chooses(-9), " ", compares(1, 2), " ", reads_global(1), " ", assigns(41), " ", nested(1), " ", six_params(1, 2, 3, 4, 5, 6), " ", takes_bool(true, 3), " ", from_slot(3 as Slot));
    let e: i64[9] = [-9223372036854775808, -2147483649, -65536, -129, -1, 0, 1, 255, 9223372036854775807];
    for a in e {
        for b in e {
            print("pair ", a, " ", b, ": ", ident(a as! i16), " ", second(a as! u64, b as! u64), " ", none_used(a as! u32, b as! u32), " ", tail(a as! u32, b as! u32), " ", vars(a as! i32), " ", parens(a as! u8, b as! u8), " ", twice(a), " ", sum_sq(a, b), " ", live8(a as! u64, b as! u64), " ", sums_live(a as! u64, b as! u64), " ", too_many_live(a as! u64, b as! u64), " ", gadd(a as! u8, b as! u8), " ", gadd(a, b));
            print("five ", five(a as! i8, b as! u16, a as! i32, b as! u64, a), " ", five(b as! i8, a as! u16, b as! i32, a as! u64, b), " ", dead(a as! u32, b as! u32));
        }
    }
    for i in 0..300 {
        let r = next_random(); let s = next_random();
        print("r ", ident(r as! i16), " ", second(r, s), " ", tail(r as! u32, s as! u32), " ", vars(r as! i32), " ", parens(r as! u8, s as! u8), " ", twice(r as! i64), " ", sum_sq(r as! i64, s as! i64), " ", live8(r, s), " ", sums_live(r, s), " ", too_many_live(r, s), " ", five(r as! i8, s as! u16, (r >> 8) as! i32, s, (s >> 3) as! i64), " ", gadd(r as! u8, s as! u8), " ", gadd(r as! i64, s as! i64));
    }
}
