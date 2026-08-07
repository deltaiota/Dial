import Foundation

public struct ResolveTimecode: Equatable, Sendable {
    public let hours: Int
    public let minutes: Int
    public let seconds: Int
    public let frames: Int
    public let isDropFrame: Bool

    public init?(_ value: String) {
        let separator: Character = value.contains(";") ? ";" : ":"
        let components = value.split(whereSeparator: { $0 == ":" || $0 == ";" })
        guard components.count == 4,
              let hours = Int(components[0]),
              let minutes = Int(components[1]),
              let seconds = Int(components[2]),
              let frames = Int(components[3]),
              (0 ..< 60).contains(minutes),
              (0 ..< 60).contains(seconds)
        else {
            return nil
        }

        self.hours = hours
        self.minutes = minutes
        self.seconds = seconds
        self.frames = frames
        self.isDropFrame = separator == ";"
    }

    public init(frameNumber: Int, frameRate: Double, dropFrame: Bool) {
        let nominalRate = max(1, Int(frameRate.rounded()))
        let clampedFrame = max(0, frameNumber)
        let timecodeFrame: Int

        if dropFrame {
            let droppedPerMinute = max(1, Int((Double(nominalRate) * 0.066666).rounded()))
            let framesPerTenMinutes = nominalRate * 600 - droppedPerMinute * 9
            let framesPerMinute = nominalRate * 60 - droppedPerMinute
            let tenMinuteChunks = clampedFrame / framesPerTenMinutes
            let remainder = clampedFrame % framesPerTenMinutes
            let additionalMinutes = max(0, (remainder - droppedPerMinute) / framesPerMinute)
            let droppedFrames = droppedPerMinute * (tenMinuteChunks * 9 + additionalMinutes)
            timecodeFrame = clampedFrame + droppedFrames
        } else {
            timecodeFrame = clampedFrame
        }

        self.frames = timecodeFrame % nominalRate
        let totalSeconds = timecodeFrame / nominalRate
        self.seconds = totalSeconds % 60
        let totalMinutes = totalSeconds / 60
        self.minutes = totalMinutes % 60
        self.hours = (totalMinutes / 60) % 24
        self.isDropFrame = dropFrame
    }

    public func frameNumber(frameRate: Double) -> Int {
        let nominalRate = max(1, Int(frameRate.rounded()))
        let totalMinutes = hours * 60 + minutes
        var result = ((hours * 3600 + minutes * 60 + seconds) * nominalRate) + frames

        if isDropFrame {
            let droppedPerMinute = max(1, Int((Double(nominalRate) * 0.066666).rounded()))
            result -= droppedPerMinute * (totalMinutes - totalMinutes / 10)
        }

        return result
    }

    public var stringValue: String {
        let separator = isDropFrame ? ";" : ":"
        return String(
            format: "%02d:%02d:%02d%@%02d",
            hours,
            minutes,
            seconds,
            separator,
            frames
        )
    }
}
