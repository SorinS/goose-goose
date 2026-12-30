/* F5: own_c.goose's header, in its C: own_twice in goose's names, static
   there; under TinyCC (goose run) nothing, and own_c/impl.c has it. */
#if defined(OWN_EXTERNAL) || !defined(__TINYC__)
#ifndef OWN_EXTERNAL
static inline
#endif
gs_i64 own_twice(gs_i64 x) { return 2 * x; }
#endif
