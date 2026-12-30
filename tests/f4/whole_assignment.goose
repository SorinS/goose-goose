// Whole assignment (spec 4.4) of a global's array, of the one a reference
// refers to, of a root struct's field and of a local a nested function
// captures; and a constructed array appended to a root struct's field
// (spec 4.2). The value is built in the array's place, after its old
// contents are gone; an exit inside it leaves the array empty.
root struct Tables {
    names: u8[>..] = [],
    counts: i64[>..<] = [],
    total: i64 = 0,
}
var tables = Tables {};
var G: i64[>..] = [10, 20, 30];
var H: i64[>..<] = [1, 2];

fn letters(n: i64) -> u8[>..] {
    var out: u8[>..] = [];
    for i in 0..n { out.push(97 + i as u8); }
    return out;
}
fn twice(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(s); out.append(s);
    return out;
}
fn fill(stop: bool) { G = [1, if stop { return; } else { 2 }]; }
fn reset(a: i64[>..<]&, n: i64) { a = [n, n + 1, n + 2]; }
fn replace(x: i64[>..<]&, y: i64[>..<]&) { x = copy(y); }
fn counts_of(n: i64) -> i64[>..<] { var out: i64[>..<] = []; for i in n { out.push(i * i); } return out; }

fn main() {
    let n = G.len;
    G = [n, n * 2];
    print(G);
    fill(true);
    print(G.len, " ", G);
    G.push(5);
    fill(false);
    print(G);
    reset(H, 7);
    print(H);
    var p: i64[>..<] = [1];
    var q: i64[>..<] = [2, 3];
    replace(p, q);
    print(p, " ", q);
    var local: u8[>..] = [];
    fn rebuild(k: i64) { local = letters(k); }
    rebuild(4);
    print(local);
    tables.total = 3;
    tables.names = letters(tables.total);
    tables.counts = counts_of(tables.total + 1);
    print(tables.names, " ", tables.counts);
    tables.names.append(twice("xy"));
    tables.counts.append(counts_of(2));
    print(tables.names, " ", tables.counts, " ", tables.names.len);
}
