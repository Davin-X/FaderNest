#import <Foundation/Foundation.h>
#import <unistd.h>
#include "AudioBridge.h"
#include <string.h>
#include <stdatomic.h>

static AudioDeviceID physical, loop, aggregate;
static AudioDeviceIOProcID proc;
static atomic_bool active;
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
        atomic_store(&active, true);
    }
    return noErr;
}

bool FNRunning(void) { return aggregate != 0 && atomic_load(&active); }

void FNStop(void) {
    if (physical && loop && FNDefault() == loop) route(physical);
    if (proc) {
        AudioDeviceStop(aggregate, proc);
        AudioDeviceDestroyIOProcID(aggregate, proc);
        proc = NULL;
    }
    if (aggregate) AudioHardwareDestroyAggregateDevice(aggregate);
    aggregate = physical = loop = 0;
    atomic_store(&active, false);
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
    addr.mScope = kAudioObjectPropertyScopeInput;
    return !AudioObjectGetPropertyDataSize(id,&addr,0,NULL,&n) && !n;
}

OSStatus FNStart(AudioDeviceID output) {
    if (aggregate || !output || output != FNDefault()) return -1;
    loop = FNVirtual();
    if (!loop || output == loop) return -2;
    if (!stereo48(output)) return -3;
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
    if (!status) {
        for (int i=0; i<100 && !FNRunning(); i++) usleep(10000);
        status = FNRunning() && FNDefault()==output ? route(loop) : -5;
    }
    if (status) FNStop();
    return status;
}
