// Numbers as goose lexes them (spec 2): an underscore between two digits
// of a run separates them, in decimal and hex integers, fractions and
// exponents, hex floats included; it is not part of the value.
fn main() {
    let a = 1_000_000;
    let b = 0xFF_AA;
    let c = 3.141_592;
    let d = 1_000e3;
    let e = 0x1.A_Bp3;
    let f = 1e1_0;
    let g: u64 = 18_446_744_073_709_551_615;
    print(a, " ", b, " ", c, " ", d, " ", e, " ", f, " ", g);
}
