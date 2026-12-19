#include "../Driver/FrameRing.hpp"
#include <cassert>
#include <cstdio>

int main() {
    FrameRing ring;
    uint32_t input[] = {0x11223344, 0xabcdef01};
    uint32_t out[3] = {1, 1, 1};
    ring.read(0, out, sizeof out);
    assert(!out[0] && !out[1] && !out[2]);
    ring.write(32767, input, sizeof input);
    ring.read(32767 + 4096, out, sizeof out);
    assert(out[0] == input[0] && out[1] == input[1] && !out[2]);
    ring.read(32767 + 4096 + 32768, out, sizeof out);
    assert(!out[0] && !out[1]);
    ring.read(32767 + 4096 + (1LL << 32), out, sizeof out);
    assert(!out[0]);
    ring.write(0, input, 7);
    memset(out, 0xff, sizeof out);
    ring.read(4096, out, 7);
    assert(out[0] == input[0] && out[1] == 0xff000000);
    puts("Frame ring checks passed");
}
