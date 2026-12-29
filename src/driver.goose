// Files are loaded iteratively: import cycles do not recurse or reload files.
fn directory(path: const u8[:]) -> const u8[:] {
    var last = 0;
    for c, i in path { if c == '/' || c == '\\' { last = i + 1; } }
    return path[..last];
}
fn normalized(path: const u8[:]) -> u8[>..] {
    var result: u8[>..] = [];
    var components: i64[>..<] = [];
    var i = 0;
    if path.len >= 2 && path[1] == ':' { result.append(path[..2]); i = 2; }
    let absolute = path.len > i && (path[i] == '/' || path[i] == '\\');
    if absolute { result.push('/'); }
    while i < path.len {
        while i < path.len && (path[i] == '/' || path[i] == '\\') { i++; }
        let start = i;
        while i < path.len && path[i] != '/' && path[i] != '\\' { i++; }
        let part = path[start..i];
        if part.len == 0 || part == "." { continue; }
        if part == ".." && components.len > 0 {
            var previous = components[components.len - 1];
            if previous < result.len && result[previous] == '/' { previous++; }
            let parent = result.len - previous == 2 && result[previous] == '.' && result[previous + 1] == '.';
            if !parent { let p = components.pop(); result.resize(p); continue; }
        }
        if part == ".." && components.len == 0 && absolute { continue; }
        let base = result.len;
        if result.len > 0 && result[result.len - 1] != '/' { result.push('/'); }
        components.push(base); result.append(part);
    }
    return result;
}
fn load_file(path: const u8[:]) -> SourceId { return load_in(path, 0); }
// A file, read once whatever path reaches it; the package of its first.
fn load_in(path: const u8[:], package: i64) -> SourceId {
    let clean = normalized(path);
    for s, i in ctx.sources { if s.path == clean { return i as SourceId; } }
    let name = own_text(clean);
    let begin = ctx.text_storage.len;
    if !read_file(name, ctx.text_storage) { write_stderr(str("cannot read ", name, "\n")); exit(1); }
    ctx.sources.push(Source { path: name, text: ctx.text_storage[begin..], package: package });
    let id = (ctx.sources.len - 1) as SourceId;
    lex(id);
    return id;
}
// A directory as a prefix of the paths under it: empty for the current one,
// else with a trailing separator.
fn as_directory(path: const u8[:]) -> const u8[:] {
    let clean = normalized(path);
    if clean.len == 0 || clean[clean.len - 1] == '/' { return own_text(clean); }
    return own_text(str(clean, "/"));
}
// A directory (as_directory's form) as a path source relative to another,
// both from normalized; one absolute and one not, the first as it is.
fn relative_path(target: const u8[:], base: const u8[:]) -> const u8[:] {
    let absolute = target.len > 0 && (target[0] == '/' || (target.len >= 2 && target[1] == ':'));
    let base_absolute = base.len > 0 && (base[0] == '/' || (base.len >= 2 && base[1] == ':'));
    if absolute != base_absolute { return target; }
    // The components both start with, ending at a separator.
    var common = 0;
    var i = 0;
    while i < target.len && i < base.len && target[i] == base[i] { if target[i] == '/' { common = i + 1; } i++; }
    var out: u8[>..] = [];
    for j in common..base.len { if base[j] == '/' { out.append("../"); } }
    out.append(target[common..]);
    if out.len == 0 { return "."; }
    if out[0] != '.' { return own_text(str("./", out[..out.len - 1])); }
    return own_text(out[..out.len - 1]);
}
fn is_path_source(source: const u8[:]) -> bool {
    if source.len == 0 { return false; }
    if source[0] == '.' || source[0] == '/' || source[0] == '\\' { return true; }
    return source.len >= 2 && source[1] == ':';
}
fn find_package(name: const u8[:]) -> i64 {
    for p, i in ctx.packages { if i >= 2 && p.name == name { return i; } }
    return -1;
}
// The directory a path source names, relative to the file that names it.
fn package_root(n: NodeId) -> const u8[:] {
    let x = ctx.nodes[n];
    let source = ctx.tokens[the_token(x.foreign_name)].text;
    if !is_path_source(source) { error_at(the_token(x.foreign_name), str("not implemented yet: a package source other than a path (", source, "); goose-goose fetches nothing, so declare the package from a directory")); }
    if source[0] == '/' || source[0] == '\\' || (source.len >= 2 && source[1] == ':') { return as_directory(source); }
    return as_directory(str(directory(ctx.sources[ctx.tokens[x.token].file].path), source));
}
// `import name from "source";` in the root declares the package; elsewhere
// it is a requirement, which the root must have declared from that source.
fn declare_package(n: NodeId) -> i64 {
    let x = ctx.nodes[n];
    let name = ctx.tokens[ctx.nodes[the_node(first_child(n))].token].text;
    let root = package_root(n);
    let source = ctx.tokens[the_token(x.foreign_name)].text;
    let declared = find_package(name);
    if ctx.tokens[x.token].file == 0 {
        if declared >= 0 {
            if ctx.packages[declared].root != root { error_at(x.token, str("the package ", name, " is declared twice, from ", ctx.packages[declared].source, " and from ", source)); }
            return declared;
        }
        for p, i in ctx.packages { if i >= 2 && p.root == root { error_at(x.token, str("the packages ", p.name, " and ", name, " are declared from the same directory")); } }
        ctx.packages.push(Package { name: name, root: root, source: source });
        return ctx.packages.len - 1;
    }
    if declared < 0 { error_at(x.token, str("this file needs the package ", name, ": add `import ", name, " from \"", relative_path(root, ctx.packages[0].root), "\";` to ", ctx.sources[0].path, " (packages are declared by the root file only)")); }
    if ctx.packages[declared].root != root { error_at(x.token, str("this file needs the package ", name, " from ", source, ", which the root declares from ", ctx.packages[declared].source)); }
    return declared;
}
// An import's module, resolved as goose resolves it (packages.md): one with
// a leading dot relative to the importing file; any other first under the
// importing file's package root, then in a package the root declares named
// by its first part, then in the standard library.
fn import_file(n: NodeId, stdlib_path: const u8[:]) -> SourceId {
    let x = ctx.nodes[n];
    let from = ctx.tokens[x.token].file;
    let package = ctx.sources[from].package;
    if x.flags & IMPORT_SOURCED != 0 {
        let declared = declare_package(n);
        let name = ctx.packages[declared].name;
        let entry = str(ctx.packages[declared].root, name, ".goose");
        if !file_exists(entry) { error_at(x.token, str("the package ", name, " has no ", name, ".goose in ", ctx.packages[declared].root)); }
        return load_in(entry, declared);
    }
    var relative: u8[>..] = [];
    var rest: u8[>..] = [];
    var e = x.first.past;
    while e > 0 {
        if relative.len > 0 { relative.push('/'); }
        let part = ctx.tokens[ctx.nodes[ctx.edges[e - 1].value].token].text;
        relative.append(part);
        if e != x.first.past { if rest.len > 0 { rest.push('/'); } rest.append(part); }
        e = ctx.edges[e - 1].next.past;
    }
    relative.append(".goose");
    if x.flags & 1 != 0 {
        let local = str(directory(ctx.sources[from].path), relative);
        if file_exists(local) { return load_in(local, package); }
        error_at(x.token, str("cannot find import ", relative));
    }
    let own = str(ctx.packages[package].root, relative);
    if file_exists(own) { return load_in(own, package); }
    let first = ctx.tokens[ctx.nodes[the_node(first_child(n))].token].text;
    let declared = find_package(first);
    if declared >= 0 {
        let module = if rest.len == 0 { str(ctx.packages[declared].root, first, ".goose") } else { str(ctx.packages[declared].root, rest, ".goose") };
        if file_exists(module) { return load_in(module, declared); }
        error_at(x.token, str("cannot find import ", relative, ": the package ", first, " has no ", if rest.len == 0 { str(first, ".goose") } else { str(rest, ".goose") }));
    }
    let library = str(ctx.packages[1].root, relative);
    if file_exists(library) { return load_in(library, 1); }
    if ctx.packages[1].source.len == 0 { error_at(x.token, str("cannot find import ", relative, " (set GOOSE_STDLIB to goose's standard library)")); }
    error_at(x.token, str("cannot find import ", relative));
    return from;
}
// The standard library is GOOSE_STDLIB, where it is set, as for goose.
fn load_program(path: const u8[:], stdlib_path: const u8[:]) {
    var variable: u8[>..] = [];
    let from_environment = environment_variable("GOOSE_STDLIB", variable) && variable.len > 0;
    let library = if from_environment { own_text(variable) } else { stdlib_path };
    ctx.packages.push(Package { name: "", root: as_directory(directory(path)) });
    ctx.packages.push(Package { name: "std", root: as_directory(library), source: if from_environment { "GOOSE_STDLIB" } else { "" } });
    load_file(path);
    var file = 0;
    while file < ctx.sources.len {
        let start = ctx.declarations.len;
        parse(file as SourceId);
        let limit = ctx.declarations.len;
        // The root's packages are declared before any import is resolved.
        if file == 0 {
            for i in start..limit {
                let n = ctx.declarations[i];
                if ctx.nodes[n].tag == N_IMPORT && ctx.nodes[n].flags & IMPORT_SOURCED != 0 { declare_package(n); }
            }
        }
        for i in start..limit {
            let n = ctx.declarations[i];
            if ctx.nodes[n].tag == N_IMPORT { let to = import_file(n, stdlib_path); ctx.imports.push(Import { from: file as SourceId, to: to }); }
        }
        file++;
    }
}
