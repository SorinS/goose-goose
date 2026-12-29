// Packages from directories (spec 11.1, goose's docs/packages.md): the root
// declares each with `import name from "path";`, which imports its entry
// module name.goose; `import name.module;` and `import name.dir.module;`
// reach the others. Inside a package a naked import resolves against the
// package's root first, and a sourced import is a requirement the root's
// declaration must match.
import shapes from "./pkgs/shapes";
import units from "./pkgs/units";
import shapes.area;
import shapes.geometry.corner;

fn main() {
    let r = shapes::Rect { w: 3, h: 4 };
    print(shapes::perimeter(r), " ", area::of(r), " ", corner::diagonal_squared(r));
    print(units::to_mm(2), " ", shapes::labelled(r));
}
