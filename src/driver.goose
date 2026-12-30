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
fn load_file(path: const u8[:]) -> SourceId { return load_in(path, program_package(path)); }
// A file, read once whatever path reaches it; the package of its first.
fn load_in(path: const u8[:], package: PackageId) -> SourceId {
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
// The program's package, its root file's directory, which the first file
// loaded makes; its source is that file.
fn program_package(path: const u8[:]) -> PackageId {
    for p, i in ctx.packages { if p.kind == PACKAGE_PROGRAM { return i as PackageId; } }
    ctx.packages.push(Package { name: "", root: as_directory(directory(path)), kind: PACKAGE_PROGRAM, source: own_text(path) });
    return (ctx.packages.len - 1) as PackageId;
}
// The standard library: GOOSE_STDLIB where it is set, as for goose, else
// the directory given.
fn standard_package(fallback: const u8[:]) -> PackageId {
    for p, i in ctx.packages { if p.kind == PACKAGE_STD { return i as PackageId; } }
    var variable: u8[>..] = [];
    let set = environment_variable("GOOSE_STDLIB", variable) && variable.len > 0;
    let root = if set { own_text(variable) } else { fallback };
    ctx.packages.push(Package { name: "std", root: as_directory(root), kind: PACKAGE_STD, source: if set { "GOOSE_STDLIB" } else { "" } });
    return (ctx.packages.len - 1) as PackageId;
}
fn is_declared(name: const u8[:]) -> bool {
    for p in ctx.packages { if p.kind == PACKAGE_DECLARED && p.name == name { return true; } }
    return false;
}
// The declared package of a name is_declared says there is.
fn declared_package(name: const u8[:]) -> PackageId {
    for p, i in ctx.packages { if p.kind == PACKAGE_DECLARED && p.name == name { return i as PackageId; } }
    return standard_package("stdlib");
}
// Path sources as goose reads them (packages.h IsPathSource): `.`, `..`,
// `./` and `../` with either separator, and absolute paths.
fn is_absolute_source(source: const u8[:]) -> bool {
    if source.len > 0 && (source[0] == '/' || source[0] == '\\') { return true; }
    return source.len > 1 && source[1] == ':';
}
fn is_path_source(source: const u8[:]) -> bool {
    if source == "." || source == ".." { return true; }
    if source.len >= 2 && source[0] == '.' && (source[1] == '/' || source[1] == '\\') { return true; }
    if source.len >= 3 && source[0] == '.' && source[1] == '.' && (source[2] == '/' || source[2] == '\\') { return true; }
    return is_absolute_source(source);
}
// Ported from hiss 6077184 (frontend/imports.goose: parse_git_source,
// compute_git_cache_key, locate_git_cached_pkg; Apache-2.0), with goose's
// own key (packages.h GitCacheKey): its ref escaping, which hiss's older
// scheme lacks, and GOOSE_HOME alone, as goose. A git source,
// `host/owner/repo@ref`, `owner/repo@ref` for GitHub, or a URL and `@ref`,
// is the directory goose fetches it into, GOOSE_HOME/pkg/<key>/<ref>;
// goose-goose fetches nothing, so `goose fetch` must have. A cache an older
// goose filled (v2026.6, whose scheme hiss keeps) names a ref as written,
// its separators made `_`: that directory serves where the other has no
// entry module.
fn hex_digit_of(v: u64) -> u8 { return if v < 10 { ('0' + v) as u8 } else { ('a' + v - 10) as u8 }; }
fn git_cache_root(source: const u8[:], token: TokenId, name: const u8[:]) -> const u8[:] {
    var at = -1;
    for c, i in source { if c == '@' { at = i; } }
    var after_colon = false;
    for c, i in source { if i > at && c == ':' { after_colon = true; } }
    if at <= 0 || after_colon { error_at(token, str("the git source ", source, " needs a ref: host/owner/repo@tag, @branch or @commit")); }
    var repo: u8[>..] = [];
    var reference: u8[>..] = [];
    for c, i in source { if i < at { repo.push(c); } else if i > at { reference.push(c); } }
    var url: u8[>..] = [];
    var scheme = false;
    var at_sign = false;
    var slashes = 0;
    for c, i in repo {
        if c == '@' { at_sign = true; }
        if c == '/' { slashes++; }
        if c == ':' && i + 2 < repo.len && repo[i + 1] == '/' && repo[i + 2] == '/' { scheme = true; }
    }
    if scheme || at_sign { url.append(repo); }
    else if slashes == 1 { url.append("https://github.com/"); url.append(repo); }
    else if slashes >= 2 { url.append("https://"); url.append(repo); }
    else { error_at(token, str("the git source ", source, " is not owner/repo@ref, host/owner/repo@ref or a URL")); }
    if reference.len == 0 || url.len == 0 { error_at(token, str("the git source ", source, " needs a repository and a ref")); }
    if (url.len > 0 && url[0] == '-') || (reference.len > 0 && reference[0] == '-') { error_at(token, str("the git source ", source, " has a repository or ref starting with '-', which git would take for an option")); }
    if reference.len > 0 && reference[0] == '.' { error_at(token, str("the git source ", source, " has a ref starting with '.', which no tag, branch or commit does")); }
    // The key: the URL without its scheme, trailing separators and `.git`.
    var start = 0;
    for c, i in url { if start == 0 && c == ':' && i + 2 < url.len && url[i + 1] == '/' && url[i + 2] == '/' { start = i + 3; } }
    var key: u8[>..] = [];
    for c, i in url { if i >= start { key.push(c); } }
    while key.len > 0 && key[key.len - 1] == '/' { key.pop(); }
    if key.len > 4 && key[key.len - 4] == '.' && key[key.len - 3] == 'g' && key[key.len - 2] == 'i' && key[key.len - 1] == 't' { key.resize(key.len - 4); }
    var safe = true;
    var key_slashes = 0;
    for c in key {
        if c == '/' { key_slashes++; }
        else if !(alpha(c) || digit(c) || c == '.' || c == '-') { safe = false; }
    }
    let components = str("/", key, "/");
    for c, i in components {
        if c == '/' && i + 2 < components.len && components[i + 1] == '.' && components[i + 2] == '/' { safe = false; }
        if c == '/' && i + 3 < components.len && components[i + 1] == '.' && components[i + 2] == '.' && components[i + 3] == '/' { safe = false; }
    }
    if !safe || key_slashes != 2 || (key.len > 0 && key[0] == '/') {
        // The repository's name and a hash of the URL, for any other URL.
        var last = 0;
        for c, i in key { if c == '/' { last = i + 1; } }
        var named: u8[>..] = [];
        for c, i in key { if i >= last { named.push(if alpha(c) || digit(c) || c == '.' || c == '-' { c } else { '_' }); } }
        if named.len == 0 { named.append("repo"); }
        var h: u64 = 14695981039346656037;
        for c in url { h = (h ^ c) * 1099511628211; }
        named.push('-');
        for k in 8 { named.push(hex_digit_of((h >> (60 - 4 * k)) & 15)); }
        key.clear(); key.append(named);
    }
    // A commit by its first twelve digits; any other ref with its
    // separators, underscores, capitals and reserved suffixes escaped.
    var commit = reference.len >= 7 && reference.len <= 40;
    for c in reference { if hex_digit(c) < 0 { commit = false; } }
    key.push('/');
    var older: u8[>..] = [];
    older.append(key);
    for c, i in reference { if !commit || i < 12 { older.push(if c != '/' && c != '\\' { c } else { '_' }); } }
    for c, i in reference {
        if commit { if i < 12 { key.push(c); } }
        else {
            let tail = reference[i..];
            let reserved = tail == ".tmp" || tail == ".lock";
            if (c >= 'a' && c <= 'z') || digit(c) || c == '-' || (c == '.' && i + 1 < reference.len && !reserved) { key.push(c); }
            else { key.push('~'); key.push(hex_digit_of(c >> 4)); key.push(hex_digit_of(c & 15)); }
        }
    }
    var home: u8[>..] = [];
    if !(environment_variable("GOOSE_HOME", home) && home.len > 0) {
        home.clear();
        if !(environment_variable("HOME", home) && home.len > 0) { home.clear(); if !(environment_variable("USERPROFILE", home) && home.len > 0) { home.clear(); home.push('.'); } }
        home.append("/.goose");
    }
    for c, i in home { if c == '\\' { home[i] = '/'; } }
    while home.len > 1 && home[home.len - 1] == '/' { home.pop(); }
    let current = as_directory(str(home, "/pkg/", key));
    let earlier = as_directory(str(home, "/pkg/", older));
    if !file_exists(str(current, name, ".goose")) && file_exists(str(earlier, name, ".goose")) { return earlier; }
    return current;
}
// The directory a package source names, relative to the file that names it.
fn package_root(n: NodeId) -> const u8[:] {
    let x = ctx.nodes[n];
    let token = the_token(x.foreign_name);
    let source = ctx.tokens[token].text;
    if source.len == 0 { error_at(token, "a package source is a path or a git repository"); }
    if !is_path_source(source) { return git_cache_root(source, token, ctx.tokens[ctx.nodes[the_node(first_child(n))].token].text); }
    if is_absolute_source(source) { return as_directory(source); }
    return as_directory(str(directory(ctx.sources[ctx.tokens[x.token].file].path), source));
}
// `import name from "source";` in the root declares the package; elsewhere
// it is a requirement, which the root must have declared from that source.
fn declare_package(n: NodeId) -> PackageId {
    let x = ctx.nodes[n];
    let name = ctx.tokens[ctx.nodes[the_node(first_child(n))].token].text;
    let root = package_root(n);
    let source = ctx.tokens[the_token(x.foreign_name)].text;
    let program = program_package("");
    if ctx.tokens[x.token].file == 0 {
        if is_declared(name) {
            let declared = declared_package(name);
            if ctx.packages[declared].root != root { error_at(x.token, str("the package ", name, " is declared twice, from ", ctx.packages[declared].source, " and from ", source)); }
            return declared;
        }
        for p in ctx.packages { if p.kind == PACKAGE_DECLARED && p.root == root { error_at(x.token, str("the packages ", p.name, " and ", name, " are declared from the same directory")); } }
        ctx.packages.push(Package { name: name, root: root, kind: PACKAGE_DECLARED, source: source });
        return (ctx.packages.len - 1) as PackageId;
    }
    if !is_declared(name) {
        let suggested = if is_path_source(source) { relative_path(root, ctx.packages[program].root) } else { source };
        error_at(x.token, str("this file needs the package ", name, ": add `import ", name, " from \"", suggested, "\";` to ", ctx.packages[program].source, " (packages are declared by the root file only)"));
    }
    let declared = declared_package(name);
    if ctx.packages[declared].root != root { error_at(x.token, str("this file needs the package ", name, " from ", source, ", which the root declares from ", ctx.packages[declared].source)); }
    return declared;
}
// An import's module, resolved as goose resolves it (packages.md): one with
// a leading dot relative to the importing file; any other in the package
// the root declares that its first name names, if that is not the importing
// file's own (a file of that path under the importing file's package root
// is then an error), else under that root, else in the standard library.
fn import_file(n: NodeId, stdlib_path: const u8[:]) -> SourceId {
    let x = ctx.nodes[n];
    let from = ctx.tokens[x.token].file;
    let package = ctx.sources[from].package;
    if x.flags & IMPORT_SOURCED != 0 {
        let declared = declare_package(n);
        let name = ctx.packages[declared].name;
        let entry = str(ctx.packages[declared].root, name, ".goose");
        if !file_exists(entry) {
            if is_path_source(ctx.packages[declared].source) { error_at(x.token, str("the package ", name, " has no ", name, ".goose in ", ctx.packages[declared].root)); }
            error_at(x.token, str("the package ", name, " (", ctx.packages[declared].source, ") is not in goose's cache at ", ctx.packages[declared].root, ": goose-goose fetches nothing, and `goose fetch` fetches it"));
        }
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
    let first = ctx.tokens[ctx.nodes[the_node(first_child(n))].token].text;
    // A package's own name, from inside it, is its own file.
    if is_declared(first) && declared_package(first) != package {
        let declared = declared_package(first);
        if file_exists(own) { error_at(x.token, str(relative, " is both a file of this package (", own, ") and the declared package ", first, "'s module")); }
        let module = if rest.len == 0 { str(ctx.packages[declared].root, first, ".goose") } else { str(ctx.packages[declared].root, rest, ".goose") };
        if file_exists(module) { return load_in(module, declared); }
        error_at(x.token, str("cannot find import ", relative, ": the package ", first, " has no ", if rest.len == 0 { str(first, ".goose") } else { str(rest, ".goose") }));
    }
    if file_exists(own) { return load_in(own, package); }
    let standard = standard_package(stdlib_path);
    let library = str(ctx.packages[standard].root, relative);
    if file_exists(library) { return load_in(library, standard); }
    if ctx.packages[standard].source.len == 0 { error_at(x.token, str("cannot find import ", relative, " (set GOOSE_STDLIB to goose's standard library)")); }
    error_at(x.token, str("cannot find import ", relative));
    return from;
}
fn load_program(path: const u8[:], stdlib_path: const u8[:]) {
    load_file(path);
    standard_package(stdlib_path);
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
    // The sidecars of the program and of the packages it declares
    // (boundary.goose).
    read_sidecars();
}
