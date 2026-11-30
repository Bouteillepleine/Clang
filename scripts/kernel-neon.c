/* arch/arm64/include/asm/neon-intrinsics.h: the kernel's 64-bit types are long long. */
#undef __INT64_TYPE__
#define __INT64_TYPE__ long long
#undef __UINT64_TYPE__
#define __UINT64_TYPE__ unsigned long long
#include <arm_neon.h>

uint64x2_t xor2(uint64x2_t a, uint64x2_t b)
{
	return veorq_u64(a, b);
}
