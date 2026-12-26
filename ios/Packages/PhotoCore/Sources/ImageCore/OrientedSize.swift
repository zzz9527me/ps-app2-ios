import PhotoDomain

/// Returns the display extent of the stored (unrotated) pixels.
/// This does not transform the pixel buffer or assume an orientation for invalid metadata.
public func orientedSize(of source: PixelSize, exifOrientation: Int) -> PixelSize? {
    switch exifOrientation {
    case 1...4:
        source
    case 5...8:
        PixelSize(width: source.height, height: source.width)
    default:
        nil
    }
}
