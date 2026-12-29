// Declarations that write their namespace (spec 11.1): a global's type and
// initializer resolve in the namespace its qualifier names.
import mods.qualified;

fn main() {
    print(lib::spread(), " ", lib::twice(7), " ", detail::ROT.e2, " ", detail::scaled(2));
}
