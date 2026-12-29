import Foundation

/// Everything known about one piano. Saved as a JSON file in Documents/Pianos.
struct Piano: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "My piano"
    var notes = ""
    var created = Date()
    var modified = Date()

    var a4 = 440.0
    var temperament = Temperament.equal.id
    var custom = [Double](repeating: 0, count: 12)      // cents, C...B
    var style = Style.balanced

    /// Measured inharmonicity per key; 0 = not measured.
    var measuredB = [Double](repeating: 0, count: Keys.count)
    /// Pitch before tuning and most recent pitch, in cents from A440 equal temperament.
    var before = [Double?](repeating: nil, count: Keys.count)
    var latest = [Double?](repeating: nil, count: Keys.count)

    var measuredCount: Int { measuredB.filter { $0 > 0 }.count }
    var tunedCount: Int { latest.filter { $0 != nil }.count }

    /// Rejects damaged or foreign files.
    var isValid: Bool {
        let sizes = measuredB.count == Keys.count && before.count == Keys.count
            && latest.count == Keys.count && custom.count == 12
        let numbers = measuredB.allSatisfy { $0.isFinite && $0 >= 0 && $0 < 1 }
            && custom.allSatisfy { $0.isFinite && abs($0) <= 100 }
        return sizes && numbers && a4 >= 380 && a4 <= 480
    }
}

struct Style: Codable, Equatable {
    var name: String
    var oct21, oct42, oct63, oct105, twelfth, double: Double
    var extraTreble = 0.0
    var extraBass = 0.0

    static let balanced = Style(name: "Balanced", oct21: 0.6, oct42: 0.8, oct63: 0.8, oct105: 0.3, twelfth: 0.5, double: 0.5)
    static let gentle = Style(name: "Gentle", oct21: 1, oct42: 1, oct63: 0.4, oct105: 0.1, twelfth: 0, double: 0.1)
    static let twelfths = Style(name: "Pure twelfths", oct21: 0.2, oct42: 0.3, oct63: 0.4, oct105: 0.2, twelfth: 1, double: 0.2)
    static let wide = Style(name: "Wide", oct21: 0.4, oct42: 0.6, oct63: 1, oct105: 0.7, twelfth: 0.7, double: 1, extraTreble: 3, extraBass: 3)
    static let presets = [balanced, gentle, twelfths, wide]

    var core: tc_style {
        tc_style(oct21: oct21, oct42: oct42, oct63: oct63, oct105: oct105,
                 twelfth31: twelfth, dbl41: double, extra_treble: extraTreble, extra_bass: extraBass,
                 fourth43: 0, fifth32: 0, nineteenth61: 0, triple81: 0)
    }
}

struct Temperament: Identifiable {
    let id: String
    let name: String
    /// How much each fifth is narrowed from pure, in cents, going round from C-G.
    /// The twelfth fifth (F-C) takes up whatever remains.
    let narrowed: [Double]

    private static let pyth = 23.460 // Pythagorean comma
    private static let synt = 21.506 // syntonic comma

    private static func fifths(_ parts: (Double, Int)...) -> [Double] {
        var out: [Double] = []
        for (cents, count) in parts { out.append(contentsOf: [Double](repeating: cents, count: count)) }
        return out
    }

    static let equal = Temperament(id: "equal", name: "Equal", narrowed: fifths((pyth / 12, 11)))
    static let vallotti = Temperament(id: "vallotti", name: "Vallotti", narrowed: fifths((pyth / 6, 5), (0, 6)))
    static let young = Temperament(id: "young2", name: "Young II", narrowed: fifths((pyth / 6, 6), (0, 5)))
    static let werckmeister = Temperament(id: "werck3", name: "Werckmeister III",
                                          narrowed: fifths((pyth / 4, 3), (0, 2), (pyth / 4, 1), (0, 5)))
    static let kirnberger = Temperament(id: "kirn3", name: "Kirnberger III",
                                        narrowed: fifths((synt / 4, 4), (0, 2), (pyth - synt, 1), (0, 4)))
    static let meantone = Temperament(id: "meantone4", name: "Quarter-comma meantone",
                                      narrowed: fifths((synt / 4, 8), (pyth - 11 * synt / 4, 1), (synt / 4, 2)))
    static let pythagorean = Temperament(id: "pythag", name: "Pythagorean", narrowed: fifths((0, 8), (pyth, 1), (0, 2)))
    static let all = [equal, vallotti, young, werckmeister, kirnberger, meantone, pythagorean]

    /// Cents from equal temperament for C...B, with A at zero.
    var offsets: [Double] {
        var out = [Double](repeating: 0, count: 12)
        var pitchClass = 0
        var sum = 0.0
        for n in narrowed {
            sum += Temperament.pyth / 12 - n
            pitchClass = (pitchClass + 7) % 12
            out[pitchClass] = sum
        }
        let a = out[9]
        return out.map { $0 - a }
    }

    static func offsets(for piano: Piano) -> [Double] {
        if piano.temperament == "custom" { return piano.custom.map { $0 - piano.custom[9] } }
        return (all.first { $0.id == piano.temperament } ?? equal).offsets
    }
}

/// One JSON file per piano, visible in the Files app.
enum PianoStore {
    static var folder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("Pianos", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(_ piano: Piano) -> URL { folder.appendingPathComponent(piano.id.uuidString + ".json") }

    static func loadAll() -> [Piano] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? read($0) }
            .sorted { $0.modified > $1.modified }
    }

    static func read(_ url: URL) throws -> Piano {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let piano = try decoder.decode(Piano.self, from: Data(contentsOf: url))
        guard piano.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return piano
    }

    static func save(_ piano: Piano) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(piano).write(to: url(piano), options: .atomic)
    }

    static func delete(_ piano: Piano) throws { try FileManager.default.removeItem(at: url(piano)) }
}
