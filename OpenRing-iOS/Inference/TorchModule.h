//
//  TorchModule.h
//  OpenRing-iOS
//
//  Objective-C wrapper for LibTorch-Lite
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TorchTensor : NSObject
@property (nonatomic, readonly) float floatValue;
@property (nonatomic, readonly) NSInteger numel;
@property (nonatomic, readonly) float *dataPtr;

+ (nullable instancetype)tensorWithData:(NSArray<NSNumber *> *)data shape:(NSArray<NSNumber *> *)shape;

@end

@interface TorchModule : NSObject

- (nullable instancetype)initWithFileAtPath:(NSString *)filePath;
- (nullable NSArray<TorchTensor *> *)forward:(NSArray<TorchTensor *> *)inputs;

@end

NS_ASSUME_NONNULL_END
