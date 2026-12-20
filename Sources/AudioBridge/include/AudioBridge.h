#include <CoreAudio/CoreAudio.h>
OSStatus FNStart(AudioDeviceID output, AudioDeviceID expectedDefault);
bool FNStop(AudioDeviceID destination);
bool FNCompatible(AudioDeviceID device);
bool FNAlive(AudioDeviceID device);
AudioDeviceID FNVirtual(void);
AudioDeviceID FNDefault(void);
bool FNHealthy(void);
