// How a camera strapped to a body moves, worked out for every picture that is shown (not for every script tick:
// the game skips about one tick in five, which is what made version 1 jerk). No game or Direct3D calls here.
// Lengths are in half screen heights, angles in radians.
#pragma once
#include <math.h>
#include <stdlib.h>

struct BodyState {              // from main.lua, about 25 times a second
    float speed = 0, yawRate = 0, pitchRate = 0;   // m/s, radians/s
    float accelAlong = 0, accelAcross = 0, bump = 0;   // in a car, m/s2; BUMP is up and down
    bool aiming = false, driving = false, down = false, air = false;
    int shots = 0, hits = 0;                       // counters
    float hitForce = 0;
};
// Frame generation can hand over its pictures in bursts (1 ms, 1 ms, 38 ms) though the screen shows them evenly. This clock
// steps by the average and is only gently pulled to the real time, so the movement is as even as the pictures.
class EvenClock {
    double at = 0, seen = 0;
    float mean = 1 / 60.0f;
public:
    float step(double now) {
        const double real = now - seen;
        seen = now;
        if (real > 0.25 || real < 0 || at == 0) { at = now; return mean; }    // the first picture, or a pause
        mean += (float(real) - mean) * 0.04f;
        double next = at + mean + (now - (at + mean)) * 0.03;
        const float dt = float(next - at);
        at = next;
        return dt > 0 ? dt : 0;
    }
};
struct Shake { float x = 0, y = 0, roll = 0, zoom = 1, skew = 0, maskX = 0, maskY = 0, broken = 0; };

class Motion {
    struct Spring {
        float x = 0, v = 0, freq, damp;
        Spring(float f, float d) : freq(f), damp(d) {}
        void step(float target, float h, float soft = 0) {   // SOFT 1: no swing after it
            const float w = 6.2831853f * freq;
            v += (w * w * (target - x) - 2 * (damp + (1 - damp) * soft) * w * v) * h;
            x += v * h;
        }
    };
    Spring turnX{3.8f, 0.66f}, turnY{4.0f, 0.68f}, turnRoll{3.2f, 0.70f};   // the strap gives when the body turns
    Spring knockX{4.8f, 0.45f}, knockY{5.4f, 0.45f}, knockRoll{4.4f, 0.48f}, lean{1.4f, 0.7f};
    Spring headX{1.7f, 0.55f}, headY{2.1f, 0.5f}, headRoll{1.5f, 0.6f}, seat{2.6f, 0.42f};   // a head on a neck, in a car seat
    Spring maskX{3.8f, 0.60f}, maskY{4.2f, 0.60f};                          // the housing round the glass
    float t = 0, phase = 0, breath = 0, moving = 0, pace = 0, aim = 0, effort = 0, air = 0, fps = 60, rx = 0, ry = 0;
    float ride = 0, slowX = 0, slowY = 0, gas = 0, gas2 = 0, bank = 0, bank2 = 0, road1 = 0, road2 = 0;
    int shots = -1, hits = -1;
    bool wasAir = false;
    float side = 0;

    static float hash(int n) { const float v = sinf(n * 127.1f + 311.7f) * 43758.5453f; return (v - floorf(v)) * 2 - 1; }
    static float noise(float p, int seed) {
        const float i = floorf(p), f = p - i, s = f * f * (3 - 2 * f);
        const float a = hash(int(i) + seed * 57), b = hash(int(i) + 1 + seed * 57);
        return a + (b - a) * s;
    }
    static float clamp(float v, float lo, float hi) { return v < lo ? lo : v > hi ? hi : v; }
    static float rnd() { return rand() / float(RAND_MAX); }

public:
    Shake out;
    float riding() const { return ride * ride * (3 - 2 * ride); }     // 0 on foot, 1 in a vehicle
    void update(const BodyState& s, float dt, float strength, float inCar = 1) {
        dt = clamp(dt, 0, 0.1f);
        if (dt <= 0) return;
        t += dt;
        auto ease = [dt](float& v, float to, float rate) { v += (to - v) * (1 - expf(-rate * dt)); };
        ease(fps, 1 / dt, 2);
        const bool walk = !s.driving && !s.air && !s.down && s.speed > 0.35f;
        ease(moving, walk ? 1.0f : 0.0f, 7);
        if (walk) ease(pace, clamp(s.speed, 0, 8), 5);
        ease(aim, s.aiming ? 1.0f : 0.0f, 9);
        ease(effort, walk ? clamp((s.speed - 2.5f) / 4, 0, 1) : 0, walk ? 0.12f : 0.07f);
        // On foot the strap follows at once. In a car the body sits: everything goes through two slow filters, because the
        // game gives speed and heading only once per frame of its own, in uneven steps.
        ease(ride, s.driving ? 1.0f : 0.0f, 3);
        const float follow = 22 - 17 * ride;
        ease(slowX, clamp(s.yawRate, -6, 6), follow * 1.6f);
        ease(slowY, clamp(s.pitchRate, -5, 5), follow * 1.6f);
        ease(rx, slowX, follow * 1.6f);
        ease(ry, slowY, follow * 1.6f);
        ease(gas, s.driving ? clamp(s.accelAlong, -14, 14) : 0, 7);
        ease(bank, s.driving ? clamp(s.accelAcross, -14, 14) : 0, 7);
        ease(gas2, gas, 7);
        ease(bank2, bank, 7);
        ease(road1, s.driving ? clamp(s.bump, -12, 12) : 0, 16);
        ease(road2, road1, 16);

        if (shots >= 0 && s.shots != shots) {
            knockY.v += (1.25f + 0.6f * rnd()) * strength;
            knockX.v += (rnd() - 0.5f) * 1.2f * strength;
            knockRoll.v += (rnd() - 0.5f) * 1.1f * strength;
        }
        if (hits >= 0 && s.hits != hits) {
            const float k = (0.8f + 2.4f * s.hitForce) * strength;
            knockX.v += (rnd() < 0.5f ? -1 : 1) * (0.6f + rnd()) * k;
            knockY.v -= (0.3f + 0.7f * rnd()) * k;
            knockRoll.v += (rnd() < 0.5f ? -1 : 1) * 1.2f * k;
            out.broken = clamp(0.35f + 0.65f * s.hitForce, 0, 1);
        }
        shots = s.shots; hits = s.hits;
        if (wasAir && !s.air && !s.down) knockY.v -= clamp(air * 3.2f, 0.4f, 2.6f) * strength;   // landing
        air = s.air ? air + dt : 0;
        wasAir = s.air;
        if (s.down && side == 0) side = rnd() < 0.5f ? -1.0f : 1.0f;
        if (!s.down) side = 0;

        const float calm = 1 - 0.6f * aim;
        const float along = gas2 * 0.0062f, across = bank2 * 0.0062f, tip = bank2 * 0.0060f, jolt = road2 * 0.0065f;
        const float turning = calm * (1 - ride * (1 - 0.7f * clamp(inCar, 0, 2)));
        for (float left = dt; left > 1e-6f;) {
            const float h = left < 1 / 240.0f ? left : 1 / 240.0f;
            turnX.step(clamp(-rx * 0.017f, -0.058f, 0.058f) * turning, h, ride);
            turnY.step(clamp(-ry * 0.017f, -0.046f, 0.046f) * calm * (1 - ride), h, ride);
            turnRoll.step(clamp(rx * 0.010f, -0.040f, 0.040f) * turning, h, ride);
            knockX.step(0, h, ride * 0.8f); knockY.step(0, h, ride * 0.8f);
            headX.step(across, h); headY.step(along, h); headRoll.step(tip, h); seat.step(jolt, h); knockRoll.step(0, h, ride * 0.8f);
            lean.step(side * 0.75f, h);
            maskX.step((turnX.x + knockX.x + headX.x * inCar) * 0.9f, h, ride);
            maskY.step((turnY.x + knockY.x + (headY.x + seat.x) * inCar) * 0.9f, h, ride);
            left -= h;
        }

        // Steps. One stride is two steps: down twice, over to each side once. No two steps are the same size.
        const float run = clamp((pace - 1.4f) / 4.6f, 0, 1);
        phase += dt * (0.92f + 0.52f * run) * (moving > 0.02f ? 1 : 0);
        const float a = 6.2831853f * phase, size = moving * calm * (0.72f + 0.42f * noise(phase * 2, 11));
        const float stepY = (0.020f + 0.050f * run) * (cosf(2 * a) + 0.32f * cosf(4 * a + 0.7f)) * size;
        const float stepX = (0.016f + 0.030f * run) * sinf(a + 0.3f) * size;
        const float stepRoll = (0.016f + 0.036f * run) * sinf(a - 0.35f) * size;

        breath += dt * (0.25f + 0.45f * effort);
        const float chest = sinf(6.2831853f * breath) * (0.0035f + 0.013f * effort) * calm;
        // A person never stands still. Fast tremble only where enough pictures are shown to carry it.
        const float fine = clamp((fps - 35) / 30, 0, 1) * (1 - ride);
        const float sway = 0.008f * calm, tremble = (0.0022f + 0.004f * moving + 0.003f * effort) * calm * (1 - ride);
        const float road = ride * inCar * clamp(s.speed / 35, 0, 1) * 0.013f;   // a slow float, no rattle
        const float k = strength;
        const float c = k * inCar;
        out.x = turnX.x * k + knockX.x + headX.x * c + k * (stepX + sway * noise(t * 0.6f, 1) + tremble * noise(t * 3.1f, 2)
            + tremble * 0.6f * fine * noise(t * 11, 3) + road * 0.6f * noise(t * 0.8f, 12));
        out.y = turnY.x * k + knockY.x + (headY.x + seat.x) * c + k * (stepY + chest + sway * noise(t * 0.5f, 4) + tremble * noise(t * 3.4f, 5)
            + tremble * 0.6f * fine * noise(t * 13, 6) + road * noise(t * 1.1f, 13));
        out.roll = lean.x + turnRoll.x * k + knockRoll.x * 0.5f + headRoll.x * c + k * (stepRoll + road * 0.8f * noise(t * 0.7f, 14) + sway * 0.8f * noise(t * 0.4f, 7)
            + tremble * 0.8f * noise(t * 2.8f, 8));
        out.x = clamp(out.x, -0.16f, 0.16f);
        out.y = clamp(out.y, -0.22f, 0.22f);
        out.roll = clamp(out.roll, -0.85f, 0.85f);
        out.zoom = 1 - 0.35f * fabsf(stepY) - (fabsf(out.roll) > 0.2f ? (fabsf(out.roll) - 0.2f) * 0.35f : 0);
        out.skew = clamp(-rx * 0.0015f - knockX.v * 0.0015f, -0.008f, 0.008f) * k * (1 - ride);                    // rolling shutter
        // The dark edge moves against the picture, with a swing of its own.
        out.maskX = clamp((-maskX.x * 0.9f - stepX * 0.8f - sway * 0.6f * noise(t * 0.7f, 9)) * k, -0.13f, 0.13f);
        out.maskY = clamp((-maskY.x * 0.9f - stepY * 0.7f - sway * 0.6f * noise(t * 0.6f, 10)) * k, -0.13f, 0.13f);
        out.broken = clamp(out.broken - dt * 3.5f, 0, 1);
    }
};
