#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CoreAudioTapRecorder : NSObject

@property (nonatomic, readonly) float currentLevel;
@property (nonatomic, readonly) NSTimeInterval firstSampleTime;
@property (nonatomic, readonly) NSTimeInterval lastSampleTime;
@property (nonatomic, readonly) BOOL hasCapturedAudio;
@property (nonatomic, readonly) unsigned long long capturedFrameCount;
@property (nonatomic, readonly) BOOL hasWriteError;
/// The tap's own rate; 0 before `prepare`.
@property (nonatomic, readonly) double sampleRate;

- (BOOL)prepareWithOutputURL:(NSURL *)outputURL
                       error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(prepare(outputURL:));
- (BOOL)prepareWithOutputURL:(NSURL *)outputURL
    includedProcessObjectIDs:(NSArray<NSNumber *> *)includedProcessObjectIDs
                       error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(prepare(outputURL:includedProcessObjectIDs:));
- (BOOL)startWithError:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(start());
- (BOOL)stopWithError:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(stop());
- (void)setCapturePaused:(BOOL)paused NS_SWIFT_NAME(setCapturePaused(_:));
/// Keeps a mono copy of the last seconds for a reader outside the audio thread.
- (void)setMonitoring:(BOOL)monitoring NS_SWIFT_NAME(setMonitoring(_:));
/// Takes what has been copied since the last read. One reader at a time.
- (NSUInteger)readMonitorInto:(float *)samples maximum:(NSUInteger)maximum
    NS_SWIFT_NAME(readMonitor(into:maximum:));
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
