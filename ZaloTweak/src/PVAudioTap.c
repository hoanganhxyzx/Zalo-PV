// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#include "PVAudioTap.h"
#include "PVRebind.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <mach/mach_time.h>

#pragma mark - Rings

// 2^21 samples ≈ 43 s at 48 kHz: far more than the writer's 100 ms cadence needs.
#define PV_RING_BITS 21
#define PV_RING_SIZE (1u << PV_RING_BITS)
#define PV_RING_MASK (PV_RING_SIZE - 1u)

typedef struct {
    int16_t *data;
    _Atomic uint64_t head;      // written by the audio thread
    _Atomic uint64_t tail;      // written by the writer thread
    _Atomic uint64_t dropped;
    _Atomic uint64_t start;     // mach time of the first sample, 0 = none yet
    _Atomic uint32_t rateBits;  // float sample rate, stored as bits
} PVRing;

static PVRing gRing[PVStreamCount];
static _Atomic bool gActive = false;
static _Atomic bool gSeenUnit = false;
static _Atomic bool gWanted = false;
void PVAudioTapWant(bool on) { atomic_store(&gWanted, on); }

static void ringPush(PVRing *r, const int16_t *src, uint32_t n) {
    if (!r->data) return;
    uint64_t head = atomic_load_explicit(&r->head, memory_order_relaxed);
    uint64_t tail = atomic_load_explicit(&r->tail, memory_order_acquire);
    uint64_t room = PV_RING_SIZE - (head - tail);
    if (n > room) { atomic_fetch_add_explicit(&r->dropped, n - room, memory_order_relaxed); n = (uint32_t)room; }
    for (uint32_t i = 0; i < n; i++) r->data[(head + i) & PV_RING_MASK] = src[i];
    atomic_store_explicit(&r->head, head + n, memory_order_release);
}

size_t PVAudioTapRead(PVStream s, int16_t *dst, size_t max) {
    PVRing *r = &gRing[s];
    if (!r->data) return 0;
    uint64_t tail = atomic_load_explicit(&r->tail, memory_order_relaxed);
    uint64_t head = atomic_load_explicit(&r->head, memory_order_acquire);
    size_t n = (size_t)(head - tail);
    if (n > max) n = max;
    for (size_t i = 0; i < n; i++) dst[i] = r->data[(tail + i) & PV_RING_MASK];
    atomic_store_explicit(&r->tail, tail + n, memory_order_release);
    return n;
}

double PVAudioTapRate(PVStream s) {
    uint32_t bits = atomic_load(&gRing[s].rateBits);
    float f; memcpy(&f, &bits, sizeof f);
    return f;
}
uint64_t PVAudioTapStartTime(PVStream s) { return atomic_load(&gRing[s].start); }
uint64_t PVAudioTapDropped(PVStream s) { return atomic_load(&gRing[s].dropped); }
bool PVAudioTapActive(void) { return atomic_load(&gActive); }
bool PVAudioTapSeenCallUnit(void) { return atomic_load(&gSeenUnit); }

#pragma mark - Unit bookkeeping

// WebRTC creates one Voice-Processing unit per call (and recreates it on a
// route or format change). A slot is never moved or reused for another unit
// while the app runs: the playout callback keeps a pointer to it. A unit that
// finds no free slot is simply left unrecorded. A slot frees up only when its
// unit is disposed, after which its callbacks can no longer run.
#define PV_UNITS 64
typedef struct {
    _Atomic(AudioUnit) unit;
    AudioStreamBasicDescription micFormat;    // output scope, element 1
    AudioStreamBasicDescription remoteFormat; // input scope, element 0
    _Atomic(AURenderCallback) origRender;   // published after origRefCon
    void *_Atomic origRefCon;
} PVUnit;
static PVUnit gUnits[PV_UNITS];
// Stands in a slot while its unit is being disposed. A new unit can get the old one's
// address straight away; it must find a slot of its own, and nobody may take this one
// before the old callbacks are over.
#define PV_LEAVING ((AudioUnit)(uintptr_t)1)
static _Atomic int gUnitLock = 0; // only taken on non-real-time setup paths

static PVUnit *unitFor(AudioUnit u, bool create) {
    for (int i = 0; i < PV_UNITS; i++) if (atomic_load(&gUnits[i].unit) == u) return &gUnits[i];
    if (!create) return NULL;
    int expected = 0;
    while (!atomic_compare_exchange_weak(&gUnitLock, &expected, 1)) expected = 0;
    PVUnit *slot = NULL;
    for (int i = 0; i < PV_UNITS && !slot; i++) if (atomic_load(&gUnits[i].unit) == u) slot = &gUnits[i];
    for (int i = 0; i < PV_UNITS && !slot; i++) if (atomic_load(&gUnits[i].unit) == NULL) {
        slot = &gUnits[i];
        memset(&slot->micFormat, 0, sizeof slot->micFormat);
        memset(&slot->remoteFormat, 0, sizeof slot->remoteFormat);
        atomic_store(&slot->origRefCon, NULL);
        atomic_store(&slot->origRender, NULL);
        atomic_store(&slot->unit, u);
    }
    atomic_store(&gUnitLock, 0);
    return slot;
}

static bool isVoiceProcessing(AudioUnit u) {
    AudioComponentDescription d = {0};
    AudioComponent c = AudioComponentInstanceGetComponent(u);
    if (!c || AudioComponentGetDescription(c, &d) != noErr) return false;
    return d.componentType == kAudioUnitType_Output && d.componentSubType == kAudioUnitSubType_VoiceProcessingIO;
}

#pragma mark - Copy out (real-time)

static _Atomic uint32_t gBeepLeft = 0;   // samples of notice tone still to play (at the mic rate)
static uint32_t gBeepPhase = 0;

static void setRate(PVRing *r, Float64 rate) {
    float f = (float)rate; uint32_t bits; memcpy(&bits, &f, sizeof bits);
    atomic_store_explicit(&r->rateBits, bits, memory_order_relaxed);
}

// Mono int16 is what WebRTC uses; float32 and multi-channel are folded to it.
static void capture(PVStream s, const AudioStreamBasicDescription *fmt, const AudioBufferList *io, UInt32 frames) {
    if (!io || io->mNumberBuffers == 0 || frames == 0) return;
    PVRing *r = &gRing[s];
    if (fmt->mSampleRate > 0) setRate(r, fmt->mSampleRate);
    uint64_t zero = 0;
    atomic_compare_exchange_strong(&r->start, &zero, mach_absolute_time());

    int16_t tmp[2048];
    const AudioBuffer *b = &io->mBuffers[0];
    if (!b->mData) return;
    bool isFloat = (fmt->mFormatFlags & kAudioFormatFlagIsFloat) != 0 ||
                   (fmt->mBitsPerChannel == 0 && b->mDataByteSize == frames * 4 * (b->mNumberChannels ?: 1));
    UInt32 ch = b->mNumberChannels ? b->mNumberChannels : 1;
    // Never read past the bytes the buffer really holds.
    UInt32 fit = b->mDataByteSize / ((isFloat ? 4u : 2u) * ch);
    if (frames > fit) frames = fit;
    UInt32 done = 0;
    while (done < frames) {
        UInt32 n = frames - done; if (n > 2048) n = 2048;
        for (UInt32 i = 0; i < n; i++) {
            UInt32 idx = (done + i) * ch;
            if (isFloat) {
                float v = ((const float *)b->mData)[idx];
                if (v > 1.f) v = 1.f; else if (v < -1.f) v = -1.f;
                tmp[i] = (int16_t)(v * 32767.f);
            } else {
                tmp[i] = ((const int16_t *)b->mData)[idx];
            }
        }
        ringPush(r, tmp, n);
        done += n;
    }
}

// Two short 1 kHz pips mixed into the uplink so the other side hears that the
// call is being recorded. Written into WebRTC's own capture buffer.
static void addNotice(const AudioStreamBasicDescription *fmt, AudioBufferList *io, UInt32 frames) {
    uint32_t left = atomic_load_explicit(&gBeepLeft, memory_order_relaxed);
    if (!left || !io || !io->mNumberBuffers || !io->mBuffers[0].mData) return;
    double rate = fmt->mSampleRate > 0 ? fmt->mSampleRate : 48000.0;
    uint32_t total = (uint32_t)(rate * 0.9);  // pip 0.25 s, gap 0.2 s, pip 0.25 s, tail
    if (left > total) left = total;
    AudioBuffer *b = &io->mBuffers[0];
    bool isFloat = (fmt->mFormatFlags & kAudioFormatFlagIsFloat) != 0;
    UInt32 ch = b->mNumberChannels ? b->mNumberChannels : 1;
    // Never write past the bytes WebRTC's buffer really holds.
    UInt32 fit = b->mDataByteSize / ((isFloat ? 4u : 2u) * ch);
    if (frames > fit) frames = fit;
    for (UInt32 i = 0; i < frames && left; i++, left--) {
        uint32_t pos = total - left;
        double t = pos / rate;
        bool on = (t < 0.25) || (t >= 0.45 && t < 0.70);
        if (!on) continue;
        double s = 0.30 * sin(2.0 * M_PI * 1000.0 * (gBeepPhase++ / rate));
        for (UInt32 c = 0; c < ch; c++) {
            UInt32 idx = i * ch + c;
            if (isFloat) ((float *)b->mData)[idx] = (float)(((float *)b->mData)[idx] * 0.5 + s);
            else {
                int v = ((int16_t *)b->mData)[idx] / 2 + (int)(s * 32767.0);
                ((int16_t *)b->mData)[idx] = (int16_t)(v > 32767 ? 32767 : v < -32768 ? -32768 : v);
            }
        }
    }
    atomic_store_explicit(&gBeepLeft, left, memory_order_relaxed);
}

#pragma mark - Hooks

static OSStatus (*origAudioUnitRender)(AudioUnit, AudioUnitRenderActionFlags *, const AudioTimeStamp *,
                                       UInt32, UInt32, AudioBufferList *);
static OSStatus (*origAudioUnitSetProperty)(AudioUnit, AudioUnitPropertyID, AudioUnitScope,
                                            AudioUnitElement, const void *, UInt32);
static OSStatus (*origAudioComponentInstanceDispose)(AudioComponentInstance);

static OSStatus pvAudioComponentInstanceDispose(AudioComponentInstance unit) {
    PVUnit *u = unit ? unitFor(unit, false) : NULL;
    if (u) atomic_store(&u->unit, PV_LEAVING);
    OSStatus st = origAudioComponentInstanceDispose(unit);
    if (u) {
        atomic_store(&u->origRender, NULL);
        atomic_store(&u->unit, NULL);
    }
    return st;
}

// Microphone: WebRTC pulls the captured frames with AudioUnitRender on bus 1.
static OSStatus pvAudioUnitRender(AudioUnit unit, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts,
                                  UInt32 bus, UInt32 frames, AudioBufferList *io) {
    OSStatus st = origAudioUnitRender(unit, flags, ts, bus, frames, io);
    if (st != noErr || bus != 1 || !atomic_load_explicit(&gActive, memory_order_relaxed)) return st;
    PVUnit *u = unitFor(unit, false);
    if (!u) return st;
    addNotice(&u->micFormat, io, frames);
    capture(PVStreamMic, &u->micFormat, io, frames);
    return st;
}

// Speaker: WebRTC fills the playout buffer in its render callback; the copy is
// taken after it returns.
static OSStatus pvRenderTrampoline(void *refCon, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts,
                                   UInt32 bus, UInt32 frames, AudioBufferList *io) {
    PVUnit *u = (PVUnit *)refCon;
    AURenderCallback render = atomic_load_explicit(&u->origRender, memory_order_acquire);
    OSStatus st = render ? render(atomic_load_explicit(&u->origRefCon, memory_order_relaxed), flags, ts, bus, frames, io) : noErr;
    if (st == noErr && atomic_load_explicit(&gActive, memory_order_relaxed))
        capture(PVStreamRemote, &u->remoteFormat, io, frames);
    return st;
}

static OSStatus pvAudioUnitSetProperty(AudioUnit unit, AudioUnitPropertyID prop, AudioUnitScope scope,
                                       AudioUnitElement elem, const void *data, UInt32 size) {
    if (!unit || !data || (!atomic_load(&gWanted) && !unitFor(unit, false)) || !isVoiceProcessing(unit)) return origAudioUnitSetProperty(unit, prop, scope, elem, data, size);
    atomic_store(&gSeenUnit, true);
    PVUnit *u = unitFor(unit, true);
    if (!u) return origAudioUnitSetProperty(unit, prop, scope, elem, data, size);
    if (prop == kAudioUnitProperty_StreamFormat && size >= sizeof(AudioStreamBasicDescription)) {
        const AudioStreamBasicDescription *f = data;
        if (scope == kAudioUnitScope_Output && elem == 1) u->micFormat = *f;
        if (scope == kAudioUnitScope_Input && elem == 0) u->remoteFormat = *f;
    }
    if (prop == kAudioUnitProperty_SetRenderCallback && scope == kAudioUnitScope_Input && elem == 0 &&
        size >= sizeof(AURenderCallbackStruct)) {
        const AURenderCallbackStruct *cb = data;
        if (cb->inputProc && cb->inputProc != pvRenderTrampoline) {
            atomic_store_explicit(&u->origRefCon, cb->inputProcRefCon, memory_order_relaxed);
            atomic_store_explicit(&u->origRender, cb->inputProc, memory_order_release);
            AURenderCallbackStruct mine = { pvRenderTrampoline, u };
            return origAudioUnitSetProperty(unit, prop, scope, elem, &mine, sizeof mine);
        }
    }
    return origAudioUnitSetProperty(unit, prop, scope, elem, data, size);
}

void PVAudioTapInstall(void) {
    for (int i = 0; i < PVStreamCount; i++) {
        if (!gRing[i].data) gRing[i].data = calloc(PV_RING_SIZE, sizeof(int16_t));
    }
    PVRebinding binds[] = {
        { "AudioUnitRender", (void *)pvAudioUnitRender, (void **)&origAudioUnitRender },
        { "AudioUnitSetProperty", (void *)pvAudioUnitSetProperty, (void **)&origAudioUnitSetProperty },
        { "AudioComponentInstanceDispose", (void *)pvAudioComponentInstanceDispose, (void **)&origAudioComponentInstanceDispose },
    };
    PVRebindSymbols(binds, 3);
}

void PVAudioTapBegin(void) {
    for (int i = 0; i < PVStreamCount; i++) {
        PVRing *r = &gRing[i];
        atomic_store(&r->tail, atomic_load(&r->head));
        atomic_store(&r->dropped, 0);
        atomic_store(&r->start, 0);
    }
    // ~0.9 s of notice at up to 48 kHz; addNotice works in samples of the mic rate.
    double rate = PVAudioTapRate(PVStreamMic);
    gBeepPhase = 0;
    atomic_store(&gBeepLeft, (uint32_t)((rate > 0 ? rate : 48000.0) * 0.9));
    atomic_store(&gActive, true);
}

void PVAudioTapEnd(void) { atomic_store(&gActive, false); }
