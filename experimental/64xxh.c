#include <stdio.h>

typedef unsigned long long u64;
typedef unsigned char u8;
typedef struct {
  u64 seed;
  u64 acc[4];
  u64 total_len;
  u8 buf[32];
} Xxh;

static const u64 PRIME64_1 =
    0x9E3779B185EBCA87ULL; // 0b1001111000110111011110011011000110000101111010111100101010000111
static const u64 PRIME64_2 =
    0xC2B2AE3D27D4EB4FULL; // 0b1100001010110010101011100011110100100111110101001110101101001111
static const u64 PRIME64_3 =
    0x165667B19E3779F9ULL; // 0b0001011001010110011001111011000110011110001101110111100111111001
static const u64 PRIME64_4 =
    0x85EBCA77C2B2AE63ULL; // 0b1000010111101011110010100111011111000010101100101010111001100011
static const u64 PRIME64_5 =
    0x27D4EB2F165667C5ULL; // 0b0010011111010100111010110010111100010110010101100110011111000101

u64 rotl(u64 x, u64 n) { return x << n | x >> (64 - n); }

Xxh newHasher(u64 seed) {
  Xxh result = {
      .seed = seed,
      .acc =
          {
              seed + PRIME64_1 + PRIME64_2,
              seed + PRIME64_2,
              seed,
              seed - PRIME64_1,
          },
      .total_len = 0,
      .buf = {0},
  };
  return result;
}

u64 xround(u64 acc, u64 lane) {
  acc = acc + lane * PRIME64_2;
  acc = rotl(acc, 31);
  acc = acc * PRIME64_1;
  return acc;
}

u64 read32LE(u8 *str, u64 pos) {
  return ((u64)str[pos]) | ((u64)str[pos + 1] << 8) |
         ((u64)str[pos + 2] << 16) | ((u64)str[pos + 3] << 24);
}
u64 read64LE(u8 *str, u64 pos) {
  return ((u64)str[pos]) | ((u64)str[pos + 1] << 8) |
         ((u64)str[pos + 2] << 16) | ((u64)str[pos + 3] << 24) |
         ((u64)str[pos + 4] << 32) | ((u64)str[pos + 5] << 40) |
         ((u64)str[pos + 6] << 48) | ((u64)str[pos + 7] << 56);
}

void processStripe(Xxh *self) {
  u64 lane1 = read64LE(self->buf, 0);
  u64 lane2 = read64LE(self->buf, 8);
  u64 lane3 = read64LE(self->buf, 16);
  u64 lane4 = read64LE(self->buf, 24);
  self->acc[0] = xround(self->acc[0], lane1);
  self->acc[1] = xround(self->acc[1], lane2);
  self->acc[2] = xround(self->acc[2], lane3);
  self->acc[3] = xround(self->acc[3], lane4);
}

u64 mergeAccumulator(u64 acc, u64 accN) {
  acc = acc ^ xround(0, accN);
  acc = acc * PRIME64_1;
  return acc + PRIME64_4;
}

u64 convergenceAccumulator(Xxh *self) {
  u64 acc = rotl(self->acc[0], 1) + rotl(self->acc[1], 7) +
            rotl(self->acc[2], 12) + rotl(self->acc[3], 18);
  acc = mergeAccumulator(acc, self->acc[0]);
  acc = mergeAccumulator(acc, self->acc[1]);
  acc = mergeAccumulator(acc, self->acc[2]);
  acc = mergeAccumulator(acc, self->acc[3]);
  return acc;
}

void update(Xxh *self, const char *data, u64 len) {
  u64 pos = 0;
  u64 buf_pos = self->total_len % 32;
  // step 2
  while (pos < len) {
    self->buf[buf_pos] = data[pos];
    buf_pos++;
    pos++;
    if (buf_pos >= 32) {
      processStripe(self);
      buf_pos = 0;
    }
  }
  self->total_len += len;
}

u64 finish(Xxh *self) {
  u64 acc;
  if (self->total_len < 32) {
    // step 1 special case
    acc = self->seed + PRIME64_5;
  } else {
    // step 3
    acc = convergenceAccumulator(self);
  }
  // step 4
  acc += self->total_len;

  // step 5
  u64 pos = 0;
  u64 remaining_len = self->total_len % 32;
  for (; remaining_len >= 8; remaining_len -= 8, pos += 8) {
    u64 lane = read64LE(self->buf, pos);
    acc = acc ^ xround(0, lane);
    acc = rotl(acc, 27) * PRIME64_1;
    acc = acc + PRIME64_4;
  }
  if (remaining_len >= 4) {
    u64 lane = read32LE(self->buf, pos);
    acc = acc ^ (lane * PRIME64_1);
    acc = rotl(acc, 23) * PRIME64_2;
    acc = acc + PRIME64_3;
    remaining_len -= 4;
    pos += 4;
  }
  for (; remaining_len >= 1; remaining_len--, pos++) {
    u64 lane = self->buf[pos];
    acc = acc ^ (lane * PRIME64_5);
    acc = rotl(acc, 11) * PRIME64_1;
  }

  // step 6
  acc = acc ^ (acc >> 33);
  acc = acc * PRIME64_2;
  acc = acc ^ (acc >> 29);
  acc = acc * PRIME64_3;
  acc = acc ^ (acc >> 32);

  return acc;
}

void toHexBE(u64 hash, char *buf) {
  for (int i = 7; i >= 0; i--) {
    buf[i] = hash % 256;
    hash = hash >> 8;
  }
}

int main() {
  {
    Xxh hasher = newHasher(0);
    printf("<empty>: %016llX\n", finish(&hasher));
  }
  {
    Xxh hasher = newHasher(0);
    update(&hasher, "hello", 5);
    printf("<hello>: %016llX\n", finish(&hasher));
  }
  {
    Xxh hasher = newHasher(0);
    update(&hasher, "hello", 5);
    update(&hasher, " world", 6);
    printf("<he wo>: %016llX\n", finish(&hasher));
  }
  {
    Xxh hasher = newHasher(0);
    update(&hasher, "hello world with a wonderful wish for the beauty any where, no one doesn't like the wonderful world", 99);
    printf("<99wod>: %016llX\n", finish(&hasher));
  }
  {
    Xxh hasher = newHasher(0);
    FILE *file = fopen("zh.bin", "rb");
    if (!file) {
      perror("无法打开文件");
      return 1;
    }
#define BUFFER_SIZE 256
    char buffer[BUFFER_SIZE] = {};
    size_t bytesRead;
    while ((bytesRead = fread(buffer, 1, BUFFER_SIZE, file))) {
      update(&hasher, buffer, bytesRead);
    }
    fclose(file);
    printf("<file>: %016llX\n", finish(&hasher));
  }
  return 0;
}
