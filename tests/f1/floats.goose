// Floats print as goose prints them: the fewest significant digits that
// read back as the value, laid out as %g lays them out at a precision of 15
// or more, a whole number with ".0", nan, inf and -inf; an f32 with its own
// digits.
fn main() {
    let a: f64 = 3.0;
    let b: f32 = 0.1;
    let c: f64 = 0.1 + 0.2;
    print(a, " ", b, " ", c, " ", 1.0 / 3.0, " ", 1e20, " ", 1e-5, " ", 123456789012345678.0, " ", -0.0, " ", 2.5e-300);
    let z: f64 = 0.0;
    print(z / z, " ", 1.0 / z, " ", -1.0 / z, " ", b * 3.0, " ", 100.0, " ", 1e15, " ", 1e16, " ", 0.0001, " ", 0.00001);
    let f: f32 = 16777217.0;
    print(f, " ", 3.4e38 as f32, " ", 1.0e-40 as f32, " ", 2.0 / 3.0 as f32, " ", 1.0 / 3.0);
    let xs = [0.5, 1.0, 1.25];
    print(xs);
    print(0.1 * 3.0, " ", 5e-324, " ", 1.7976931348623157e308, " ", 9007199254740993.0);
}
