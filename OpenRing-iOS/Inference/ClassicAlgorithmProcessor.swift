//
//  ClassicAlgorithmProcessor.swift
//  OpenRing-iOS
//
//  完全对齐Android ClassicAlgorithmProcessor.java
//  实现FFT和Peak detection算法用于HR和RR估计
//

import Foundation
import Accelerate

/// Classic Algorithm Processor for Vital Signs
/// Implements FFT and Peak detection algorithms for HR and RR estimation
class ClassicAlgorithmProcessor {

    // MARK: - Constants

    // Heart Rate constraints (对齐Android line 14-18)
    private static let MIN_HR_BPM: Float = 40.0
    private static let MAX_HR_BPM: Float = 200.0
    private static let MIN_HR_HZ: Float = MIN_HR_BPM / 60.0  // 0.67 Hz
    private static let MAX_HR_HZ: Float = MAX_HR_BPM / 60.0  // 3.33 Hz

    // Respiratory Rate constraints (对齐Android line 20-24)
    private static let MIN_RR_BPM: Float = 8.0
    private static let MAX_RR_BPM: Float = 30.0
    private static let MIN_RR_HZ: Float = MIN_RR_BPM / 60.0  // 0.133 Hz
    private static let MAX_RR_HZ: Float = MAX_RR_BPM / 60.0  // 0.5 Hz

    // Welch's method parameters (对齐Android line 26-28)
    private static let WELCH_SEGMENT_SIZE = 512  // FFT segment size (must be power of 2)
    private static let WELCH_OVERLAP_RATIO: Float = 0.5  // 50% overlap

    // MARK: - Complex Number Class (对齐Android line 33-59)

    struct Complex {
        var real: Double
        var imag: Double

        init(_ real: Double, _ imag: Double) {
            self.real = real
            self.imag = imag
        }

        func add(_ other: Complex) -> Complex {
            return Complex(self.real + other.real, self.imag + other.imag)
        }

        func subtract(_ other: Complex) -> Complex {
            return Complex(self.real - other.real, self.imag - other.imag)
        }

        func multiply(_ other: Complex) -> Complex {
            let r = self.real * other.real - self.imag * other.imag
            let i = self.real * other.imag + self.imag * other.real
            return Complex(r, i)
        }

        func magnitude() -> Double {
            return sqrt(real * real + imag * imag)
        }
    }

    // MARK: - Welch Result (对齐Android line 64-72)

    struct WelchResult {
        var frequencies: [Double]  // Frequency bins (Hz)
        var psd: [Double]          // Power spectral density
    }

    // MARK: - HR Estimation (对齐Android line 81-127)

    /// Estimate Heart Rate using Peak Detection (HR_PEAK)
    ///
    /// - Parameters:
    ///   - irSignal: IR channel signal (already filtered and normalized)
    ///   - sampleRate: Sampling rate in Hz
    /// - Returns: Estimated heart rate in BPM, or NaN if detection fails
    static func estimateHrByPeak(_ irSignal: [Float], sampleRate: Int) -> Float {
        do {
            // Detect peaks with adaptive threshold (对齐Android line 86)
            let peaks = detectPeaks(irSignal, thresholdRatio: 0.0, sampleRate: sampleRate, minIntervalSec: 0.4)

            if peaks.count < 2 {
                print("ClassicAlgo: HR_PEAK: Insufficient peaks detected (\(peaks.count))")
                return Float.nan
            }

            // Calculate inter-peak intervals (对齐Android line 94-101)
            var intervals: [Double] = []
            for i in 1..<peaks.count {
                let interval = Double(peaks[i] - peaks[i-1]) / Double(sampleRate)
                // Filter physiologically plausible intervals (40-200 BPM range)
                if interval >= 0.3 && interval <= 1.5 {
                    intervals.append(interval)
                }
            }

            if intervals.isEmpty {
                print("ClassicAlgo: HR_PEAK: No valid intervals found")
                return Float.nan
            }

            // Use median interval for robustness (对齐Android line 109-111)
            intervals.sort()
            let medianInterval = intervals[intervals.count / 2]
            let heartRate = Float(60.0 / medianInterval)

            // Validate result (对齐Android line 114-121)
            if heartRate >= MIN_HR_BPM && heartRate <= MAX_HR_BPM {
                print(String(format: "ClassicAlgo: HR_PEAK: %.1f BPM (peaks: %d, intervals: %d)",
                            heartRate, peaks.count, intervals.count))
                return heartRate
            } else {
                print(String(format: "ClassicAlgo: HR_PEAK: %.1f BPM out of range", heartRate))
                return Float.nan
            }

        } catch {
            print("ClassicAlgo: HR_PEAK: Error - \(error)")
            return Float.nan
        }
    }

    /// Estimate Heart Rate using FFT (HR_FFT)
    ///
    /// - Parameters:
    ///   - irSignal: IR channel signal (already filtered and normalized)
    ///   - sampleRate: Sampling rate in Hz
    /// - Returns: Estimated heart rate in BPM, or NaN if detection fails
    static func estimateHrByFFT(_ irSignal: [Float], sampleRate: Int) -> Float {
        do {
            let dominantFreq = estimateDominantFreqFFT(irSignal, sampleRate: sampleRate,
                                                      minFreq: MIN_HR_HZ, maxFreq: MAX_HR_HZ)

            if dominantFreq.isNaN {
                print("ClassicAlgo: HR_FFT: No dominant frequency found")
                return Float.nan
            }

            // Convert to BPM (对齐Android line 146)
            let heartRate = dominantFreq * 60.0

            print(String(format: "ClassicAlgo: HR_FFT: %.1f BPM (freq: %.3f Hz)", heartRate, dominantFreq))
            return heartRate

        } catch {
            print("ClassicAlgo: HR_FFT: Error - \(error)")
            return Float.nan
        }
    }

    // MARK: - RR Estimation (对齐Android line 164-211)

    /// Estimate Respiratory Rate using Peak Detection (RR_PEAK)
    ///
    /// - Parameters:
    ///   - irSignal: IR channel signal (already filtered with RR filter and normalized)
    ///   - sampleRate: Sampling rate in Hz
    /// - Returns: Estimated respiratory rate in breaths/min, or NaN if detection fails
    static func estimateRrByPeak(_ irSignal: [Float], sampleRate: Int) -> Float {
        do {
            // RR signal has lower amplitude (对齐Android line 169)
            let peaks = detectPeaks(irSignal, thresholdRatio: 0.0, sampleRate: sampleRate, minIntervalSec: 0.0)

            if peaks.count < 2 {
                print("ClassicAlgo: RR_PEAK: Insufficient peaks detected (\(peaks.count))")
                return Float.nan
            }

            // Calculate inter-peak intervals (对齐Android line 177-184)
            var intervals: [Double] = []
            for i in 1..<peaks.count {
                let interval = Double(peaks[i] - peaks[i-1]) / Double(sampleRate)
                // Filter physiologically plausible intervals (2-7.5 seconds for 8-30 brpm)
                if interval >= 2.0 && interval <= 7.5 {
                    intervals.append(interval)
                }
            }

            if intervals.isEmpty {
                print("ClassicAlgo: RR_PEAK: No valid intervals found")
                return Float.nan
            }

            // Use median interval (对齐Android line 192-194)
            intervals.sort()
            let medianInterval = intervals[intervals.count / 2]
            let respiratoryRate = Float(60.0 / medianInterval)

            // Validate result (对齐Android line 197-205)
            if respiratoryRate >= MIN_RR_BPM && respiratoryRate <= MAX_RR_BPM {
                print(String(format: "ClassicAlgo: RR_PEAK: %.1f brpm (peaks: %d, intervals: %d)",
                            respiratoryRate, peaks.count, intervals.count))
                return respiratoryRate
            } else {
                print(String(format: "ClassicAlgo: RR_PEAK: %.1f brpm out of range", respiratoryRate))
                return Float.nan
            }

        } catch {
            print("ClassicAlgo: RR_PEAK: Error - \(error)")
            return Float.nan
        }
    }

    /// Estimate Respiratory Rate using FFT (RR_FFT)
    ///
    /// - Parameters:
    ///   - irSignal: IR channel signal (already filtered with RR filter and normalized)
    ///   - sampleRate: Sampling rate in Hz
    /// - Returns: Estimated respiratory rate in breaths/min, or NaN if detection fails
    static func estimateRrByFFT(_ irSignal: [Float], sampleRate: Int) -> Float {
        do {
            // Use Welch PSD for RR (对齐Android line 223)
            let welch = computeWelchPSD(irSignal, sampleRate: sampleRate, segmentSize: WELCH_SEGMENT_SIZE)
            let dominantFreq = findDominantFrequency(welch, minFreq: MIN_RR_HZ, maxFreq: MAX_RR_HZ)

            if dominantFreq.isNaN {
                print("ClassicAlgo: RR_FFT: No dominant frequency found")
                return Float.nan
            }

            // Convert to breaths per minute (对齐Android line 232)
            let respiratoryRate = dominantFreq * 60.0

            print(String(format: "ClassicAlgo: RR_FFT: %.1f brpm (freq: %.3f Hz)", respiratoryRate, dominantFreq))
            return respiratoryRate

        } catch {
            print("ClassicAlgo: RR_FFT: Error - \(error)")
            return Float.nan
        }
    }

    // MARK: - Helper Methods

    /// Estimate dominant frequency using FFT (对齐Android line 253-304)
    private static func estimateDominantFreqFFT(_ signal: [Float], sampleRate: Int,
                                               minFreq: Float, maxFreq: Float) -> Float {
        guard signal.count >= 4, sampleRate > 0 else {
            return Float.nan
        }

        let n = signal.count

        // Remove DC component (对齐Android line 261-265)
        var mean: Double = 0.0
        for v in signal {
            mean += Double(v)
        }
        mean /= Double(n)

        // Zero-pad to next power of two (对齐Android line 268-279)
        var fftSize = 1
        while fftSize < n {
            fftSize <<= 1
        }

        var input: [Complex] = []
        for i in 0..<n {
            input.append(Complex(Double(signal[i]) - mean, 0.0))
        }
        for _ in n..<fftSize {
            input.append(Complex(0.0, 0.0))
        }

        // Compute FFT (对齐Android line 281)
        let fft = computeFFT(input)

        // Find maximum power in frequency range (对齐Android line 283-297)
        var maxIdx = -1
        var maxPower = -Double.infinity
        let nyquistBin = fftSize / 2

        for k in 0...nyquistBin {
            let freq = Float(k) * Float(sampleRate) / Float(fftSize)
            if freq >= minFreq && freq <= maxFreq {
                let mag = fft[k].magnitude()
                let power = mag * mag
                if power > maxPower {
                    maxPower = power
                    maxIdx = k
                }
            }
        }

        if maxIdx == -1 {
            return Float.nan
        }

        return Float(maxIdx) * Float(sampleRate) / Float(fftSize)
    }

    /// Detect peaks in signal (对齐Android line 315-372)
    private static func detectPeaks(_ signal: [Float], thresholdRatio: Double,
                                   sampleRate: Int, minIntervalSec: Double) -> [Int] {
        var peaks: [Int] = []

        guard signal.count >= 3 else {
            return peaks
        }

        // Find signal range and mean (对齐Android line 323-332)
        var minVal = Float.greatestFiniteMagnitude
        var maxVal = -Float.greatestFiniteMagnitude
        var mean: Double = 0.0

        for val in signal {
            if val < minVal { minVal = val }
            if val > maxVal { maxVal = val }
            mean += Double(val)
        }
        mean /= Double(signal.count)

        // Adaptive threshold (对齐Android line 335)
        let dynamicThreshold = Float(mean + (Double(maxVal) - mean) * thresholdRatio)

        // Minimum distance in samples (对齐Android line 337-340)
        var minDistanceSamples = 0
        if minIntervalSec > 0 && sampleRate > 0 {
            minDistanceSamples = max(1, Int(round(minIntervalSec * Double(sampleRate))))
        }

        // Detect contiguous regions above threshold (对齐Android line 343-371)
        var lastPeakIndex = -minDistanceSamples
        var i = 0

        while i < signal.count {
            if signal[i] >= dynamicThreshold {
                let regionStart = i
                var regionMaxIdx = i
                var regionMaxVal = signal[i]

                var j = i + 1
                while j < signal.count && signal[j] >= dynamicThreshold {
                    if signal[j] > regionMaxVal {
                        regionMaxVal = signal[j]
                        regionMaxIdx = j
                    }
                    j += 1
                }

                // Choose regionMaxIdx as peak
                if minDistanceSamples <= 0 ||
                   peaks.isEmpty ||
                   regionMaxIdx - lastPeakIndex >= minDistanceSamples {
                    peaks.append(regionMaxIdx)
                    lastPeakIndex = regionMaxIdx
                }

                i = j
            } else {
                i += 1
            }
        }

        return peaks
    }

    /// Compute Welch's Power Spectral Density (对齐Android line 383-446)
    private static func computeWelchPSD(_ signal: [Float], sampleRate: Int, segmentSize: Int) -> WelchResult {
        // Validate segment size is power of 2 (对齐Android line 385-387)
        guard (segmentSize & (segmentSize - 1)) == 0 else {
            fatalError("Segment size must be power of 2")
        }

        let overlap = Int(Float(segmentSize) * WELCH_OVERLAP_RATIO)
        let step = segmentSize - overlap

        // Calculate number of segments (对齐Android line 393-399)
        var numSegments = (signal.count - overlap) / step
        var actualSegmentSize = segmentSize
        var actualOverlap = overlap
        var actualStep = step

        if numSegments < 1 {
            numSegments = 1
            actualSegmentSize = signal.count
            actualOverlap = 0
            actualStep = actualSegmentSize
        }

        // Generate Hanning window (对齐Android line 402)
        let window = createHanningWindow(size: actualSegmentSize)

        // Initialize accumulated PSD (对齐Android line 405)
        var psd = [Double](repeating: 0.0, count: actualSegmentSize / 2 + 1)

        // Process each segment (对齐Android line 408-432)
        for seg in 0..<numSegments {
            let start = seg * actualStep
            let end = min(start + actualSegmentSize, signal.count)
            let actualSize = end - start

            // Extract and window the segment
            var segment: [Complex] = []
            for i in 0..<actualSize {
                let windowed = Double(signal[start + i]) * window[i]
                segment.append(Complex(windowed, 0))
            }
            // Zero-pad if necessary
            for _ in actualSize..<actualSegmentSize {
                segment.append(Complex(0, 0))
            }

            // Compute FFT
            let fft = computeFFT(segment)

            // Accumulate power (magnitude squared)
            for i in 0..<psd.count {
                let mag = fft[i].magnitude()
                psd[i] += mag * mag
            }
        }

        // Average across segments (对齐Android line 435-437)
        for i in 0..<psd.count {
            psd[i] /= Double(numSegments)
        }

        // Generate frequency bins (对齐Android line 440-443)
        var frequencies = [Double](repeating: 0.0, count: psd.count)
        for i in 0..<frequencies.count {
            frequencies[i] = Double(i) * Double(sampleRate) / Double(actualSegmentSize)
        }

        return WelchResult(frequencies: frequencies, psd: psd)
    }

    /// Find dominant frequency from Welch PSD (对齐Android line 456-475)
    private static func findDominantFrequency(_ welch: WelchResult, minFreq: Float, maxFreq: Float) -> Float {
        var maxIdx = -1
        var maxPower = -Double.infinity

        for i in 0..<welch.frequencies.count {
            let freq = welch.frequencies[i]
            if freq >= Double(minFreq) && freq <= Double(maxFreq) {
                if welch.psd[i] > maxPower {
                    maxPower = welch.psd[i]
                    maxIdx = i
                }
            }
        }

        if maxIdx == -1 {
            return Float.nan
        }

        return Float(welch.frequencies[maxIdx])
    }

    /// Create Hanning window (对齐Android line 481-487)
    private static func createHanningWindow(size: Int) -> [Double] {
        var window = [Double](repeating: 0.0, count: size)
        for i in 0..<size {
            window[i] = 0.5 * (1.0 - cos(2.0 * Double.pi * Double(i) / Double(size - 1)))
        }
        return window
    }

    /// Compute FFT using Cooley-Tukey algorithm (对齐Android line 496-533)
    private static func computeFFT(_ input: [Complex]) -> [Complex] {
        let n = input.count

        // Base case
        if n == 1 {
            return [input[0]]
        }

        // Ensure n is power of 2
        guard (n & (n - 1)) == 0 else {
            fatalError("FFT size must be power of 2")
        }

        // Divide: split into even and odd indices
        var even: [Complex] = []
        var odd: [Complex] = []
        for i in 0..<(n/2) {
            even.append(input[2 * i])
            odd.append(input[2 * i + 1])
        }

        // Conquer: recursively compute FFT
        let fftEven = computeFFT(even)
        let fftOdd = computeFFT(odd)

        // Combine: apply butterfly operations
        var result = [Complex](repeating: Complex(0, 0), count: n)
        for k in 0..<(n/2) {
            let angle = -2.0 * Double.pi * Double(k) / Double(n)
            let twiddle = Complex(cos(angle), sin(angle))
            let twiddledOdd = twiddle.multiply(fftOdd[k])

            result[k] = fftEven[k].add(twiddledOdd)
            result[k + n/2] = fftEven[k].subtract(twiddledOdd)
        }

        return result
    }
}
