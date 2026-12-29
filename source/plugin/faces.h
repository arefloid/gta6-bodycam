// The frames on faces between two script ticks. A tick says where a face will be in a picture the screen shows only some 70 ms later,
// so the places are kept with their times and read that much behind, evenly between two of them.
#pragma once
#include <stdio.h>
#include <stdlib.h>

struct Seen { int id; float x, y, half; };

class Faces {
    struct Spot { double t; float x, y, half; };
    struct Face { int id = 0; Spot spot[12]; int n = 0; double born = 0, heard = 0; float strong = 0, x = 0, y = 0, half = 0; };
    Face all[8];
    static float mix(float a, float b, float k) { return a + (b - a) * k; }
public:
    double delay = 0.07;
    // "COUNT DELAY id x y half ..."; false for anything else
    static bool parse(const char* s, Seen* out, int& n, int& ms) {
        while (*s == '"' || *s == ' ') s++;
        char* e;
        n = int(strtol(s, &e, 10));
        if (e == s || n < 0 || n > 6) return false;
        s = e; ms = int(strtol(s, &e, 10));
        if (e == s) return false;
        for (int i = 0; i < n; i++) {
            float v[4];
            for (float& f : v) { s = e; f = strtof(s, &e); if (e == s || !(f > -1e5f && f < 1e5f)) return false; }
            out[i] = {int(v[0]), v[1], v[2], v[3]};
        }
        return true;
    }
    void hear(const Seen* s, int n, double now) {
        for (int i = 0; i < n; i++) {
            Face* f = nullptr;
            for (Face& a : all) if (a.id == s[i].id) f = &a;
            if (!f) for (Face& a : all) if (!a.id) { f = &a; *f = Face(); f->id = s[i].id; f->born = now; break; }
            if (!f) continue;
            if (f->n == 12) { for (int k = 1; k < 12; k++) f->spot[k - 1] = f->spot[k]; f->n--; }
            f->spot[f->n++] = {now, s[i].x, s[i].y, s[i].half};
            f->heard = now;
        }
    }
    // FRAME is Lens' Frame: x, y, half, strong
    template <class Frame> int show(double now, float dt, Frame* out) {
        int n = 0;
        for (Face& f : all) {
            if (!f.id) continue;
            const double at = now - delay;
            int k = f.n - 1;
            while (k > 0 && f.spot[k].t > at) k--;
            const Spot &a = f.spot[k], &b = f.spot[k + 1 < f.n ? k + 1 : k];
            const float g = b.t > a.t ? float((at - a.t) / (b.t - a.t)) : 0, h = g < 0 ? 0 : g > 1 ? 1 : g;
            f.x = mix(a.x, b.x, h); f.y = mix(a.y, b.y, h); f.half = mix(a.half, b.half, h);
            const bool lost = now - f.heard > 0.16;
            f.strong += lost ? -dt / 0.18f : dt / 0.12f;
            f.strong = f.strong > 1 ? 1 : f.strong;
            if (lost && f.strong <= 0) { f.id = 0; continue; }
            float age = float(now - f.born) / 0.28f;            // closes in on the face, as a camera locks on
            age = age > 1 ? 1 : age;
            const float close = 1 + 0.9f * (1 - age) * (1 - age);
            if (n < 6) out[n++] = Frame{f.x, f.y, f.half * close, f.strong < 0 ? 0 : f.strong};
        }
        return n;
    }
};
