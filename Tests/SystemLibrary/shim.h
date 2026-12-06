#ifndef SYSTEM_LIBRARY_SHIM_H
#define SYSTEM_LIBRARY_SHIM_H

#include <stdint.h>

typedef struct {
  int32_t major;
  int32_t minor;
} tsl_version;

static inline int32_t tsl_version_number(tsl_version version) {
  return version.major * 100 + version.minor;
}

#endif
