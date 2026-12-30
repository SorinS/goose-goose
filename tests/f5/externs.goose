// F5: goose's C conventions at the extern boundary (goose's
// docs/packages.md, spec 7.10). cpkg's sidecar puts a header in the
// program's C, after the generated types and before the extern
// prototypes, and compiles C of its own; goose-goose's C names the types
// the externs reach as goose's C does (gs_u64, sl_u32, r_cpkg_Pair_g4,
// a4_u32, l8_u8, cpkg_Pair_g4 with lo_g and hi_g), passes each argument as
// goose passes it (a reference as a pointer, a slice as data and length, a
// struct or an array by value), and writes the native parts for the link.
import cpkg from "./pkgs/cpkg";

fn main() {
    print(cpkg::add3(1, 2, 3));
    var p = cpkg::Pair { lo: 1, hi: 2 };
    cpkg::swap(p);
    print(p.lo, " ", p.hi);
    let ps = [cpkg::Pair { lo: 1, hi: 2 }, cpkg::Pair { lo: 3, hi: 4 }];
    print(cpkg::sum_pairs(ps));
    var xs: u32[5] = [1, 2, 3, 4, 5];
    cpkg::bump_all(xs[1..4], 10);
    print(xs[0], " ", xs[1], " ", xs[3], " ", xs[4]);
    let a: u32[4] = [7, 8, 9, 10];
    print(cpkg::total4(a));
    let r = cpkg::reversed4(a);
    print(r[0], " ", r[3]);
    let w = cpkg::widen(cpkg::Pair { lo: 5, hi: 6 }, 9);
    print(w.tag, " ", w.p.lo, " ", w.p.hi, " ", w.w[0], " ", w.w[1], " ", w.f);
    print(cpkg::wide_sum(w));
    var s: u8[..8] = [4, 5, 6];
    print(cpkg::short_len(s));
    print(cpkg::negate(-3, 4));
    let pl = cpkg::platform();
    print(pl >= 1 && pl <= 3);
    print(cpkg::scaled(5));
    print(cpkg::count("banana", 'a'));
    let q = cpkg::make_pair(11, 12);
    print(q.lo, " ", q.hi);
    print(cpkg::mix(1.5, 2.0, true), " ", cpkg::mix(1.5, 2.0, false));
    var buf: u8[3] = [0, 0, 0];
    print(cpkg::fill(buf, 9), " ", buf[0], " ", buf[2]);
}
