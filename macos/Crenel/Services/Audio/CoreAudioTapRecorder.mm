#import "CoreAudioTapRecorder.h"

#import <AudioToolbox/ExtendedAudioFile.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <algorithm>
#import <atomic>
#import <cmath>
#import <unistd.h>

namespace {

constexpr AudioObjectPropertyAddress PropertyAddress(
    AudioObjectPropertySelector selector,
    AudioObjectPropertyScope scope = kAudioObjectPropertyScopeGlobal,
    AudioObjectPropertyElement element = kAudioObjectPropertyElementMain
) noexcept {
    return { selector, scope, element };
}

// One writer (the audio thread), one reader. The array is part of the recorder's own
// allocation, so the audio thread only copies into it. When the reader falls behind, new
// samples are skipped; the file is written from Core Audio's buffers and never from here.
struct MonitorRing {
    static constexpr UInt64 capacity = 1 << 18;
    std::atomic<bool> isOn{false};
    std::atomic<UInt64> written{0};
    std::atomic<UInt64> read{0};
    float samples[capacity] = {};
};

struct RecorderState {
    AudioObjectID tapID = kAudioObjectUnknown;
    AudioObjectID aggregateDeviceID = kAudioObjectUnknown;
    AudioDeviceIOProcID ioProcID = nullptr;
    ExtAudioFileRef audioFile = nullptr;
    AudioStreamBasicDescription clientFormat = {};
    std::atomic<UInt64> resumeAfter{0};
    std::atomic<float> currentLevel;
    std::atomic<double> firstSampleTime;
    std::atomic<double> lastSampleTime;
    std::atomic<bool> hasCapturedAudio;
    std::atomic<UInt64> capturedFrameCount;
    std::atomic<bool> hasWriteError;
    bool isRunning = false;
    MonitorRing monitor;
    __strong NSURL *outputURL = nil;

    RecorderState()
        : currentLevel(0),
          firstSampleTime(-1),
          lastSampleTime(-1),
          hasCapturedAudio(false),
          capturedFrameCount(0),
          hasWriteError(false) {}
};

NSError *RecorderError(OSStatus status, NSString *message) {
    return [NSError errorWithDomain:NSOSStatusErrorDomain
                               code:status
                           userInfo:@{ NSLocalizedDescriptionKey: message }];
}

OSStatus ReadTapProperty(
    AudioObjectID tapID,
    AudioObjectPropertySelector selector,
    void *value,
    UInt32 size
) {
    auto address = PropertyAddress(selector);
    return AudioObjectGetPropertyData(tapID, &address, 0, nullptr, &size, value);
}

AudioObjectID CurrentProcessAudioObject() {
    pid_t processID = getpid();
    AudioObjectID processObject = kAudioObjectUnknown;
    UInt32 propertySize = sizeof(processObject);
    auto address = PropertyAddress(kAudioHardwarePropertyTranslatePIDToProcessObject);
    AudioObjectGetPropertyData(
        kAudioObjectSystemObject,
        &address,
        sizeof(processID),
        &processID,
        &propertySize,
        &processObject
    );
    return processObject;
}

void UpdateLevel(RecorderState *state, const AudioBufferList *inputData) noexcept {
    if ((state->clientFormat.mFormatFlags & kAudioFormatFlagIsFloat) == 0) {
        return;
    }

    double sum = 0;
    UInt64 sampleCount = 0;
    for (UInt32 bufferIndex = 0; bufferIndex < inputData->mNumberBuffers; ++bufferIndex) {
        const AudioBuffer &buffer = inputData->mBuffers[bufferIndex];
        if (buffer.mData == nullptr) {
            continue;
        }
        const auto count = buffer.mDataByteSize / sizeof(Float32);
        const auto *samples = static_cast<const Float32 *>(buffer.mData);
        for (UInt32 sampleIndex = 0; sampleIndex < count; ++sampleIndex) {
            const auto sample = samples[sampleIndex];
            sum += sample * sample;
        }
        sampleCount += count;
    }

    if (sampleCount == 0 || !std::isfinite(sum)) {
        return;
    }
    const auto rms = std::sqrt(sum / static_cast<double>(sampleCount));
    if (!std::isfinite(rms)) {
        return;
    }
    const auto decibels = 20.0 * std::log10(std::max(rms, 0.00001));
    const auto normalizedLevel = std::min(std::max((decibels + 60.0) / 60.0, 0.0), 1.0);
    state->currentLevel.store(
        static_cast<float>(normalizedLevel),
        std::memory_order_relaxed
    );
}

void CopyToMonitor(RecorderState *state, const AudioBufferList *input, UInt32 frames, bool planar) noexcept {
    auto &ring = state->monitor;
    if (!ring.isOn.load(std::memory_order_acquire) ||
        (state->clientFormat.mFormatFlags & kAudioFormatFlagIsFloat) == 0 ||
        state->clientFormat.mBitsPerChannel != 32) {
        return;
    }
    const auto written = ring.written.load(std::memory_order_relaxed);
    if (written - ring.read.load(std::memory_order_acquire) + frames > MonitorRing::capacity) {
        return;
    }
    const UInt32 channels = state->clientFormat.mChannelsPerFrame;
    for (UInt32 frame = 0; frame < frames; ++frame) {
        float sum = 0;
        for (UInt32 channel = 0; channel < channels; ++channel) {
            sum += planar
                ? static_cast<const float *>(input->mBuffers[channel].mData)[frame]
                : static_cast<const float *>(input->mBuffers[0].mData)[frame * channels + channel];
        }
        ring.samples[(written + frame) & (MonitorRing::capacity - 1)] = sum / static_cast<float>(channels);
    }
    ring.written.store(written + frames, std::memory_order_release);
}

OSStatus AudioInputCallback(
    AudioObjectID,
    const AudioTimeStamp *,
    const AudioBufferList *inputData,
    const AudioTimeStamp *inputTime,
    AudioBufferList *,
    const AudioTimeStamp *,
    void *clientData
) noexcept {
    auto *state = static_cast<RecorderState *>(clientData);
    if (state == nullptr || inputData == nullptr || inputData->mNumberBuffers == 0) {
        return kAudioHardwareNoError;
    }

    const auto bytesPerFrame = state->clientFormat.mBytesPerFrame;
    if (bytesPerFrame == 0) {
        return kAudioHardwareNoError;
    }
    // A device switch can deliver an empty or incompatible buffer list before
    // the new tap is ready. Never pass that layout to the previous file writer.
    const auto channels = state->clientFormat.mChannelsPerFrame;
    const bool planar = (state->clientFormat.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0;
    if (inputData->mNumberBuffers != (planar ? channels : 1)) {
        return kAudioHardwareNoError;
    }
    const auto bytes = inputData->mBuffers[0].mDataByteSize;
    for (UInt32 i = 0; i < inputData->mNumberBuffers; ++i) {
        const auto &buffer = inputData->mBuffers[i];
        if (buffer.mData == nullptr || buffer.mDataByteSize != bytes ||
            buffer.mNumberChannels != (planar ? 1 : channels)) {
            return kAudioHardwareNoError;
        }
    }
    const auto frameCount = bytes / bytesPerFrame;
    if (frameCount == 0 || bytes % bytesPerFrame != 0) {
        return kAudioHardwareNoError;
    }

    const auto hostTime = inputTime != nullptr && (inputTime->mFlags & kAudioTimeStampHostTimeValid)
        ? inputTime->mHostTime : AudioGetCurrentHostTime();
    const bool paused = hostTime <= state->resumeAfter.load(std::memory_order_acquire);
    {
        const auto seconds = static_cast<double>(AudioConvertHostTimeToNanos(hostTime))
            / 1'000'000'000.0;
        if (state->firstSampleTime.load(std::memory_order_relaxed) < 0) {
            state->firstSampleTime.store(seconds, std::memory_order_relaxed);
        }
        const auto duration = state->clientFormat.mSampleRate > 0
            ? static_cast<double>(frameCount) / state->clientFormat.mSampleRate
            : 0;
        state->lastSampleTime.store(seconds + duration, std::memory_order_relaxed);
    }
    state->hasCapturedAudio.store(true, std::memory_order_relaxed);
    state->capturedFrameCount.fetch_add(frameCount, std::memory_order_relaxed);
    OSStatus status;
    if (paused) {
        // Stereo tap, interleaved or planar. Never mutate Core Audio's buffers,
        // allocate, or wait on the real-time thread. Keep the shared timeline.
        static UInt8 silence[65536] = {};
        if (bytes > sizeof(silence) || inputData->mNumberBuffers > 2) {
            state->hasWriteError.store(true, std::memory_order_relaxed);
            return kAudioHardwareNoError;
        }
        alignas(AudioBufferList) UInt8 listStorage[sizeof(AudioBufferList) + sizeof(AudioBuffer)] = {};
        auto *list = reinterpret_cast<AudioBufferList *>(listStorage);
        list->mNumberBuffers = inputData->mNumberBuffers;
        for (UInt32 i = 0; i < inputData->mNumberBuffers; ++i) {
            list->mBuffers[i] = AudioBuffer{inputData->mBuffers[i].mNumberChannels, bytes, silence};
        }
        state->currentLevel.store(0, std::memory_order_relaxed);
        status = ExtAudioFileWriteAsync(state->audioFile, frameCount, list);
    } else {
        UpdateLevel(state, inputData);
        status = ExtAudioFileWriteAsync(state->audioFile, frameCount, inputData);
        CopyToMonitor(state, inputData, frameCount, planar);
    }
    if (status != kAudioHardwareNoError) {
        state->hasWriteError.store(true, std::memory_order_relaxed);
    }
    return kAudioHardwareNoError;
}

OSStatus DestroyCaptureResources(RecorderState *state, bool removeOutput) {
    OSStatus disposeStatus = kAudioHardwareNoError;
    if (state->isRunning && state->aggregateDeviceID != kAudioObjectUnknown) {
        AudioDeviceStop(state->aggregateDeviceID, state->ioProcID);
        state->isRunning = false;
    }
    if (state->ioProcID != nullptr && state->aggregateDeviceID != kAudioObjectUnknown) {
        AudioDeviceDestroyIOProcID(state->aggregateDeviceID, state->ioProcID);
        state->ioProcID = nullptr;
    }
    if (state->audioFile != nullptr) {
        disposeStatus = ExtAudioFileDispose(state->audioFile);
        state->audioFile = nullptr;
    }
    if (state->aggregateDeviceID != kAudioObjectUnknown) {
        AudioHardwareDestroyAggregateDevice(state->aggregateDeviceID);
        state->aggregateDeviceID = kAudioObjectUnknown;
    }
    if (state->tapID != kAudioObjectUnknown) {
        AudioHardwareDestroyProcessTap(state->tapID);
        state->tapID = kAudioObjectUnknown;
    }
    if (removeOutput && state->outputURL != nil) {
        [NSFileManager.defaultManager removeItemAtURL:state->outputURL error:nil];
    }
    return disposeStatus;
}

} // namespace

@implementation CoreAudioTapRecorder {
    RecorderState *_state;
}

- (instancetype)init {
    self = [super init];
    if (self != nil) {
        _state = new RecorderState();
    }
    return self;
}

- (void)dealloc {
    DestroyCaptureResources(_state, false);
    delete _state;
}

- (void)setCapturePaused:(BOOL)paused {
    // Reject callbacks captured before resume even if delivered afterwards.
    _state->resumeAfter.store(paused ? UINT64_MAX : AudioGetCurrentHostTime(), std::memory_order_release);
}

- (double)sampleRate {
    return _state->clientFormat.mSampleRate;
}

- (void)setMonitoring:(BOOL)monitoring {
    _state->monitor.isOn.store(monitoring, std::memory_order_release);
}

- (NSUInteger)readMonitorInto:(float *)samples maximum:(NSUInteger)maximum {
    auto &ring = _state->monitor;
    const auto read = ring.read.load(std::memory_order_relaxed);
    const auto count = std::min<UInt64>(ring.written.load(std::memory_order_acquire) - read, maximum);
    for (UInt64 index = 0; index < count; ++index) {
        samples[index] = ring.samples[(read + index) & (MonitorRing::capacity - 1)];
    }
    ring.read.store(read + count, std::memory_order_release);
    return static_cast<NSUInteger>(count);
}

- (float)currentLevel {
    return _state->currentLevel.load(std::memory_order_relaxed);
}

- (NSTimeInterval)firstSampleTime {
    return _state->firstSampleTime.load(std::memory_order_relaxed);
}

- (NSTimeInterval)lastSampleTime {
    return _state->lastSampleTime.load(std::memory_order_relaxed);
}

- (BOOL)hasCapturedAudio {
    return _state->hasCapturedAudio.load(std::memory_order_relaxed);
}

- (unsigned long long)capturedFrameCount {
    return _state->capturedFrameCount.load(std::memory_order_relaxed);
}

- (BOOL)hasWriteError {
    return _state->hasWriteError.load(std::memory_order_relaxed);
}

- (BOOL)prepareWithOutputURL:(NSURL *)outputURL error:(NSError **)error {
    const auto ownProcess = CurrentProcessAudioObject();
    NSArray<NSNumber *> *excludedProcesses = ownProcess == kAudioObjectUnknown
        ? @[]
        : @[ @(ownProcess) ];
    CATapDescription *tapDescription =
        [[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:excludedProcesses];
    return [self prepareWithOutputURL:outputURL tapDescription:tapDescription error:error];
}

- (BOOL)prepareWithOutputURL:(NSURL *)outputURL
    includedProcessObjectIDs:(NSArray<NSNumber *> *)includedProcessObjectIDs
                       error:(NSError **)error {
    if (includedProcessObjectIDs.count == 0) {
        if (error != nullptr) {
            *error = RecorderError(
                kAudioHardwareIllegalOperationError,
                @"No verified process found for meeting audio."
            );
        }
        return NO;
    }
    CATapDescription *tapDescription =
        [[CATapDescription alloc] initStereoMixdownOfProcesses:includedProcessObjectIDs];
    return [self prepareWithOutputURL:outputURL tapDescription:tapDescription error:error];
}

- (BOOL)prepareWithOutputURL:(NSURL *)outputURL
              tapDescription:(CATapDescription *)tapDescription
                       error:(NSError **)error {
    DestroyCaptureResources(_state, true);
    _state->outputURL = outputURL;
    _state->currentLevel.store(0, std::memory_order_relaxed);
    _state->firstSampleTime.store(-1, std::memory_order_relaxed);
    _state->lastSampleTime.store(-1, std::memory_order_relaxed);
    _state->hasCapturedAudio.store(false, std::memory_order_relaxed);
    _state->capturedFrameCount.store(0, std::memory_order_relaxed);
    _state->hasWriteError.store(false, std::memory_order_relaxed);
    _state->resumeAfter.store(0, std::memory_order_release);

    tapDescription.name = @"Crenel System Audio";
    [tapDescription setPrivate:YES];
    tapDescription.muteBehavior = CATapUnmuted;

    OSStatus status = AudioHardwareCreateProcessTap(tapDescription, &_state->tapID);
    if (status != kAudioHardwareNoError) {
        if (error != nullptr) {
            *error = RecorderError(status, @"Couldn’t create the system audio tap.");
        }
        DestroyCaptureResources(_state, true);
        return NO;
    }

    CFStringRef tapUID = nullptr;
    status = ReadTapProperty(_state->tapID, kAudioTapPropertyUID, &tapUID, sizeof(tapUID));
    if (status == kAudioHardwareNoError) {
        status = ReadTapProperty(
            _state->tapID,
            kAudioTapPropertyFormat,
            &_state->clientFormat,
            sizeof(_state->clientFormat)
        );
    }
    if (status != kAudioHardwareNoError || tapUID == nullptr) {
        if (error != nullptr) {
            *error = RecorderError(status, @"Couldn’t read the system audio tap format.");
        }
        if (tapUID != nullptr) {
            CFRelease(tapUID);
        }
        DestroyCaptureResources(_state, true);
        return NO;
    }

    NSDictionary *tapEntry = @{
        @kAudioSubTapUIDKey: (__bridge NSString *)tapUID,
        @kAudioSubTapDriftCompensationKey: @YES
    };
    NSDictionary *aggregateDescription = @{
        @kAudioAggregateDeviceNameKey: @"Crenel Private Audio Tap",
        @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceTapListKey: @[ tapEntry ],
        @kAudioAggregateDeviceIsPrivateKey: @YES
    };
    status = AudioHardwareCreateAggregateDevice(
        (__bridge CFDictionaryRef)aggregateDescription,
        &_state->aggregateDeviceID
    );
    CFRelease(tapUID);
    if (status != kAudioHardwareNoError) {
        if (error != nullptr) {
            *error = RecorderError(status, @"Couldn’t create the system audio aggregate device.");
        }
        DestroyCaptureResources(_state, true);
        return NO;
    }

    // Always encode AAC at 48 kHz so high-sample-rate DACs (176.4/192/384 kHz)
    // are cleanly resampled by ExtAudioFile instead of rejected by AAC-LC.
    AudioStreamBasicDescription fileFormat = {};
    fileFormat.mSampleRate = 48000.0;
    fileFormat.mFormatID = kAudioFormatMPEG4AAC;
    fileFormat.mFramesPerPacket = 1024;
    fileFormat.mChannelsPerFrame = _state->clientFormat.mChannelsPerFrame;
    status = ExtAudioFileCreateWithURL(
        (__bridge CFURLRef)outputURL,
        kAudioFileM4AType,
        &fileFormat,
        nullptr,
        kAudioFileFlags_EraseFile,
        &_state->audioFile
    );
    if (status == kAudioHardwareNoError) {
        status = ExtAudioFileSetProperty(
            _state->audioFile,
            kExtAudioFileProperty_ClientDataFormat,
            sizeof(_state->clientFormat),
            &_state->clientFormat
        );
    }
    if (status == kAudioHardwareNoError) {
        status = ExtAudioFileWriteAsync(_state->audioFile, 0, nullptr);
    }
    if (status == kAudioHardwareNoError) {
        status = AudioDeviceCreateIOProcID(
            _state->aggregateDeviceID,
            AudioInputCallback,
            _state,
            &_state->ioProcID
        );
    }
    if (status != kAudioHardwareNoError) {
        if (error != nullptr) {
            *error = RecorderError(status, @"Couldn’t prepare the system audio file.");
        }
        DestroyCaptureResources(_state, true);
        return NO;
    }
    return YES;
}

- (BOOL)startWithError:(NSError **)error {
    if (_state->aggregateDeviceID == kAudioObjectUnknown || _state->ioProcID == nullptr) {
        if (error != nullptr) {
            *error = RecorderError(kAudioHardwareNotRunningError, @"System audio isn’t ready.");
        }
        return NO;
    }

    const OSStatus status = AudioDeviceStart(_state->aggregateDeviceID, _state->ioProcID);
    if (status != kAudioHardwareNoError) {
        if (error != nullptr) {
            *error = RecorderError(status, @"Couldn’t start system audio recording.");
        }
        return NO;
    }
    _state->isRunning = true;
    return YES;
}

- (BOOL)stopWithError:(NSError **)error {
    OSStatus status = kAudioHardwareNoError;
    if (_state->isRunning) {
        status = AudioDeviceStop(_state->aggregateDeviceID, _state->ioProcID);
        _state->isRunning = false;
    }
    const OSStatus disposeStatus = DestroyCaptureResources(_state, false);
    if (status == kAudioHardwareNoError && disposeStatus != kAudioHardwareNoError) {
        _state->hasWriteError.store(true, std::memory_order_relaxed);
        status = disposeStatus;
    }
    if (status != kAudioHardwareNoError) {
        if (error != nullptr) {
            *error = RecorderError(status, @"Couldn’t stop system audio recording.");
        }
        return NO;
    }
    return YES;
}

- (void)cancel {
    DestroyCaptureResources(_state, true);
}

@end
