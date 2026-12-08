//
//  CameraQualities.h
//  camerawesome
//
//  Created by Dimitri Dessus on 24/07/2020.
//

#import <AVFoundation/AVFoundation.h>
#import "Pigeon.h"

NS_ASSUME_NONNULL_BEGIN

@interface CameraQualities : NSObject

+ (AVCaptureSessionPreset)selectVideoCapturePreset:(CGSize)size session:(AVCaptureSession *)session device:(AVCaptureDevice *)device;
+ (AVCaptureSessionPreset)selectVideoCapturePreset:(AVCaptureSession *)session device:(AVCaptureDevice *)device;
/// Session preset matching the requested recording [quality], falling back to
/// the next lower resolution the current session input supports (e.g. a front
/// camera without 4K records in 1080p).
+ (AVCaptureSessionPreset)selectVideoCapturePresetForQuality:(VideoRecordingQuality)quality session:(AVCaptureSession *)session;
+ (CGSize)getSizeForPreset:(NSString *)preset;
+ (NSArray *)captureFormatsForDevice:(AVCaptureDevice *)device;

@end

NS_ASSUME_NONNULL_END
