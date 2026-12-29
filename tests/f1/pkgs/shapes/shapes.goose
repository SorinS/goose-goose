// The entry module of package shapes.
namespace shapes;

import units from "../units";
import units;

struct Rect { w: i64, h: i64 }

fn perimeter(r: Rect) -> i64 { return 2 * (r.w + r.h); }
fn labelled(r: Rect) -> i64 { return units::to_mm(r.w) + r.h; }
