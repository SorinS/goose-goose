// A module whose declarations name their own namespace: the qualifier
// decides the namespace of the declaration and of the names inside it.
namespace lib;

struct detail::Rot { e1: u32, e2: u32 }
var detail::ROT: Rot = Rot { e1: 6, e2: 11 };
let detail::SCALE: i64 = 3;

fn detail::scaled(x: i64) -> i64 { return x * SCALE; }
fn spread() -> u32 { return detail::ROT.e1 + detail::ROT.e2; }
fn twice(x: i64) -> i64 { return detail::scaled(x) * 2; }
