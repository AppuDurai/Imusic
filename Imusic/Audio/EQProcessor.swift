import Foundation

enum EQProcessor {
    static let frequencies: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let gainRange: ClosedRange<Float> = -12...12

    static func gain(from db: Float) -> Float {
        pow(10, db / 20)
    }

    static func builtInPresets() -> [EQPreset] {
        let definitions: [(String, [Float], Float)] = [
            ("Flat",        [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], 0),
            ("Bass Boost",  [7, 6, 4, 2, 0, 0, 0, 0, 0, 0], -2),
            ("Vocal",       [-2, -1, 0, 1, 3, 4, 3, 1, 0, -1], -1),
            ("Rock",        [5, 4, 2, -1, -2, 1, 3, 4, 4, 3], -2),
            ("Jazz",        [3, 2, 1, 2, 0, 1, 2, 3, 4, 3], -1),
            ("Classical",   [3, 2, 1, 0, 0, 1, 2, 3, 3, 2], -1),
            ("Electronic",  [6, 5, 3, 1, -1, 1, 3, 5, 6, 5], -3),
            ("Headphones",  [4, 3, 1, 0, -1, 0, 1, 3, 4, 3], -1)
        ]
        return definitions.map { name, gains, preamp in
            var preset = EQPreset(id: nil, name: name, gains: Data(), preamp: preamp, isBuiltIn: true)
            preset.values = gains
            return preset
        }
    }
}
