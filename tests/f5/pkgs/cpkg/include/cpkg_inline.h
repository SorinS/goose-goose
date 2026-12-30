/* F5: written against goose's generated types (goose's docs/packages.md,
   "Using Goose types in a C header"): gs_u64, the struct cpkg_Pair_g4
   (cpkg::Pair, fields lo_g and hi_g), the slices sl_cpkg_Pair_g4 and
   sl_u32, the array a4_u32 (elements e), the limited array l8_u8 (len,
   then e), and r_f32, which only an extern no call reaches names (its
   types are in the C all the same, spec 7.10). Included after the
   types, before the extern prototypes, its
   functions static in the program's C. As goose-crypto's cpu.h: under
   TinyCC (goose run) it defines nothing, and src/cpkg.c compiles it once
   more with external functions for the JIT's library. */
#ifndef CPKG_INLINE_H
#define CPKG_INLINE_H
#if defined(CPKG_EXTERNAL) || !defined(__TINYC__)
#ifdef CPKG_EXTERNAL
#define CPKG_STATIC
#else
#define CPKG_STATIC static inline
#endif

CPKG_STATIC gs_u64 cpkg_add3(gs_u64 a, gs_u64 b, gs_u64 c) { return a + b + c; }

CPKG_STATIC void cpkg_swap(cpkg_Pair_g4 *p) {
    uint32_t t = p->lo_g;
    p->lo_g = p->hi_g;
    p->hi_g = t;
}

CPKG_STATIC gs_u64 cpkg_sum_pairs(sl_cpkg_Pair_g4 ps) {
    gs_u64 s = 0;
    for (int64_t i = 0; i < ps.len; i++) s += (gs_u64)ps.data[i].lo_g * 1000 + ps.data[i].hi_g;
    return s;
}

CPKG_STATIC void cpkg_bump_all(sl_u32 xs, gs_u32 by) {
    for (int64_t i = 0; i < xs.len; i++) xs.data[i] += by;
}

CPKG_STATIC gs_u64 cpkg_total4(a4_u32 a) { return (gs_u64)a.e[0] + a.e[1] + a.e[2] + a.e[3]; }

CPKG_STATIC a4_u32 cpkg_reversed4(a4_u32 a) {
    a4_u32 r;
    for (int i = 0; i < 4; i++) r.e[i] = a.e[3 - i];
    return r;
}

CPKG_STATIC cpkg_Wide_g4 cpkg_widen(cpkg_Pair_g4 p, uint8_t tag) {
    cpkg_Wide_g4 w;
    w.tag_g = tag;
    w.p_g = p;
    w.w_g.e[0] = (uint64_t)p.lo_g << 32;
    w.w_g.e[1] = p.hi_g;
    w.f_g = 0.5;
    return w;
}

CPKG_STATIC gs_f64 cpkg_wide_sum(cpkg_Wide_g4 *w) {
    return (double)w->tag_g + w->p_g.lo_g + w->p_g.hi_g + (double)(w->w_g.e[0] >> 32) + w->w_g.e[1] + w->f_g;
}

CPKG_STATIC gs_i64 cpkg_short_len(l8_u8 *s) { return s->len * 10 + (s->len ? s->e[0] : 0); }

CPKG_STATIC gs_i32 cpkg_negate(gs_i16 x, gs_i32 y) { return -(gs_i32)x - y; }

CPKG_STATIC gs_f32 cpkg_unused_scale(r_f32 v) { return *v * 2; }

#endif
#endif
