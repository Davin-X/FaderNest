#include <aspl/Driver.hpp>
#include <CoreAudio/AudioServerPlugIn.h>
#include "FrameRing.hpp"

class Loopback final : public aspl::IORequestHandler {
    FrameRing ring;
public:
    void OnWriteMixedOutput(const std::shared_ptr<aspl::Stream>&, Float64,
                            Float64 time, const void* data, UInt32 bytes) override {
        ring.write(int64_t(time), data, bytes);
    }
    void OnReadClientInput(const std::shared_ptr<aspl::Client>&,
                           const std::shared_ptr<aspl::Stream>&, Float64,
                           Float64 time, void* data, UInt32 bytes) override {
        ring.read(int64_t(time), data, bytes);
    }
};

extern "C" void* FaderNestFactory(CFAllocatorRef, CFUUIDRef type) {
    if (!type || !CFEqual(type, kAudioServerPlugInTypeUUID)) return nullptr;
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
