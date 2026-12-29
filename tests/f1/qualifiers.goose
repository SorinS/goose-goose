// Function qualifiers that change nothing a program computes: deprecated
// (with or without its message), inline and simd, which goose-goose
// compiles as plain functions, and names that are qualifiers only before
// `fn`.
deprecated "use plus" fn add(a: i64, b: i64) -> i64 { return a + b; }
deprecated fn sub(a: i64, b: i64) -> i64 { return a - b; }
inline fn mul(a: i64, b: i64) -> i64 { return a * b; }
simd fn halve(xs: i64[:]) { for i in xs.len { xs[i] = xs[i] / 2; } }
recursive fn fact(n: i64) -> i64 { if n <= 1 { return 1; } return n * fact(n - 1); }

fn main() {
    var inline = 3;
    inline += add(1, 2);
    let deprecated = sub(10, inline);
    var xs = [2, 4, 6];
    halve(xs);
    inline fn sq(v: i64) -> i64 { return mul(v, v); }
    print(inline, " ", deprecated, " ", xs, " ", sq(5), " ", fact(5));
}
