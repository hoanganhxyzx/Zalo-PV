// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

// PVAudioTap — copies the two sides of a Zalo call out of WebRTC's
// Voice-Processing I/O unit, from inside Zalo's own process.
//
//  * mic    : what AudioUnitRender(bus 1) hands WebRTC (your voice, uplink)
//  * remote : what WebRTC's render callback writes for the speaker (their voice)
//
// The hooks run on the real-time audio thread: no locks, no allocation, no
// Objective-C. Samples go into two single-producer / single-consumer rings that
// the writer thread drains.
#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <AudioToolbox/AudioToolbox.h>

typedef enum { PVStreamMic = 0, PVStreamRemote = 1, PVStreamCount = 2 } PVStream;

/// Installs the AudioToolbox rebinds (PVRebind). Safe to call once at load.
void PVAudioTapInstall(void);

/// Whether calls are recorded. While off, a call's audio unit is left exactly as Zalo set it up.
void PVAudioTapWant(bool on);

/// Arms capture: rings reset, start times cleared, the notice beep queued.
void PVAudioTapBegin(void);
/// Stops capture. Samples already in the rings stay readable.
void PVAudioTapEnd(void);
bool PVAudioTapActive(void);

/// Writer side. Copies up to `max` samples (mono int16) out of a stream's ring.
size_t PVAudioTapRead(PVStream s, int16_t *dst, size_t max);
/// Sample rate the stream is currently delivered at (0 until known).
double PVAudioTapRate(PVStream s);
/// mach_absolute_time of the first sample captured for the stream (0 if none).
uint64_t PVAudioTapStartTime(PVStream s);
/// Samples dropped because the writer fell behind (diagnostics).
uint64_t PVAudioTapDropped(PVStream s);
/// True once any Voice-Processing unit has been seen (a call engine is up).
bool PVAudioTapSeenCallUnit(void);
