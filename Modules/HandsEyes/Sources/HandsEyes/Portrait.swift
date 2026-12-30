#if canImport(Vision)
import CoreImage
import CoreVideo
import HandsCore
import Vision

/// Where a person is in a picture, and where the face is. Vision works on this Mac, and nothing leaves it.
enum Portrait {
    static func lines(_ image: CGImage, longer: Int, pen: CGFloat) -> [[CGPoint]] {
        guard let whole = Grey(image, longer: longer) else { return [] }
        let handler = VNImageRequestHandler(cgImage: image), front = VNGenerateForegroundInstanceMaskRequest(), faces = VNDetectFaceLandmarksRequest()
        try? handler.perform([faces, front])
        return LineArt(grey: whole.values, width: whole.width, height: whole.height, pen: pen,
                       subject: front.results?.first.flatMap { subject($0, handler, whole) },
                       face: faces.results?.max { $0.boundingBox.width < $1.boundingBox.width }.flatMap { face($0, image, longer * 4 / 5) }).lines
    }

    private static func subject(_ o: VNInstanceMaskObservation, _ handler: VNImageRequestHandler, _ whole: Grey) -> [Bool]? {
        guard let mask = try? o.generateScaledMaskForImage(forInstances: o.allInstances, from: handler) else { return nil }
        let picture = CIImage(cvPixelBuffer: mask)
        guard let cg = CIContext().createCGImage(picture, from: picture.extent), let g = Grey(cg, longer: max(whole.width, whole.height)), g.width == whole.width, g.height == whole.height else { return nil }
        let isIn = g.values.map { $0 > 0.4 }, share = Double(isIn.lazy.filter { $0 }.count) / Double(isIn.count)
        // Nearly nothing or nearly all of it is no help.
        return share > 0.04 && share < 0.97 ? isIn : nil
    }

    /// The brows, the eyes, the nose and the mouth from close by.
    private static func face(_ o: VNFaceObservation, _ image: CGImage, _ longer: Int) -> LineArt.Detail? {
        guard let l = o.landmarks else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let points = [l.leftEyebrow, l.rightEyebrow, l.leftEye, l.rightEye, l.nose, l.outerLips].compactMap { $0 }.flatMap { $0.pointsInImage(imageSize: size) }
        guard let first = points.first else { return nil }
        // Vision counts from the bottom.
        var r = points.reduce(CGRect(x: first.x, y: size.height - first.y, width: 0, height: 0)) { $0.union(CGRect(x: $1.x, y: size.height - $1.y, width: 0, height: 0)) }
        r = r.insetBy(dx: -r.width * 0.14, dy: -r.height * 0.13).intersection(CGRect(origin: .zero, size: size)).integral
        guard r.width > 24, r.height > 24, let g = Grey(image, part: r, longer: longer) else { return nil }
        let long = max(size.width, size.height)
        // The jaw and the lips are often too soft to be found by their darkness alone.
        let known = [(l.faceContour, false), (l.nose, false), (l.outerLips, true), (l.innerLips, true)].compactMap { part, isRound -> [CGPoint]? in
            guard let p = part?.pointsInImage(imageSize: size).map({ CGPoint(x: $0.x / long, y: (size.height - $0.y) / long) }), p.count > 2 else { return nil }
            return isRound ? p + [p[0]] : p
        }
        return .init(grey: g.values, width: g.width, height: g.height, area: CGRect(x: r.minX / long, y: r.minY / long, width: r.width / long, height: r.height / long), known: known)
    }
}
#endif
