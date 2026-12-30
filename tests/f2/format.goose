// A user's format(out, v) renders its type wherever it occurs in what print,
// str and format render (spec 3.7): by value, or by reference to the storage
// the value lies in (a variable, a field, an element; a temporary for a
// computed value), at any depth, for a struct, an integer or a slice.
struct Money { cents: i64 }
struct Counter { n: i64 }
struct Line { item: const u8[:], price: Money, qty: i64 }
struct Tag { s: u8[:] }

fn format(out: u8[>..]&, m: Money) {
    format(out, "$", m.cents / 100, ".");
    if m.cents % 100 < 10 { out.push('0'); }
    format(out, m.cents % 100);
}
fn format(out: u8[>..]&, c: Counter&) { c.n++; format(out, "#", c.n); }
fn format(out: u8[>..]&, v: u16&) { format(out, "u16:", v as u64); }

fn total(lines: const Line[:]) -> Money {
    var t = 0;
    for l in lines { t += l.price.cents * l.qty; }
    return Money { t };
}

fn main() {
    let lines = [Line { item: "tea", price: Money { 450 }, qty: 2 }, Line { item: "cake", price: Money { 1205 }, qty: 1 }];
    print(lines[0]);
    print(total(lines), " ", lines);
    var c = Counter { 0 };
    print(c, " ", c, " ", c.n);
    let pair = [Counter { 10 }, Counter { 20 }];
    print(pair);
    let w: u16 = 7;
    print(w, " ", [w, w], " ", w + 1);
    var text: u8[>..] = [];
    format(text, Money { 5 }, " ", c);
    print(text, " ", str(Money { 199 }), " ", c.n);
}
