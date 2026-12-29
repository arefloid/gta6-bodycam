// Bodycam 2: the lens and the movement of a body camera, over every picture the game shows.
// scripts\bodycam\main.lua reads the game and the settings and sends them here as the event "bodycam_state".
#include <windows.h>
#include <stdio.h>
#include "lens.h"
#include "faces.h"

static HMODULE g_module;
static SRWLOCK g_lock = SRWLOCK_INIT;
static BodyState g_state;
static Look g_look;
static float g_shake = 1, g_car = 1, g_carEye = 0.4f;
static Faces g_faces;
static volatile LONG g_met = 0;
static bool g_on = false;
static double g_heard = -10;
static volatile LONG g_gaps[5];   // how evenly the pictures come, for the log
static volatile LONG g_armed = 0;
static volatile LONG g_drawn = 0, g_failed = 0, g_w = 0, g_h = 0, g_format = 0;

static double seconds() {
    static LARGE_INTEGER f = [] { LARGE_INTEGER x; QueryPerformanceFrequency(&x); return x; }();
    LARGE_INTEGER n; QueryPerformanceCounter(&n);
    return double(n.QuadPart) / double(f.QuadPart);
}

static void onState(const char*, const char* json, void*) {
    BodyState s; Look k;
    int on, aim, drive, down, air;
    float shake, car, carEye;
    while (*json == '"' || *json == ' ') json++;
    if (sscanf_s(json, "%d %f %f %f %f %f %d %d %d %d %d %d %f %f %f %f %f %f %f %f %f %f %f %f %f %f %f", &on, &s.speed, &s.yawRate, &s.pitchRate,
            &s.accelAlong, &s.accelAcross, &aim, &drive, &down, &air, &s.shots, &s.hits, &s.hitForce, &shake, &k.fisheye, &k.mask,
            &k.fringe, &k.soft, &k.glow, &k.cold, &k.grain, &k.exposure, &k.wide, &k.clean, &car, &s.bump, &carEye) != 27) return;
    s.aiming = aim != 0; s.driving = drive != 0; s.down = down != 0; s.air = air != 0;
    AcquireSRWLockExclusive(&g_lock);
    g_state = s; g_look = k; g_shake = shake; g_car = car; g_carEye = carEye; g_on = on != 0; g_heard = seconds();
    ReleaseSRWLockExclusive(&g_lock);
}

static void onFaces(const char*, const char* json, void*) {
    Seen s[6]; int n, ms;
    if (!Faces::parse(json, s, n, ms)) return;
    AcquireSRWLockExclusive(&g_lock);
    g_faces.delay = ms / 1000.0;
    g_faces.hear(s, n, seconds());
    ReleaseSRWLockExclusive(&g_lock);
    if (n > g_met) g_met = n;
}

static void onPresent(const VhPresent* f, void*) {   // the thread that shows the picture
    static Lens lens;
    static Motion motion;
    static EvenClock clock;
    static double last = 0;
    static float fade = 0;
    const double t = seconds();
    const float gap = last > 0 ? float(t - last) : 0, dt = clock.step(t);
    last = t;
    if (gap > 0 && gap < 0.25f) { g_gaps[gap < 0.004f ? 0 : gap < 0.012f ? 1 : gap < 0.025f ? 2 : gap < 0.050f ? 3 : 4]++; }
    AcquireSRWLockShared(&g_lock);
    const BodyState s = g_state; Look k = g_look; const float shake = g_shake, car = g_car, carEye = g_carEye;
    const bool on = g_on && t - g_heard < 0.6;       // no news: the game is paused or loading
    ReleaseSRWLockShared(&g_lock);
    const float step = dt / 0.18f;
    fade = on ? min(1.0f, fade + step) : max(0.0f, fade - step);
    if (fade <= 0) return;
    motion.update(s, dt, shake, car);
    k.fisheye += (carEye - k.fisheye) * motion.riding();        // straighter at the wheel; goes over softly
    Frame frames[6];
    AcquireSRWLockExclusive(&g_lock);
    const int faces = g_faces.show(t, dt, frames);
    ReleaseSRWLockExclusive(&g_lock);
    lens.draw(f, k, motion.out, fade * fade * (3 - 2 * fade), dt, float(fmod(t, 61.0)), frames, faces);
    g_w = f->width; g_h = f->height; g_format = LONG(f->format);
    g_armed = fade >= 1 && k.clean > 0;
    if (lens.failed) g_failed = 1; else InterlockedIncrement(&g_drawn);
}

static void scriptMain() {
    eventSubscribe(g_module, "bodycam_state", onState, nullptr);
    eventSubscribe(g_module, "bodycam_faces", onFaces, nullptr);
    const int id = presentRegister(onPresent, nullptr);
    logLine(id ? "Bodycam: the lens is on the game's picture" : "Bodycam: NO LENS, the game's picture can't be reached here");
    const double start = seconds();
    bool said = false, shot = false, gun = false, met = false;
    double armed = 0, captureAt = 0;
    double first = 0, report = start;
    armed = start;
    for (;;) {
        WAIT(0);
        const double t = seconds();
        const LONG n = g_drawn;
        if (n && first == 0) first = t;
        if (first > 0 && !said && t - first > 10) {
            char text[160];
            sprintf_s(text, "Bodycam: %ld pictures through the lens in %.1f s, %ldx%ld, format %ld", n, t - first, g_w, g_h, g_format);
            logLine(text);
            said = true;
        }
        if (first > 0 && t - report > 60) {
            char text[200];
            sprintf_s(text, "Bodycam: time between pictures under 4 ms: %ld, 4-12: %ld, 12-25: %ld, 25-50: %ld, over 50: %ld",
                g_gaps[0], g_gaps[1], g_gaps[2], g_gaps[3], g_gaps[4]);
            logLine(text);
            report = t;
        }
        if (g_met && !met) { met = true; logLine("Bodycam: first face framed"); captureAt = t + 0.6; }
        if (captureAt > 0 && t > captureAt) { captureScreen("bodycam-face.png", TRUE); captureAt = 0; }     // is the frame on the face?
        if (!g_armed) armed = t;
        if (!gun && t - armed > 2.5) { captureScreen("bodycam-gun.png", TRUE); gun = true; }     // is the crosshair gone?
        if (first > 0 && !shot && t - first > 30) { captureScreen("bodycam-check.png", TRUE); shot = true; }
        if (!said && (g_failed || (n == 0 && t - start > 120))) {
            logLine(g_failed ? "Bodycam: Direct3D refused the lens" : "Bodycam: no picture came through the lens in 2 minutes");
            said = true;
        }
    }
}

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) { g_module = module; scriptRegister(module, scriptMain); }
    if (reason == DLL_PROCESS_DETACH) scriptUnregister(module);
    return TRUE;
}
