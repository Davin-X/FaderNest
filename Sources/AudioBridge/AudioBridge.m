#import <Foundation/Foundation.h>
#import <unistd.h>
#include "AudioBridge.h"
#include <string.h>
#include <stdatomic.h>
#include <mach/mach_time.h>

static AudioDeviceID physical, loop, aggregate;
static AudioDeviceIOProcID proc;
// PlaybackBridge owns lifecycle state. Only the callback timestamp crosses threads.
static _Atomic uint64_t lastRender;
static bool stereo48(AudioDeviceID id);
static AudioObjectPropertyAddress outputAddress = {
    kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, 0
};

AudioDeviceID FNDefault(void) {
    AudioDeviceID id = 0;
    UInt32 size = sizeof id;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &outputAddress, 0, NULL, &size, &id);
    return id;
}

AudioDeviceID FNVirtual(void) {
    CFStringRef uid = CFSTR("com.fadernest.hdmi");
    AudioDeviceID id = 0;
    UInt32 size = sizeof id;
    AudioObjectPropertyAddress a = {kAudioHardwarePropertyTranslateUIDToDevice,
        kAudioObjectPropertyScopeGlobal, 0};
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, sizeof uid, &uid, &size, &id);
    return id;
}

static OSStatus route(AudioDeviceID id) {
    return AudioObjectSetPropertyData(kAudioObjectSystemObject, &outputAddress,
        0, NULL, sizeof id, &id);
}

// HDMI is the first subdevice. Its only stream is stereo output.
// The virtual device supplies the only input. Never copy to its output.
static OSStatus render(AudioDeviceID device, const AudioTimeStamp *now,
    const AudioBufferList *in, const AudioTimeStamp *it, AudioBufferList *out,
    const AudioTimeStamp *ot, void *context) {
    for (UInt32 i=0; i<out->mNumberBuffers; i++) {
        AudioBuffer b = out->mBuffers[i];
        if (b.mData) memset(b.mData, 0, b.mDataByteSize);
    }
    if (in->mNumberBuffers != 1 || out->mNumberBuffers < 2) return noErr;
    AudioBuffer a = in->mBuffers[0], b = out->mBuffers[0];
    if (a.mNumberChannels == 2 && b.mNumberChannels == 2 && a.mData && b.mData &&
        a.mDataByteSize == b.mDataByteSize && b.mDataByteSize) {
        memcpy(b.mData, a.mData, b.mDataByteSize);
        atomic_store_explicit(&lastRender, mach_absolute_time(), memory_order_relaxed);
    }
    return noErr;
}

bool FNAlive(AudioDeviceID device) {
    if (!device) return false;
    AudioObjectPropertyAddress alive = { kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal, 0 };
    UInt32 running = 0, size = sizeof running;
    return !AudioObjectGetPropertyData(device, &alive, 0, NULL, &size, &running) && running;
}

bool FNHealthy(void) {
    uint64_t last = atomic_load_explicit(&lastRender, memory_order_relaxed);
    if (!aggregate || !last || !stereo48(physical) || !FNAlive(physical)) return false;
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    return (double)(mach_absolute_time() - last) * scale.numer / scale.denom < 2000000000.0;
}

static bool teardownAggregate(AudioDeviceID destination) {
    bool restored = true;
    // A previous watchdog teardown can leave the virtual route selected
    // without a live aggregate. Explicit quit still needs to restore output.
    AudioDeviceID virtualDevice = loop ? loop : FNVirtual();
    AudioDeviceID current = FNDefault();
    // Preserve any independent route selected by macOS or the user.
    bool disconnected = current == physical && destination != physical && !FNAlive(physical);
    if (destination && ((!current && physical) || (virtualDevice && current == virtualDevice) || disconnected)) {
        route(destination);
        for (int i = 0; i < 25 && FNDefault() == current; ++i) usleep(10000);
        AudioDeviceID selected = FNDefault();
        restored = selected && selected != virtualDevice;
    }
    if (proc) {
        AudioDeviceStop(aggregate, proc);
        AudioDeviceDestroyIOProcID(aggregate, proc);
        proc = NULL;
    }
    if (aggregate) AudioHardwareDestroyAggregateDevice(aggregate);
    aggregate = physical = loop = 0;
    atomic_store(&lastRender, 0);
    return restored;
}

bool FNStop(AudioDeviceID destination) {
    return teardownAggregate(destination);
}

static bool stereo48(AudioDeviceID id) {
    AudioObjectPropertyAddress addr = {kAudioDevicePropertyStreamFormat,
        kAudioObjectPropertyScopeOutput, 0};
    AudioStreamBasicDescription fmt = {0};
    UInt32 n = sizeof fmt;
    if (AudioObjectGetPropertyData(id,&addr,0,NULL,&n,&fmt) ||
        fmt.mSampleRate != 48000 || fmt.mChannelsPerFrame != 2 ||
        fmt.mFormatID != kAudioFormatLinearPCM || !(fmt.mFormatFlags & kAudioFormatFlagIsFloat)
        || fmt.mBytesPerFrame != 8) return false;
    addr.mSelector = kAudioDevicePropertyStreams;
    if (AudioObjectGetPropertyDataSize(id, &addr, 0, NULL, &n) != noErr ||
        n != sizeof(AudioStreamID)) return false;
    addr.mScope = kAudioObjectPropertyScopeInput;
    return !AudioObjectGetPropertyDataSize(id,&addr,0,NULL,&n) && !n;
}

bool FNCompatible(AudioDeviceID device) {
    if (!device || device == FNVirtual()) return false;
    AudioObjectPropertyAddress a = {kAudioDevicePropertyTransportType,
        kAudioObjectPropertyScopeGlobal, 0};
    UInt32 type = 0, size = sizeof type;
    if (AudioObjectGetPropertyData(device, &a, 0, NULL, &size, &type)) return false;
    return (type == kAudioDeviceTransportTypeHDMI || type == kAudioDeviceTransportTypeDisplayPort)
        && stereo48(device);
}

OSStatus FNStart(AudioDeviceID output, AudioDeviceID expectedDefault) {
    loop = FNVirtual();
    AudioDeviceID current = FNDefault();
    bool alreadyVirtual = loop && current == loop;
    if (current != expectedDefault || aggregate || !output || (!alreadyVirtual && output != current)) return -1;
    if (!loop || output == loop) return -2;
    if (!FNCompatible(output)) return -3;
    AudioObjectPropertyAddress addr = {kAudioDevicePropertyDeviceUID,
        kAudioObjectPropertyScopeGlobal, 0};
    CFStringRef uid = NULL;
    UInt32 n = sizeof uid;
    if (AudioObjectGetPropertyData(output,&addr,0,NULL,&n,&uid) || !uid) return -4;
    physical = output;
    NSDictionary *spec = @{
        @kAudioAggregateDeviceNameKey: @"FaderNest Playback",
        @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey: @YES,
        @kAudioAggregateDeviceMainSubDeviceKey: (__bridge NSString *)uid,
        @kAudioAggregateDeviceSubDeviceListKey: @[
            @{@kAudioSubDeviceUIDKey: (__bridge NSString *)uid},
            @{@kAudioSubDeviceUIDKey: @"com.fadernest.hdmi",
              @kAudioSubDeviceDriftCompensationKey: @1}]
    };
    OSStatus status = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)spec, &aggregate);
    CFRelease(uid);
    if (!status) status = AudioDeviceCreateIOProcID(aggregate,render,NULL,&proc);
    if (!status) status = AudioDeviceStart(aggregate,proc);
    bool switchedToVirtual = false;
    if (!status) {
        for (int i=0; i<100 && !atomic_load(&lastRender); i++) usleep(10000);
        AudioDeviceID now = FNDefault();
        if (!FNHealthy() || now != expectedDefault) {
            status = -5;
        } else if (now != loop) {
            status = route(loop);
            if (!status) {
                switchedToVirtual = true;
                for (int i=0; i<25 && FNDefault()==output; ++i) usleep(10000);
                if (FNDefault() != loop) status = -5;
            }
        }
    }
    // Restore the previous output only if this call switched away from it.
    if (status) teardownAggregate(switchedToVirtual ? output : 0);
    return status;
}
