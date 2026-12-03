import CoreGraphics
import Foundation
import ImageIO
import Vision

struct OCRBlock: Codable, Sendable {
    let text: String
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let confidence: Float
}

struct OCRResult: Sendable {
    let text: String
    let blocks: Data?
}

actor OCRService {
    func recognize(_ imageData: Data) -> OCRResult? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en-US"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            NSLog("PasteClone: Vision OCR failed (\(type(of: error)))")
            return nil
        }

        let observations = (request.results ?? []).sorted { lhs, rhs in
            let leftY = lhs.boundingBox.midY
            let rightY = rhs.boundingBox.midY
            if abs(leftY - rightY) > 0.02 {
                return leftY > rightY
            }
            return lhs.boundingBox.minX < rhs.boundingBox.minX
        }

        let recognized = observations.compactMap { observation -> (String, OCRBlock)? in
            guard let candidate = observation.topCandidates(1).first else {
                return nil
            }
            let box = observation.boundingBox
            return (
                candidate.string,
                OCRBlock(
                    text: candidate.string,
                    x: box.origin.x,
                    y: box.origin.y,
                    width: box.width,
                    height: box.height,
                    confidence: candidate.confidence
                )
            )
        }

        let text = recognized.map(\.0).joined(separator: "\n")
        let blocks = recognized.map(\.1)
        let blocksData = try? JSONEncoder().encode(blocks)

        return OCRResult(text: text, blocks: blocksData)
    }
}
