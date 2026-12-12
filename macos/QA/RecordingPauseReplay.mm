// Offline replay of the production I/O callback. No tap or permissions needed.
// xcrun clang++ -std=c++17 -fobjc-arc -framework Foundation -framework CoreAudio -framework AudioToolbox QA/RecordingPauseReplay.mm -o /tmp/pause-replay
#import "../Crenel/Services/Audio/CoreAudioTapRecorder.mm"
#import <AudioToolbox/AudioToolbox.h>
#include <cassert>

int main() {
    @autoreleasepool {
        RecorderState state;
        const auto url = [NSURL fileURLWithPath:[NSTemporaryDirectory()
            stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".caf"]]];
        AudioStreamBasicDescription format = {};
        format.mSampleRate = 48000;
        format.mFormatID = kAudioFormatLinearPCM;
        format.mFormatFlags = kAudioFormatFlagsNativeFloatPacked;
        format.mBytesPerFrame = format.mBytesPerPacket = 8;
        format.mBitsPerChannel = 32;
        format.mFramesPerPacket = 1;
        format.mChannelsPerFrame = 2;
        state.clientFormat = format;
        assert(ExtAudioFileCreateWithURL((__bridge CFURLRef)url, kAudioFileCAFType, &format, nullptr,
                                         kAudioFileFlags_EraseFile, &state.audioFile) == noErr);
        assert(ExtAudioFileWriteAsync(state.audioFile, 0, nullptr) == noErr);
        float pcm[1024];
        std::fill_n(pcm, 1024, 0.5f);
        AudioBufferList input = {1, {{2, sizeof(pcm), pcm}}};
        AudioTimeStamp stamp = {};
        stamp.mFlags = kAudioTimeStampHostTimeValid;
        for (int i = 1; i <= 4; ++i) {
            // normal, paused, late delivery from before Resume, live again
            stamp.mHostTime = i * 100;
            if (i == 2) state.resumeAfter.store(UINT64_MAX);
            if (i == 3) state.resumeAfter.store(350);
            assert(AudioInputCallback(0, nullptr, &input, &stamp, nullptr, nullptr, &state) == noErr);
            assert(pcm[0] == 0.5f);
        }
        assert(ExtAudioFileDispose(state.audioFile) == noErr);
        ExtAudioFileRef file = nullptr;
        assert(ExtAudioFileOpenURL((__bridge CFURLRef)url, &file) == noErr);
        for (int i = 1; i <= 4; ++i) {
            UInt32 frames = 512;
            assert(ExtAudioFileRead(file, &frames, &input) == noErr && frames == 512);
            for (float value : pcm) assert(value == ((i == 2 || i == 3) ? 0.0f : 0.5f));
        }
        ExtAudioFileDispose(file);
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
        puts("PASS: both channels silent during pause and late callback, timeline intact");
    }
}
