#ifndef C_LIBRARY_H
#define C_LIBRARY_H

#include <stdint.h>

typedef struct {
  int32_t width;
  int32_t height;
} tcl_size;

int32_t tcl_area(tcl_size size);

#endif
