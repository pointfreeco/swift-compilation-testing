#include "Point.h"

int32_t tcm_manhattan_length(tcm_point point) {
  int32_t x = point.x < 0 ? -point.x : point.x;
  int32_t y = point.y < 0 ? -point.y : point.y;
  return x + y;
}
