#include <CoreAudio/CoreAudio.h>
OSStatus FNStart(AudioDeviceID output);
void FNStop(void);
AudioDeviceID FNVirtual(void);
AudioDeviceID FNDefault(void);
bool FNRunning(void);
