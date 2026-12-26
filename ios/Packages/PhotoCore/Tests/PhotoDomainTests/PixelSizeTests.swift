import PhotoDomain
import Testing

@Test func validDimensionsKeepBothAxes() throws {
    let size = try #require(PixelSize(width: 6000, height: 4000))
    #expect(size.width == 6000)
    #expect(size.height == 4000)
    #expect(size.pixelCount == 24_000_000)
}

@Test(arguments: [0, -1, Int.min])
func rejectsInvalidDimensions(value: Int) {
    #expect(PixelSize(width: value, height: 1) == nil)
    #expect(PixelSize(width: 1, height: value) == nil)
}

@Test func rejectsPixelCountOverflow() {
    #expect(PixelSize(width: .max, height: 2) == nil)
    #expect(PixelSize(width: 1, height: .max)?.pixelCount == Int.max)
}
