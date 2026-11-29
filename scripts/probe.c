/* Header-free register-pressure probe (SHA-256 compression) for the MLGO checks. */
typedef unsigned int u32;
typedef unsigned long long u64;

static const u32 K[64] = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
};

#define ROR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
#define S0(x) (ROR(x, 2) ^ ROR(x, 13) ^ ROR(x, 22))
#define S1(x) (ROR(x, 6) ^ ROR(x, 11) ^ ROR(x, 25))
#define s0(x) (ROR(x, 7) ^ ROR(x, 18) ^ ((x) >> 3))
#define s1(x) (ROR(x, 17) ^ ROR(x, 19) ^ ((x) >> 10))
#define ROUND(a, b, c, d, e, f, g, h, i)                                     \
	do {                                                                 \
		u32 t1 = h + S1(e) + ((e & f) ^ (~e & g)) + K[i] + w[i];     \
		u32 t2 = S0(a) + ((a & b) ^ (a & c) ^ (b & c));              \
		d += t1;                                                     \
		h = t1 + t2;                                                 \
	} while (0)

void sha256_blocks(u32 st[8], const unsigned char *p, u64 blocks)
{
	while (blocks--) {
		u32 w[64], a = st[0], b = st[1], c = st[2], d = st[3];
		u32 e = st[4], f = st[5], g = st[6], h = st[7];
		int i;

		for (i = 0; i < 16; i++, p += 4)
			w[i] = (u32)p[0] << 24 | (u32)p[1] << 16 | (u32)p[2] << 8 | p[3];
		for (; i < 64; i++)
			w[i] = s1(w[i - 2]) + w[i - 7] + s0(w[i - 15]) + w[i - 16];
		for (i = 0; i < 64; i += 8) {
			ROUND(a, b, c, d, e, f, g, h, i);
			ROUND(h, a, b, c, d, e, f, g, i + 1);
			ROUND(g, h, a, b, c, d, e, f, i + 2);
			ROUND(f, g, h, a, b, c, d, e, i + 3);
			ROUND(e, f, g, h, a, b, c, d, i + 4);
			ROUND(d, e, f, g, h, a, b, c, i + 5);
			ROUND(c, d, e, f, g, h, a, b, i + 6);
			ROUND(b, c, d, e, f, g, h, a, i + 7);
		}
		st[0] += a; st[1] += b; st[2] += c; st[3] += d;
		st[4] += e; st[5] += f; st[6] += g; st[7] += h;
	}
}

static u64 mix(u64 x, u64 k) { return (x ^ (x >> 31)) * k + (k << 7); }

u64 multi(const u64 *v, int n, u64 seed)
{
	u64 a = seed, b = ~seed, c = seed * 3, d = seed ^ 0x9e3779b97f4a7c15ull;
	u64 e = a + b, f = c - d, g = a ^ d, h = b * 5;
	for (int i = 0; i + 8 <= n; i += 8) {
		a = mix(a + v[i], h); b = mix(b ^ v[i + 1], a); c = mix(c - v[i + 2], b);
		d = mix(d + v[i + 3], c); e = mix(e ^ v[i + 4], d); f = mix(f + v[i + 5], e);
		g = mix(g - v[i + 6], f); h = mix(h ^ v[i + 7], g);
	}
	return a ^ b ^ c ^ d ^ e ^ f ^ g ^ h;
}

static int g(int x) { return x * 7 + 1; }
int h(int x) { return g(x) + g(x + 1); }
