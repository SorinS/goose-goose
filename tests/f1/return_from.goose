// `from` is not reserved: `return e from f` is the long-distance return only
// where a function's name follows `from`, so a value named `from` returns.
struct Span { from: i64, to: i64 }

fn start(from: i64) -> i64 { return from; }
fn width(s: Span) -> i64 { let from = s.from; return s.to - from; }
fn first(s: Span) -> i64 {
    let from = s;
    return from.from;
}

fn main() {
    let s = Span { from: 3, to: 10 };
    print(start(4), " ", width(s), " ", first(s));
}
