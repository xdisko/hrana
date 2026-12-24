#include "CMultitouch.h"
#include <dlfcn.h>
#include <pthread.h>

typedef void *MTDeviceRef;
typedef int (*MTFrameCallback)(MTDeviceRef, HRContact *, int, double, int);

static CFArrayRef (*mtCreateList)(void);
static void (*mtRegister)(MTDeviceRef, MTFrameCallback);
static void (*mtUnregister)(MTDeviceRef, MTFrameCallback);
static int (*mtStart)(MTDeviceRef, int);
static int (*mtStop)(MTDeviceRef);
static int (*mtGetID)(MTDeviceRef, uint64_t *);
static bool (*mtIsRunning)(MTDeviceRef);
static int (*mtGetSize)(MTDeviceRef, int *, int *);
static CFTypeRef (*mtaCreate)(uint64_t);
static int (*mtaOpen)(CFTypeRef);
static int (*mtaClose)(CFTypeRef);
static int (*mtaActuate)(CFTypeRef, int32_t, uint32_t, float, float);
static int (*dsGet)(CGDirectDisplayID, float *);
static int (*dsSet)(CGDirectDisplayID, float);

#define MAX_DEVICES 8
typedef struct { MTDeviceRef device; uint64_t id; CFTypeRef actuator; bool ran; } Slot;
static Slot slots[MAX_DEVICES];
static int slotCount;
static CFArrayRef deviceList;
static _Atomic(HRFrameHandler) frameHandler;

static void loadSymbols(void) {
    void *mt = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
    if (mt) {
        mtCreateList = dlsym(mt, "MTDeviceCreateList");
        mtRegister = dlsym(mt, "MTRegisterContactFrameCallback");
        mtUnregister = dlsym(mt, "MTUnregisterContactFrameCallback");
        mtStart = dlsym(mt, "MTDeviceStart");
        mtStop = dlsym(mt, "MTDeviceStop");
        mtGetID = dlsym(mt, "MTDeviceGetDeviceID");
        mtGetSize = dlsym(mt, "MTDeviceGetSensorSurfaceDimensions");
        mtIsRunning = dlsym(mt, "MTDeviceIsRunning");
        mtaCreate = dlsym(mt, "MTActuatorCreateFromDeviceID");
        mtaOpen = dlsym(mt, "MTActuatorOpen");
        mtaClose = dlsym(mt, "MTActuatorClose");
        mtaActuate = dlsym(mt, "MTActuatorActuate");
    }
    void *ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY);
    if (ds) {
        dsGet = dlsym(ds, "DisplayServicesGetBrightness");
        dsSet = dlsym(ds, "DisplayServicesSetBrightness");
    }
}
static void load(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, loadSymbols);
}
static bool available(void) {
    load();
    return mtCreateList && mtRegister && mtUnregister && mtStart && mtStop && mtGetID && mtGetSize;
}

// A Magic Mouse is also a multitouch device, but its surface is taller than wide.
static bool isTrackpad(MTDeviceRef device) {
    int width = 0, height = 0;
    return mtGetSize(device, &width, &height) == 0 && width > height && height > 3000;
}

static int onFrame(MTDeviceRef device, HRContact *contacts, int count, double time, int frame) {
    HRFrameHandler handler = frameHandler;
    uint64_t id = 0;
    if (handler && mtGetID(device, &id) == 0) handler(id, contacts, count);
    return 0;
}

void HRTrackpadsStop(void) {
    frameHandler = NULL;
    for (int i = 0; i < slotCount; i++) {
        mtUnregister(slots[i].device, onFrame);
        mtStop(slots[i].device);
        if (slots[i].actuator) {
            if (mtaClose) mtaClose(slots[i].actuator);
            CFRelease(slots[i].actuator);
        }
    }
    slotCount = 0;
    if (deviceList) { CFRelease(deviceList); deviceList = NULL; }
}

int32_t HRTrackpadsStart(HRFrameHandler handler) {
    if (!available()) return -1;
    HRTrackpadsStop();
    frameHandler = handler;
    deviceList = mtCreateList();
    if (!deviceList) return 0;
    for (CFIndex i = 0; i < CFArrayGetCount(deviceList) && slotCount < MAX_DEVICES; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(deviceList, i);
        uint64_t id = 0;
        if (!isTrackpad(device) || mtGetID(device, &id) != 0) continue;
        Slot slot = { device, id, NULL, false };
        if (mtaCreate && mtaOpen && mtaActuate) {
            slot.actuator = mtaCreate(id);
            if (slot.actuator && mtaOpen(slot.actuator) != 0) { CFRelease(slot.actuator); slot.actuator = NULL; }
        }
        mtRegister(device, onFrame);
        mtStart(device, 0);
        slots[slotCount++] = slot;
    }
    return slotCount;
}

bool HRTrackpadsChanged(void) {
    if (!available()) return false;
    // A trackpad that dropped out and came back has the same ID, but our reference to it is dead.
    for (int i = 0; i < slotCount && mtIsRunning; i++) {
        bool running = mtIsRunning(slots[i].device);
        if (slots[i].ran && !running) return true;
        slots[i].ran = running;
    }
    CFArrayRef list = mtCreateList();
    int count = 0;
    bool unknown = false;
    for (CFIndex i = 0; list && i < CFArrayGetCount(list) && count < MAX_DEVICES; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        uint64_t id = 0;
        if (!isTrackpad(device) || mtGetID(device, &id) != 0) continue;
        bool known = false;
        for (int j = 0; j < slotCount; j++) known = known || slots[j].id == id;
        unknown = unknown || !known;
        count++;
    }
    if (list) CFRelease(list);
    return unknown || count != slotCount;
}

bool HRTrackpadTick(uint64_t deviceID, int32_t pattern) {
    for (int i = 0; i < slotCount; i++)
        if (slots[i].id == deviceID && slots[i].actuator)
            return mtaActuate(slots[i].actuator, pattern, 0, 0, 0) == 0;
    return false;
}

bool HRBrightnessGet(CGDirectDisplayID display, float *value) {
    load();
    return dsGet && dsGet(display, value) == 0;
}
bool HRBrightnessSet(CGDirectDisplayID display, float value) {
    load();
    return dsSet && dsSet(display, value) == 0;
}
