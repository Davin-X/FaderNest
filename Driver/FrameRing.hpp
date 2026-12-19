#pragma once
#include <atomic>
#include <cstdint>
#include <cstring>

// Physical format is libASPL's interleaved stereo S16. Tag frames with
// their sample time so a gap never replays stale audio.
class FrameRing final {
    static constexpr unsigned capacity = 32768, delay = 4096;
    std::atomic<uint64_t> ring[capacity]{};
public:
    void write(int64_t time, const void* data, uint32_t bytes) {
        auto samples = static_cast<const unsigned char*>(data);
        for (unsigned i = 0; i < bytes / 4; ++i) {
            uint32_t sample;
            uint64_t t = uint64_t(time) + i;
            memcpy(&sample, samples + 4*i, 4);
            ring[t % capacity].store(((t / capacity) << 32) | sample, std::memory_order_relaxed);
        }
    }
    void read(int64_t time, void* data, uint32_t bytes) const {
        auto samples = static_cast<unsigned char*>(data);
        for (unsigned i = 0; i < bytes / 4; ++i) {
            uint64_t t = uint64_t(time) + i - delay;
            auto word = ring[t % capacity].load(std::memory_order_relaxed);
            uint32_t sample = uint32_t(word >> 32) == uint32_t(t / capacity) ? uint32_t(word) : 0;
            memcpy(samples + 4*i, &sample, 4);
        }
        if (bytes % 4) memset(samples + bytes - bytes % 4, 0, bytes % 4);
    }
};
