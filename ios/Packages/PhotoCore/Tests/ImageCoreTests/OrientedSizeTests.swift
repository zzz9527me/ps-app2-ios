import ImageCore
import PhotoDomain
import Testing

@Test(arguments: [1, 2, 3, 4])
func uprightAndHalfTurnPreserveAxes(orientation: Int) throws {
    let source = try #require(PixelSize(width: 6000, height: 4000))
    #expect(orientedSize(of: source, exifOrientation: orientation) == source)
}

@Test(arguments: [5, 6, 7, 8])
func quarterTurnsExchangeAxesWithoutChangingTheSource(orientation: Int) throws {
    let source = try #require(PixelSize(width: 6000, height: 4000))
    let result = try #require(orientedSize(of: source, exifOrientation: orientation))
    #expect(result.width == 4000)
    #expect(result.height == 6000)
    #expect(result.pixelCount == source.pixelCount)
    #expect(source.width == 6000)
}

@Test(arguments: [-1, 0, 9, Int.max])
func invalidOrientationIsNotSilentlyInterpreted(orientation: Int) throws {
    let source = try #require(PixelSize(width: 3, height: 2))
    #expect(orientedSize(of: source, exifOrientation: orientation) == nil)
}
