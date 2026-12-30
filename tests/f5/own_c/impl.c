/* F5: own_c.goose's C, compiled apart with the sidecar's define; it
   compiles the header's own_twice once more for goose run's library. */
#include <stdint.h>
typedef int64_t gs_i64;
typedef struct { const uint8_t *data; int64_t len; } own_bytes;
int32_t own_sum(int32_t a, int32_t b) { return (a + b) * OWN_SCALE; }
uint8_t own_first(own_bytes s) { return s.len ? s.data[0] : 0; }
#define OWN_EXTERNAL 1
#include "own_c.h"
