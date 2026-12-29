// A module in a directory of package shapes: `import area;` resolves
// against the package's root, not this file's directory.
namespace corner;

import shapes;
import area;

fn diagonal_squared(r: shapes::Rect) -> i64 { return r.w * r.w + r.h * r.h + area::of(r) - area::of(r); }
