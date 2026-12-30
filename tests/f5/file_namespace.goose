// F5: a declaration that names a namespace of its own (`fn
// outer_detail::f`, as goose-crypto's `fn bignum_detail::ec_add_m3`),
// written in a file of another namespace, resolves a name its own
// namespace lacks in the file's, as goose does.
namespace outer;

struct P { a: i64 }

fn outer_detail::bump(p: const P&) -> P { return P { a: p.a + 1 }; }

fn ::main() {
    let x = outer::P { a: 3 };
    print(outer_detail::bump(x).a);
}
