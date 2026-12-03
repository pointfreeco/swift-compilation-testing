#ifndef CUSTOM_MODULE_MAP_LIBRARY_POINT_H
#define CUSTOM_MODULE_MAP_LIBRARY_POINT_H

#include <stdint.h>

typedef struct {
  int32_t x;
  int32_t y;
} tcm_point;

int32_t tcm_manhattan_length(tcm_point point);

#endif
