/* F5: c_headers_macos, included on macos alone (src/cpkg.c includes it on
   macos too, for goose run's library). */
#include "cpkg_platform.h"
#if defined(CPKG_EXTERNAL) || !defined(__TINYC__)
#ifndef CPKG_STATIC
#define CPKG_STATIC static inline
#endif
CPKG_STATIC uint8_t cpkg_platform(void) { return CPKG_PLATFORM_MACOS; }
#endif
