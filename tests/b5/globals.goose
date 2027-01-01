// B2.4 corpus: globals. A global `let` whose value the checker knows is that
// constant in the assembly (the C's gg_globals holds it from the program's
// start, and nothing changes it): integers of every width and signedness,
// negative ones, a boolean, a 64-bit constant. A global `var` (bump, total)
// and a `let` the checker does not compute (SUM, 40 + 2 through a typed
// global, which folds no further: derived) are the C's gg_globals, which
// --all takes as [rel gg_globals+n]; without --all they stay in C, since
// no form Graken's reader takes reaches that. main prints a checksum.
// asm: scaled neg_add flagged masked wide_mul mix bump derived main total

let SCALE: u32 = 0x9e3779b9;
let SHIFT: u32 = 13;
let NEG: i16 = -1234;
let FLAG: bool = true;
let MASK: u8 = 0xf0;
let BIG: u64 = 0xff51afd7ed558ccd;
let SUM: i64 = 40 + (SHIFT as i64 - 11);
var counter: u64 = 0;

fn scaled(x: u32) -> u32 { return (x * SCALE) >> SHIFT; }
fn neg_add(x: i16) -> i16 { return x + NEG; }
fn flagged(x: u32) -> u32 { if FLAG { return x + 1; } return x; }
fn masked(x: u8) -> u8 { return x & MASK; }
fn derived(x: i64) -> i64 { return x * SUM - SUM; }
fn wide_mul(x: u64) -> u64 { return (x ^ (x >> 33)) * BIG; }
fn bump() -> u64 { counter += 1; return counter; }
fn total(x: u64) -> u64 { return counter + x; }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    var seed: u64 = 0xbe5466cf34e90c6c;
    for n in 0..3000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        let a = (seed >> 21) as! u32;
        h = mix(h, scaled(a)); h = mix(h, neg_add(a as! i16) as! u64); h = mix(h, flagged(a)); h = mix(h, masked(a as! u8));
        h = mix(h, derived(seed as! i64 >> 3) as! u64); h = mix(h, wide_mul(seed)); h = mix(h, bump()); h = mix(h, total(seed));
    }
    print("globals ", h);
}
