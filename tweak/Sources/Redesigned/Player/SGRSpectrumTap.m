#import <UIKit/UIKit.h>
// What Spotify's output plays, into SGRSpectrum.m's bands, for the visualisers: the player's Visualizer background
// (PlayerVisualiser.m) and the now playing bar's eq-bars (Core/Style/SGComponents.m, through SGComponentsSetLevels).
// Both had only a stub before 2026-11-29, so the bars bounced on a loop whatever played.
//
// A read-only stage of the audio pipeline (Shared/Audio/SGAudioPipeline.h), after Music Haptics: the output's
// buffers after Spotify rendered them, the first two channels mixed to mono and fed to the FFT. It does nothing
// unless a visualiser asks (SGRSpectrumListen), so a paused song or a hidden bar costs nothing.
//
// Threading: SGRSpectrumListen on the main thread; the stage's callbacks on Spotify's audio threads.
#import <AudioToolbox/AudioToolbox.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Core/SGLog.h"
#import "Shared/Audio/SGAudioPipeline.h"
#import "Shared/Player/PlayerState.h"
#import "SGRSpectrum.h"
#import "SGRSpectrumTap.h"

enum { kMono = 1024 };
static atomic_bool sg_on;
static atomic_uint_fast64_t sg_rateBits, sg_layout;
static NSUInteger sg_listeners;
static float sg_mono[kMono];

static inline float sampleAt(const void *data, UInt32 index, UInt32 bytes, BOOL isFloat, UInt32 fraction) {
    if (bytes == 4) {
        if (isFloat) return ((const float *)data)[index];
        int32_t value = ((const int32_t *)data)[index];
        return fraction ? (float)((double)value / (double)(1u << fraction)) : (float)(value / 2147483648.0);
    }
    return ((const int16_t *)data)[index] / 32768.0f;
}

static OSStatus rendered(void *refCon, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, UInt32 bus,
                         UInt32 frames, AudioBufferList *data) {
    if (!atomic_load_explicit(&sg_on, memory_order_relaxed)) return noErr;
    if (!(*flags & kAudioUnitRenderAction_PostRender) || bus != 0 || !data || !data->mNumberBuffers || !frames) return noErr;
    uint64_t layout = atomic_load_explicit(&sg_layout, memory_order_relaxed);
    UInt32 formatFlags = (UInt32)layout, channels = (UInt32)(layout >> 32) & 0xffff, bytes = (UInt32)(layout >> 48);
    uint64_t rateBits = atomic_load_explicit(&sg_rateBits, memory_order_relaxed);
    double rate;
    memcpy(&rate, &rateBits, sizeof rate);
    if ((bytes != 2 && bytes != 4) || channels < 1 || rate <= 0) return noErr;
    // Silence (a gap between songs, a quiet intro) goes in as zeros, so the bars fall instead of holding their
    // last height until sound comes back.
    if (*flags & kAudioUnitRenderAction_OutputIsSilence) {
        memset(sg_mono, 0, sizeof sg_mono);
        for (UInt32 done = 0; done < frames; done += kMono) SGRSpectrumFeed(sg_mono, MIN(frames - done, (UInt32)kMono), rate);
        return noErr;
    }
    BOOL isFloat = (formatFlags & kAudioFormatFlagIsFloat) != 0, split = (formatFlags & kAudioFormatFlagIsNonInterleaved) != 0;
    UInt32 fraction = (formatFlags & kLinearPCMFormatFlagsSampleFractionMask) >> kLinearPCMFormatFlagsSampleFractionShift;
    BOOL fits = split ? data->mNumberBuffers == channels : data->mNumberBuffers == 1 && data->mBuffers[0].mNumberChannels == channels;
    for (UInt32 b = 0; fits && b < data->mNumberBuffers; b++) {
        fits = data->mBuffers[b].mData && data->mBuffers[b].mDataByteSize == frames * bytes * (split ? 1 : channels);
    }
    if (!fits) return noErr;
    const void *left = data->mBuffers[0].mData, *right = split && channels > 1 ? data->mBuffers[1].mData : left;
    UInt32 stride = split ? 1 : channels, rightOffset = !split && channels > 1 ? 1 : 0;
    for (UInt32 done = 0; done < frames;) {
        UInt32 count = MIN(frames - done, (UInt32)kMono);
        for (UInt32 i = 0; i < count; i++) {
            UInt32 at = (done + i) * stride;
            sg_mono[i] = 0.5f * (sampleAt(left, at, bytes, isFloat, fraction) + sampleAt(right, at + rightOffset, bytes, isFloat, fraction));
        }
        SGRSpectrumFeed(sg_mono, count, rate);
        done += count;
    }
    return noErr;
}

// The output side's format (the hardware's), as Music Haptics reads it; one it cannot read leaves the buffers alone.
static void readFormat(AudioUnit unit) {
    AudioStreamBasicDescription format = {0};
    UInt32 size = sizeof format;
    OSStatus status = AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, &size);
    UInt32 bytes = format.mBitsPerChannel / 8;
    BOOL takes = status == noErr && format.mFormatID == kAudioFormatLinearPCM && format.mSampleRate > 0 && format.mChannelsPerFrame >= 1
                 && (bytes == 2 || bytes == 4) && ((format.mFormatFlags & kAudioFormatFlagIsFloat) || (format.mFormatFlags & kAudioFormatFlagIsSignedInteger));
    if (!takes) {
        atomic_store(&sg_layout, 0);
        return;
    }
    uint64_t bits;
    double rate = format.mSampleRate;
    memcpy(&bits, &rate, sizeof bits);
    atomic_store(&sg_rateBits, bits);
    atomic_store(&sg_layout, (uint64_t)format.mFormatFlags | (uint64_t)(format.mChannelsPerFrame & 0xffff) << 32 | (uint64_t)bytes << 48);
}

// In the background nothing can be seen, so the FFT stops whoever still listens: a visualiser whose drawing has stopped
// (display links don't fire off screen) used to keep it running on the audio thread as long as the screen was locked.
static BOOL sg_background;

static void apply(void) { atomic_store(&sg_on, sg_listeners > 0 && !sg_background); }

void SGRSpectrumListen(BOOL listen) {
    if (listen) {
        if (sg_listeners++ == 0) SGRSpectrumPrepare();
    } else if (sg_listeners) {
        sg_listeners--;
    }
    apply();
}

// Trace "pause": how long the sound goes on after a pause is asked (the state's own lag: Shared/Player/PlayerState.x).
static void traceSoundEnd(void) {
    CFTimeInterval start = CACurrentMediaTime();
    __block CFTimeInterval last = 0;
    SGRSpectrumListen(YES);
    for (int i = 1; i <= 60; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            float bands[SGRSpectrumBands], loudest = -100;
            static uint64_t seen;
            uint64_t generation = SGRSpectrumRead(bands);
            for (int b = 0; b < SGRSpectrumBands; b++) loudest = MAX(loudest, bands[b]);
            if (generation != seen && loudest > -75) last = CACurrentMediaTime() - start;
            seen = generation;
            if (i < 60) return;
            SGTrace(@"pause", @"the last sound left Spotify %.0f ms after the pause was asked", last * 1000);
            SGRSpectrumListen(NO);
        });
    }
}

static void listenForBar(BOOL listen) { SGRSpectrumListen(listen); }
static uint64_t readForBar(float *levels, int count) {
    float bands[SGRSpectrumBands];
    uint64_t generation = SGRSpectrumRead(bands);
    for (int i = 0; i < count && i < SGRSpectrumBands; i++) levels[i] = bands[i];
    return generation;
}

__attribute__((constructor)) static void startSpectrumTap(void) {
    if (!SGRedesignedUI()) return;
    static const SGAudioProcessor processor = {readFormat, rendered};
    if (!SGAudioPipelineRegister(SGAudioStageSpectrum, &processor)) {
        SGLog(@"spectrum: Spotify's output cannot be reached; the visualisers stay still");
        return;
    }
    SGComponentsSetLevels(listenForBar, readForBar, SGRSpectrumBands);
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            sg_background = note.name == UIApplicationDidEnterBackgroundNotification;
            apply();
        }];
    }
    if (!SGTraceOn(@"pause")) return;
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerAskedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if ([note.object boolValue]) traceSoundEnd();
    }];
}
