import CoreGraphics
import Foundation
import TouchStripCore

/// A session recorded on the panel, see docs/design.md section 7.
struct CaptureFixture: Decodable {
    /// The recordings in `Fixtures`. The raw value is the file name without its extension.
    enum Recording: String {
        /// Five taps on targets, a slow swipe and a two-finger touch.
        case targets = "capture-2026-12-30"
        /// Every gesture once, recorded through the app itself.
        case gestures = "capture-2026-12-30-gestures"
    }

    struct Meta: Decodable {
        struct Display: Decodable {
            let boundsX, boundsY, boundsW, boundsH: Double
        }
        let display: Display
    }

    struct Step: Decodable {
        struct Target: Decodable {
            let x, y: Double
        }
        let index: Int
        let target: Target?
    }

    struct Report: Decodable {
        let t: Double
        let step: Int
        let hex: String

        var bytes: [UInt8] {
            let digits = Array(hex)
            return stride(from: 0, to: digits.count - 1, by: 2).compactMap {
                UInt8(String(digits[$0...($0 + 1)]), radix: 16)
            }
        }
    }

    let meta: Meta
    let steps: [Step]
    let reports: [Report]

    var bounds: CGRect {
        let d = meta.display
        return CGRect(x: d.boundsX, y: d.boundsY, width: d.boundsW, height: d.boundsH)
    }

    func reports(inStep step: Int) -> [Report] {
        reports.filter { $0.step == step }
    }

    static func load(_ recording: Recording) throws -> CaptureFixture {
        guard let url = Bundle.module.url(forResource: recording.rawValue,
                                          withExtension: "json",
                                          subdirectory: "Fixtures") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(CaptureFixture.self, from: Data(contentsOf: url))
    }
}
