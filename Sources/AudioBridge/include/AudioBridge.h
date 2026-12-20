#include <CoreAudio/CoreAudio.h>
OSStatus FNStart(AudioDeviceID output);
bool FNStop(void);
bool FNCompatible(AudioDeviceID device);
bool FNAlive(AudioDeviceID device);
AudioDeviceID FNVirtual(void);
AudioDeviceID FNDefault(void);
bool FNHealthy(void);
