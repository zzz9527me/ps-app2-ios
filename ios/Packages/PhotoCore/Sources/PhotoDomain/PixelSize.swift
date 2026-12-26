/// An image extent in whole pixels, before any display scaling.
public struct PixelSize: Sendable, Hashable {
    public let width: Int
    public let height: Int

    public init?(width: Int, height: Int) {
        guard width > 0, height > 0,
              !width.multipliedReportingOverflow(by: height).overflow else {
            return nil
        }
        self.width = width
        self.height = height
    }

    public var pixelCount: Int { width * height }
}
