// F5: what goose-crypto's bignum met past BigInt's tail, each accepted as
// goose accepts it.
struct BigInt { neg: bool, mag: u32[>..] }

// `.=` in generic code on a location that is not a reference assigns as
// `=` does (spec 3.8), as std's copy_from does.
fn copy_into<T>(dst: T[:], src: T[:]) { for i in dst.len { dst[i] .= src[i]; } }

// A value with no reference in it, read from a grow-shrink array, stored
// in a container: it refers into nothing.
fn copy_plain(dst: u32[:], src: const u32[:]) { for i in dst.len { dst[i] = src[i]; } }

// Shrinks its argument, and says what it removed.
fn trim(m: u32[>..]&) -> u32 {
    var removed: u32 = 0;
    while m.len > 0 && m[m.len - 1] == 0 { m.pop(); removed++; }
    return removed;
}

fn trimmed_empty(m: u32[>..]&) -> bool { trim(m); return m.len == 0; }

// The whole tail of a framed struct assigned, through a reference and in a
// local.
fn reset(x: BigInt&, from: const BigInt&) {
    x.mag = copy(from.mag);
    x.neg = from.neg;
}

// Recursion given provenance from outside it: the first call passes the
// caller's array, the inner ones a slice of the scratch array they share.
recursive fn sum_halves(a: const u32[:], scratch: u32[>..<]&) -> u64 {
    if a.len <= 2 { var s: u64 = 0; for x in a { s += x; } return s; }
    let mark = scratch.len;
    let half = a.len / 2;
    scratch.append(a[..half]);
    scratch.append(a[half..]);
    let s = sum_halves(scratch[mark..mark + half], scratch) + sum_halves(scratch[mark + half..], scratch);
    scratch.resize(mark);
    return s;
}

// A `let` slice of integers lives across a shrink of another array.
fn shift_into(r: u32[>..]&, scratch: u32[>..<]&) {
    let mark = scratch.len;
    scratch.append(r);
    let lo = scratch[mark..];
    r.clear();
    for x in lo { r.push(x + 1); }
    scratch.resize(mark);
}

fn main() {
    var src: u32[>..<] = [1, 2, 3];
    var a: u32[3] = [0, 0, 0];
    copy_into(a, src);
    var b: u32[3] = [0, 0, 0];
    copy_plain(b, src);
    print(a[2], " ", b[1]);
    var m: u32[>..] = [5, 0, 0];
    if trim(m) > 1 { print("trimmed ", m.len); }
    var z: u32[>..] = [0, 0];
    if !trimmed_empty(z) { print("not empty"); } else { print("empty"); }
    var w: u32[>..] = [7, 0];
    var removed: u32[>..] = [];
    removed.push(trim(w));
    print(removed[0], " ", w.len);
    var x = BigInt { neg: false, mag: [1, 2, 3] };
    let y = BigInt { neg: true, mag: [9] };
    reset(x, y);
    print(x.neg, " ", x.mag.len, " ", x.mag[0]);
    var l = BigInt { neg: false, mag: [] };
    l.mag = copy(x.mag);
    l.mag.push(4);
    print(l.mag.len, " ", x.mag.len);
    var scratch: u32[>..<] = [];
    let big: u32[7] = [1, 2, 3, 4, 5, 6, 7];
    print(sum_halves(big, scratch), " ", scratch.len);
    var r: u32[>..] = [10, 20];
    shift_into(r, scratch);
    print(r[0], " ", r[1], " ", scratch.len);
}
