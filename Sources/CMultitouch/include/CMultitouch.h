#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>

// Layout of the private MultitouchSupport contact record (96 bytes).
typedef struct { float x, y; } HRPoint;
typedef struct { HRPoint position, velocity; } HRVector;
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;      // 3 = make touch, 4 = touching, 5 = break touch
    int32_t fingerID;
    int32_t handID;
    HRVector normalized; // 0...1, origin bottom left
    float zTotal;
    int32_t unknown1;
    float angle, majorAxis, minorAxis;
    HRVector absolute;
    int32_t unknown2, unknown3;
    float zDensity;
} HRContact;
_Static_assert(sizeof(HRContact) == 96, "Unexpected contact layout");

typedef void (*HRFrameHandler)(uint64_t deviceID, const HRContact *contacts, int32_t count);

/// Starts (or restarts) all trackpads. Returns the number started, or -1 if the framework is unavailable.
int32_t HRTrackpadsStart(HRFrameHandler handler);
void HRTrackpadsStop(void);
/// Whether a trackpad was added, removed or reconnected since the start. Call these from one thread at a time.
bool HRTrackpadsChanged(void);
/// Ticks the haptic motor of one trackpad. Returns false if it has none.
bool HRTrackpadTick(uint64_t deviceID, int32_t pattern);

bool HRBrightnessGet(CGDirectDisplayID display, float *value);
bool HRBrightnessSet(CGDirectDisplayID display, float value);
