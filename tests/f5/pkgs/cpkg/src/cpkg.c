/* F5: the package's C compiled apart (c_sources), with the sidecar's
   include directory, define and flag. It sees none of the generated types,
   so it spells their layouts itself, in goose's names (spec 7.10, C.2), as
   goose-crypto's bignum/src/cpu.c does, and compiles the header's
   functions once more as external ones for goose run's library: its
   symbol table names every extern fn of the package. */
#include <stdint.h>
#include <string.h>
#include "cpkg_platform.h"

typedef int16_t gs_i16;
typedef int32_t gs_i32;
typedef int64_t gs_i64;
typedef uint32_t gs_u32;
typedef uint64_t gs_u64;
typedef float gs_f32;
typedef double gs_f64;
typedef gs_f32 *r_f32;
#pragma pack(push, 1)
typedef struct { uint8_t *data; int64_t len; } sl_u8;
typedef struct { gs_u32 *data; int64_t len; } sl_u32;
typedef struct { uint32_t lo_g; uint32_t hi_g; } cpkg_Pair_g4;
typedef struct { cpkg_Pair_g4 *data; int64_t len; } sl_cpkg_Pair_g4;
typedef struct { uint32_t e[4]; } a4_u32;
typedef struct { uint64_t e[2]; } a2_u64;
typedef struct { uint8_t len; uint8_t e[8]; } l8_u8;
typedef struct { uint8_t tag_g; cpkg_Pair_g4 p_g; a2_u64 w_g; double f_g; } cpkg_Wide_g4;
#pragma pack(pop)

#define CPKG_EXTERNAL 1
#include "cpkg_inline.h"
#if defined(_WIN32)
#include "cpkg_windows.h"
#elif defined(__APPLE__)
#include "cpkg_macos.h"
#else
#include "cpkg_linux.h"
#endif

int32_t cpkg_scaled(int32_t x) { return x * CPKG_SCALE + CPKG_BIAS; }

int64_t cpkg_count(sl_u8 s, uint8_t c) {
    int64_t n = 0;
    for (int64_t i = 0; i < s.len; i++) n += s.data[i] == c;
    return n;
}

cpkg_Pair_g4 cpkg_make_pair(uint32_t lo, uint32_t hi) { cpkg_Pair_g4 p; p.lo_g = lo; p.hi_g = hi; return p; }

double cpkg_mix(float a, double b, uint8_t flag) { return flag ? a * b : a + b; }

uint8_t cpkg_fill(sl_u8 out, uint8_t v) {
    if (out.len == 0) return 0;
    memset(out.data, v, (size_t)out.len);
    return 1;
}
