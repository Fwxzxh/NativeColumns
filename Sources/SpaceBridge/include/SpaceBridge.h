#include <stdbool.h>
#include <stdint.h>

bool NCMoveSupported(void);
bool NCRequestMove(uint32_t windowID, uint64_t destination);
