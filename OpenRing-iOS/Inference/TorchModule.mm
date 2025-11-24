//
//  TorchModule.mm
//  OpenRing-iOS
//
//  Objective-C++ implementation for LibTorch-Lite
//

#import "TorchModule.h"
#import <LibTorch/LibTorch.h>

// TorchTensor implementation
@implementation TorchTensor {
    torch::Tensor _tensor;
}

- (instancetype)initWithTensor:(const torch::Tensor &)tensor {
    self = [super init];
    if (self) {
        _tensor = tensor;
    }
    return self;
}

- (torch::Tensor)tensor {
    return _tensor;
}

- (float)floatValue {
    // Support either scalar or last-step output (align with Android line 689-691)
    auto numel = _tensor.numel();
    if (numel == 0) {
        return 0.0f;  // Empty tensor
    } else if (numel == 1) {
        return _tensor.item<float>();  // Scalar tensor
    } else {
        // Multi-element tensor: return last element (like Android arr[arr.length - 1])
        float* data = _tensor.data_ptr<float>();
        return data[numel - 1];
    }
}

- (NSInteger)numel {
    return _tensor.numel();
}

- (float *)dataPtr {
    return _tensor.data_ptr<float>();
}

+ (nullable instancetype)tensorWithData:(NSArray<NSNumber *> *)data shape:(NSArray<NSNumber *> *)shape {
    try {
        // Convert NSArray to std::vector
        std::vector<float> dataVec;
        dataVec.reserve(data.count);
        for (NSNumber *num in data) {
            dataVec.push_back(num.floatValue);
        }

        // Convert shape NSArray to std::vector
        std::vector<int64_t> shapeVec;
        shapeVec.reserve(shape.count);
        for (NSNumber *num in shape) {
            shapeVec.push_back(num.longLongValue);
        }

        // Create tensor
        auto tensor = torch::from_blob(dataVec.data(), shapeVec).clone();

        TorchTensor *torchTensor = [[TorchTensor alloc] initWithTensor:tensor];
        return torchTensor;
    } catch (const std::exception &exception) {
        NSLog(@"Error creating tensor: %s", exception.what());
        return nil;
    }
}

@end

// TorchModule implementation
@implementation TorchModule {
    torch::jit::script::Module _impl;
}

- (nullable instancetype)initWithFileAtPath:(NSString *)filePath {
    self = [super init];
    if (self) {
        try {
            NSLog(@"[TorchModule] Attempting to load model from: %@", filePath);

            // Check file exists
            if (![[NSFileManager defaultManager] fileExistsAtPath:filePath]) {
                NSLog(@"[TorchModule] ERROR: File does not exist at path: %@", filePath);
                return nil;
            }

            // Check file size
            NSError *error = nil;
            NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:filePath error:&error];
            if (error) {
                NSLog(@"[TorchModule] ERROR: Cannot get file attributes: %@", error.localizedDescription);
                return nil;
            }
            unsigned long long fileSize = [attrs fileSize];
            NSLog(@"[TorchModule] File size: %llu bytes", fileSize);

            if (fileSize == 0) {
                NSLog(@"[TorchModule] ERROR: File is empty (0 bytes)");
                return nil;
            }

            // Attempt to load model using standard load (not mobile-specific)
            _impl = torch::jit::load(filePath.UTF8String);

            NSLog(@"[TorchModule] ✅ Successfully loaded model");
        } catch (const c10::Error &error) {
            // PyTorch specific error
            NSLog(@"[TorchModule] ❌ PyTorch Error: %s", error.what());
            NSLog(@"[TorchModule] Error type: c10::Error");
            return nil;
        } catch (const std::exception &exception) {
            // Standard C++ exception
            NSLog(@"[TorchModule] ❌ Exception: %s", exception.what());
            NSLog(@"[TorchModule] Exception type: %s", typeid(exception).name());
            return nil;
        } catch (...) {
            // Unknown exception
            NSLog(@"[TorchModule] ❌ Unknown exception occurred");
            return nil;
        }
    }
    return self;
}

- (nullable NSArray<TorchTensor *> *)forward:(NSArray<TorchTensor *> *)inputs {
    try {
        // Convert NSArray of TorchTensor to std::vector of torch::jit::IValue
        std::vector<torch::jit::IValue> inputVec;
        inputVec.reserve(inputs.count);

        for (TorchTensor *torchTensor in inputs) {
            inputVec.push_back([torchTensor tensor]);
        }

        // Run inference
        auto output = _impl.forward(inputVec);

        // Convert output to NSArray of TorchTensor
        NSMutableArray *result = [NSMutableArray array];

        if (output.isTensor()) {
            TorchTensor *outTensor = [[TorchTensor alloc] initWithTensor:output.toTensor()];
            [result addObject:outTensor];
        } else if (output.isTuple()) {
            auto elements = output.toTuple()->elements();
            for (const auto &elem : elements) {
                if (elem.isTensor()) {
                    TorchTensor *outTensor = [[TorchTensor alloc] initWithTensor:elem.toTensor()];
                    [result addObject:outTensor];
                }
            }
        }

        return result;
    } catch (const std::exception &exception) {
        NSLog(@"Error during inference: %s", exception.what());
        return nil;
    }
}

@end
