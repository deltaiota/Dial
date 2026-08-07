import Foundation

public struct ResolveTimelineState: Codable, Equatable, Sendable {
    public let resolveVersion: String
    public let page: String
    public let timecode: String
    public let startTimecode: String
    public let frameRate: Double
    public let startFrame: Int
    public let endFrame: Int

    public init(
        resolveVersion: String,
        page: String,
        timecode: String,
        startTimecode: String,
        frameRate: Double,
        startFrame: Int,
        endFrame: Int
    ) {
        self.resolveVersion = resolveVersion
        self.page = page
        self.timecode = timecode
        self.startTimecode = startTimecode
        self.frameRate = frameRate
        self.startFrame = startFrame
        self.endFrame = endFrame
    }

    public var frameRange: ClosedRange<Int>? {
        guard let start = ResolveTimecode(startTimecode), endFrame >= startFrame else { return nil }
        let lowerBound = start.frameNumber(frameRate: frameRate)
        return lowerBound ... (lowerBound + endFrame - startFrame)
    }
}

public struct ResolveSetTimecodeResult: Codable, Equatable, Sendable {
    public let timecode: String
}
