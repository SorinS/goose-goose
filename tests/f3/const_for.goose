// const for (spec 6.5) over constants and types: each entry a block of its
// own, the binding a constant in expressions, array sizes and fills, a type
// in declarations and default<T>(); nested, its source seeing the outer
// binding; an empty source; returns from inside.
const ONE = 1;
const BYTE: u8 = 255;
const WORD = "word";
fn square_width(n: i64) -> i64 {
    var found = 0;
    const for <N> in [8, 16, 24, 32, 48, 64] {
        if n == 2 * N {
            let z: u64[N] = [0; N];
            found = z.len + N;
        }
    }
    return found;
}
fn first_match(n: i64) -> i64 {
    const for <K> in [3, 5, 7] {
        if n % K == 0 { return K; }
    }
    return -1;
}
fn narrow(n: u8) -> u8 { return n + 1; }
fn main() {
    print(square_width(16), " ", square_width(96), " ", square_width(5));
    print(first_match(10), " ", first_match(21), " ", first_match(11));
    const for <C> in [ONE] { print(narrow(C)); }
    const for <C> in [BYTE + 1] { print(C == 0); }
    const for <C> in [WORD, "x"] { print(C, " ", C.len); }
    const for <C> in [true, false] { if C { print("yes"); } else { print("no"); } }
    const for <C> in [2] {
        const for <D> in [C + 1, C * 10] {
            let a: i64[D] = [1; D];
            print(a.len);
        }
    }
    const for <T> in types<i32, bool, i64[3]> {
        let v: T = default<T>();
        print(v);
    }
    const for <E> in [] { print(E); }
    var total = 0;
    for i in 3 {
        const for <W> in [1, 10, 100] { total += i * W; }
    }
    print(total);
}
