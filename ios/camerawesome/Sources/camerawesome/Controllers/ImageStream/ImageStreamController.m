//
//  ImageStreamController.m
//  camerawesome
//
//  Created by Dimitri Dessus on 17/12/2020.
//

#import "ImageStreamController.h"
#import <Accelerate/Accelerate.h>

@interface ImageStreamController ()
/// YES while a frame is being downscaled on [_scalingQueue].
@property(atomic) BOOL isScaling;
@end

@implementation ImageStreamController {
  dispatch_queue_t _scalingQueue;
}

NSInteger const MaxPendingProcessedImage = 4;
/// Analysis frames are capped to this size on their shorter side. The capture
/// session can run in 1080p / 4K when recording video: a raw 4K BGRA frame
/// weighs 33MB, far too much to push through the Flutter channel several
/// times a second.
size_t const MaxAnalysisShortSide = 720;

- (instancetype)initWithStreamImages:(bool)streamImages {
  self = [super init];
  _streamImages = streamImages;
  _processingImage = 0;
  _scalingQueue = dispatch_queue_create("camerawesome.image_stream.scaling", DISPATCH_QUEUE_SERIAL);
  return self;
}

# pragma mark - Camera Delegates
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection orientation:(UIDeviceOrientation)orientation {
  if (_imageStreamEventSink == nil) {
    return;
  }

  bool shouldFPSGuard = [self fpsGuard];
  bool shouldOverflowCrashingGuard = [self overflowCrashingGuard];

  if (shouldFPSGuard || shouldOverflowCrashingGuard) {
    return;
  }

  CVPixelBufferRef pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
  if (pixelBuffer == NULL) {
    return;
  }

  if ([self shouldDownscale:pixelBuffer]) {
    // Downscale away from the capture queue: this queue also feeds the video
    // writer, and blocking it makes the session drop recorded frames. Only one
    // frame at a time, so we never hold more than one capture buffer.
    if (self.isScaling) {
      return;
    }
    self.isScaling = YES;
    _processingImage++;
    NSString *rotation = [self getInputImageOrientation:orientation];
    CVPixelBufferRetain(pixelBuffer);
    dispatch_async(_scalingQueue, ^{
      NSDictionary *imageBuffer = [self downscaledImageBufferFrom:pixelBuffer rotation:rotation];
      CVPixelBufferRelease(pixelBuffer);
      self.isScaling = NO;
      if (imageBuffer == nil) {
        [self receivedImageFromStream];
        return;
      }
      [self emitImageBuffer:imageBuffer];
    });
    return;
  }

  _processingImage++;

  CVPixelBufferLockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
  
  size_t imageWidth = CVPixelBufferGetWidth(pixelBuffer);
  size_t imageHeight = CVPixelBufferGetHeight(pixelBuffer);
  
  NSMutableArray *planes = [NSMutableArray array];
  
  const Boolean isPlanar = CVPixelBufferIsPlanar(pixelBuffer);
  size_t planeCount;
  if (isPlanar) {
    planeCount = CVPixelBufferGetPlaneCount(pixelBuffer);
  } else {
    planeCount = 1;
  }
  
  for (int i = 0; i < planeCount; i++) {
    void *planeAddress;
    size_t bytesPerRow;
    size_t height;
    size_t width;
    
    if (isPlanar) {
      planeAddress = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, i);
      bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, i);
      height = CVPixelBufferGetHeightOfPlane(pixelBuffer, i);
      width = CVPixelBufferGetWidthOfPlane(pixelBuffer, i);
    } else {
      planeAddress = CVPixelBufferGetBaseAddress(pixelBuffer);
      bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer);
      height = CVPixelBufferGetHeight(pixelBuffer);
      width = CVPixelBufferGetWidth(pixelBuffer);
    }
    
    NSNumber *length = @(bytesPerRow * height);
    NSData *bytes = [NSData dataWithBytes:planeAddress length:length.unsignedIntegerValue];
    
    [planes addObject:@{
      @"bytesPerRow": @(bytesPerRow),
      @"width": @(width),
      @"height": @(height),
      @"bytes": [FlutterStandardTypedData typedDataWithBytes:bytes],
    }];
  }
  
  CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
  
  NSDictionary *imageBuffer = @{
    @"width": [NSNumber numberWithUnsignedLong:imageWidth],
    @"height": [NSNumber numberWithUnsignedLong:imageHeight],
    @"format": @"bgra8888", // TODO: change this dynamically
    @"planes": planes,
    @"rotation": [self getInputImageOrientation:orientation]
  };

  [self emitImageBuffer:imageBuffer];
}

/// Only packed BGRA frames larger than [MaxAnalysisShortSide] are downscaled.
- (BOOL)shouldDownscale:(CVPixelBufferRef)pixelBuffer {
  if (CVPixelBufferIsPlanar(pixelBuffer) || CVPixelBufferGetPixelFormatType(pixelBuffer) != kCVPixelFormatType_32BGRA) {
    return NO;
  }
  size_t shortSide = MIN(CVPixelBufferGetWidth(pixelBuffer), CVPixelBufferGetHeight(pixelBuffer));
  return shortSide > MaxAnalysisShortSide;
}

/// Builds the image map sent to Flutter from a copy of [pixelBuffer] scaled
/// down to [MaxAnalysisShortSide], keeping its aspect ratio.
- (nullable NSDictionary *)downscaledImageBufferFrom:(CVPixelBufferRef)pixelBuffer rotation:(NSString *)rotation {
  if (CVPixelBufferLockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) {
    return nil;
  }
  size_t sourceWidth = CVPixelBufferGetWidth(pixelBuffer);
  size_t sourceHeight = CVPixelBufferGetHeight(pixelBuffer);
  double scale = (double)MaxAnalysisShortSide / (double)MIN(sourceWidth, sourceHeight);
  size_t width = MAX((size_t)1, (size_t)lround(sourceWidth * scale));
  size_t height = MAX((size_t)1, (size_t)lround(sourceHeight * scale));
  size_t bytesPerRow = width * 4;
  NSMutableData *bytes = [NSMutableData dataWithLength:bytesPerRow * height];

  vImage_Buffer source = {
    .data = CVPixelBufferGetBaseAddress(pixelBuffer),
    .height = sourceHeight,
    .width = sourceWidth,
    .rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer),
  };
  vImage_Buffer destination = {
    .data = bytes.mutableBytes,
    .height = height,
    .width = width,
    .rowBytes = bytesPerRow,
  };
  // Channel order doesn't matter for scaling, so the ARGB variant fits BGRA.
  vImage_Error scaleError = vImageScale_ARGB8888(&source, &destination, NULL, kvImageNoFlags);
  CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
  if (scaleError != kvImageNoError) {
    NSLog(@"[camerawesome] analysis frame downscale failed: %ld", (long)scaleError);
    return nil;
  }

  return @{
    @"width": @(width),
    @"height": @(height),
    @"format": @"bgra8888",
    @"planes": @[@{
      @"bytesPerRow": @(bytesPerRow),
      @"width": @(width),
      @"height": @(height),
      @"bytes": [FlutterStandardTypedData typedDataWithBytes:bytes],
    }],
    @"rotation": rotation
  };
}

- (void)emitImageBuffer:(NSDictionary *)imageBuffer {
  dispatch_async(dispatch_get_main_queue(), ^{
    // Guard against teardown races: when the host (Flutter side) tears
    // down the EventChannel mid-stream, `_imageStreamEventSink` is
    // nilled by `onCancelWithArguments:` while frames already queued
    // on the main queue are still in flight. Calling a nil block
    // crashes with EXC_BAD_ACCESS — drop the frame instead.
    FlutterEventSink __strong sink = self->_imageStreamEventSink;
    if (sink != nil) {
      sink(imageBuffer);
    }
  });

}

- (NSString *)getInputImageOrientation:(UIDeviceOrientation)orientation {
  switch (orientation) {
    case UIDeviceOrientationLandscapeLeft:
      return @"rotation90deg";
    case UIDeviceOrientationLandscapeRight:
      return @"rotation270deg";
    case UIDeviceOrientationPortrait:
      return @"rotation0deg";
    case UIDeviceOrientationPortraitUpsideDown:
      return @"rotation180deg";
    default:
      return @"rotation0deg";
  }
}

#pragma mark - Guards

- (bool)fpsGuard {
  // calculate time interval between latest emitted frame
  NSDate *nowDate = [NSDate date];
  NSTimeInterval secondsBetween = [nowDate timeIntervalSinceDate:_latestEmittedFrame];
  
  // fps limit check, ignored if nil or == 0
  if (_maxFramesPerSecond && _maxFramesPerSecond > 0) {
    if (secondsBetween <= (1 / _maxFramesPerSecond)) {
      // skip image because out of time
      return YES;
    }
  }
  
  return NO;
}

- (bool)overflowCrashingGuard {
  // overflow crash prevent condition
  if (_processingImage > MaxPendingProcessedImage) {
    // too many frame are pending processing, skipping...
    // this prevent crashing on older phones like iPhone 6, 7...
    return YES;
  }
  
  return NO;
}

// This is used to know the exact time when the image was received on the Flutter part
- (void)receivedImageFromStream {
  // used for the fps limit condition
  _latestEmittedFrame = [NSDate date];
  
  // used for the overflow prevent crashing condition
  if (_processingImage >= 0) {
    _processingImage--;
  }
}

#pragma mark - Setters

- (void)setImageStreamEventSink:(FlutterEventSink)imageStreamEventSink {
  _imageStreamEventSink = imageStreamEventSink;
}

- (void)setMaxFramesPerSecond:(float)maxFramesPerSecond {
  _maxFramesPerSecond = maxFramesPerSecond;
}

- (void)setStreamImages:(bool)streamImages {
  _streamImages = streamImages;
}

@end
