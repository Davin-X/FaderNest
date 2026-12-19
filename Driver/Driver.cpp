#include <aspl/Driver.hpp>
#include <CoreAudio/AudioServerPlugIn.h>
#include <atomic>
#include <cstring>

// Physical format is libASPL's interleaved stereo S16. Tag frames with
// their sample time so a gap never replays stale audio.
class Loopback final : public aspl::IORequestHandler {
    static constexpr unsigned capacity = 32768, delay = 4096;
    std::atomic<uint64_t> ring[capacity]{};
public:
    void OnWriteMixedOutput(const std::shared_ptr<aspl::Stream>&, Float64,
                            Float64 time, const void* data, UInt32 bytes) override {
        auto samples = static_cast<const unsigned char*>(data);
        for (unsigned i = 0; i < bytes / 4; ++i) {
            uint32_t sample, t = uint32_t(int64_t(time) + i);
            memcpy(&sample, samples + 4*i, 4);
            ring[t % capacity].store((uint64_t(t)<<32) | sample, std::memory_order_relaxed);
        }
    }
    void OnReadClientInput(const std::shared_ptr<aspl::Client>&,
                           const std::shared_ptr<aspl::Stream>&, Float64,
                           Float64 time, void* data, UInt32 bytes) override {
        auto samples = static_cast<unsigned char*>(data);
        for (unsigned i = 0; i < bytes / 4; ++i) {
            uint32_t t = uint32_t(int64_t(time) + i - delay);
            auto word = ring[t % capacity].load(std::memory_order_relaxed);
            uint32_t sample = (word >> 32) == t ? uint32_t(word) : 0;
            memcpy(samples + 4*i, &sample, 4);
        }
    }
};

extern "C" void* FaderNestFactory(CFAllocatorRef, CFUUIDRef type) {
    if (!CFEqual(type, kAudioServerPlugInTypeUUID)) return nullptr;
    static auto driver = [] {
        auto context = std::make_shared<aspl::Context>();
        aspl::DeviceParameters p;
        p.Name = "FaderNest HDMI";
        p.DeviceUID = "com.fadernest.hdmi";
        p.ModelUID = "com.fadernest.stereo";
        p.ChannelCount = 2;
        p.SampleRate = 48000;
        auto device = std::make_shared<aspl::Device>(context, p);
        device->AddStreamWithControlsAsync(aspl::Direction::Output);
        device->AddStreamAsync(aspl::Direction::Input);
        device->SetIOHandler(std::make_shared<Loopback>());
        auto plugin = std::make_shared<aspl::Plugin>(context);
        plugin->AddDevice(device);
        return std::make_shared<aspl::Driver>(context, plugin);
    }();
    return driver->GetReference();
}
