/* Register-pressure probe: 40 live accumulators force eviction decisions on AArch64 and x86_64. */
int f(int *a, int n)
{
	int s0 = 0, s1 = 0, s2 = 0, s3 = 0, s4 = 0, s5 = 0, s6 = 0, s7 = 0, s8 = 0, s9 = 0, s10 = 0, s11 = 0, s12 = 0, s13 = 0, s14 = 0, s15 = 0, s16 = 0, s17 = 0, s18 = 0, s19 = 0, s20 = 0, s21 = 0, s22 = 0, s23 = 0, s24 = 0, s25 = 0, s26 = 0, s27 = 0, s28 = 0, s29 = 0, s30 = 0, s31 = 0, s32 = 0, s33 = 0, s34 = 0, s35 = 0, s36 = 0, s37 = 0, s38 = 0, s39 = 0;

	for (int i = 0; i < n; i++) {
		s0 += a[i + 0] * s7;
		s1 ^= a[i + 1] * s8;
		s2 -= a[i + 2] * s9;
		s3 += a[i + 3] * s10;
		s4 ^= a[i + 4] * s11;
		s5 -= a[i + 5] * s12;
		s6 += a[i + 6] * s13;
		s7 ^= a[i + 7] * s14;
		s8 -= a[i + 8] * s15;
		s9 += a[i + 9] * s16;
		s10 ^= a[i + 10] * s17;
		s11 -= a[i + 11] * s18;
		s12 += a[i + 12] * s19;
		s13 ^= a[i + 13] * s20;
		s14 -= a[i + 14] * s21;
		s15 += a[i + 15] * s22;
		s16 ^= a[i + 16] * s23;
		s17 -= a[i + 17] * s24;
		s18 += a[i + 18] * s25;
		s19 ^= a[i + 19] * s26;
		s20 -= a[i + 20] * s27;
		s21 += a[i + 21] * s28;
		s22 ^= a[i + 22] * s29;
		s23 -= a[i + 23] * s30;
		s24 += a[i + 24] * s31;
		s25 ^= a[i + 25] * s32;
		s26 -= a[i + 26] * s33;
		s27 += a[i + 27] * s34;
		s28 ^= a[i + 28] * s35;
		s29 -= a[i + 29] * s36;
		s30 += a[i + 30] * s37;
		s31 ^= a[i + 31] * s38;
		s32 -= a[i + 32] * s39;
		s33 += a[i + 33] * s0;
		s34 ^= a[i + 34] * s1;
		s35 -= a[i + 35] * s2;
		s36 += a[i + 36] * s3;
		s37 ^= a[i + 37] * s4;
		s38 -= a[i + 38] * s5;
		s39 += a[i + 39] * s6;
	}
	return s0 + s1 + s2 + s3 + s4 + s5 + s6 + s7 + s8 + s9 + s10 + s11 + s12 + s13 + s14 + s15 + s16 + s17 + s18 + s19 + s20 + s21 + s22 + s23 + s24 + s25 + s26 + s27 + s28 + s29 + s30 + s31 + s32 + s33 + s34 + s35 + s36 + s37 + s38 + s39;
}

static int g(int x)
{
	return x * 7 + 1;
}

int h(int x)
{
	return g(x) + g(x + 1);
}
