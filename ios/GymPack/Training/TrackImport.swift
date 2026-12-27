import Foundation

/// GPS-koordinatene forlater aldri importen. Kun en stilisert linje i samme format som på nett lagres.
struct TrackImport: Sendable {
    var sport = ""
    var title = ""
    var start: Date?
    var seconds = 0
    var kilometers = 0.0
    var elevation = 0
    var route: String?

    enum Failure: LocalizedError {
        case invalid, tooLarge
        var errorDescription: String? {
            switch self {
            case .invalid: "Fant ingen økt. Velg en gyldig GPX- eller TCX-fil."
            case .tooLarge: "Fila er for stor. Prøv en kortere økt eller en fil på under 25 MB."
            }
        }
    }

    static func read(_ url: URL) async throws -> TrackImport {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: limit + 1) else { throw Failure.invalid }
        return try parse(data)
    }

    private static let limit = 25_000_000
    static func parse(_ data: Data) throws -> TrackImport {
        guard data.count <= limit else { throw Failure.tooLarge }
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        let reader = Reader()
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil else { throw Failure.invalid }
        return try reader.finish()
    }

    private struct Point {
        var lat: Double?
        var lon: Double?
        var date: Date?
        var elevation: Double?
        var latitude: Double { lat ?? 0 }
        var longitude: Double { lon ?? 0 }

        func distance(from other: Self) -> Double {
            let rad = Double.pi / 180
            let a = sin((latitude - other.latitude) * rad / 2)
            let b = sin((longitude - other.longitude) * rad / 2)
            let c = a * a + cos(latitude * rad) * cos(other.latitude * rad) * b * b
            return 12_742_000 * asin(sqrt(min(1, max(0, c))))
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var track = TrackImport()
        var point: Point?
        var points = [Point]()
        var stack = [String]()
        var text = ""
        var type = ""
        var end: Date?
        var uphill = 0.0
        var low: Double?
        var moving = 0.0
        var meters = 0.0
        var lapTime = 0.0
        var lapMeters = 0.0
        let standard = ISO8601DateFormatter()
        let precise: ISO8601DateFormatter = {
            let f = ISO8601DateFormatter()
            f.formatOptions.insert(.withFractionalSeconds)
            return f
        }()

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
            qualifiedName: String?, attributes: [String: String]
        ) {
            guard stack.count < 100 else {
                parser.abortParsing()
                return
            }
            stack.append(name)
            text = ""
            switch name {
            case "Activity": type = attributes["Sport"] ?? ""
            case "Trackpoint": point = Point()
            case "trkpt": point = Point(lat: Double(attributes["lat"] ?? ""), lon: Double(attributes["lon"] ?? ""))
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if text.utf8.count < 500 { text.append(contentsOf: string.prefix(500)) }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            stack.removeLast()
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            text = ""
            switch name {
            case "name" where stack.last == "trk": track.title = String(value.prefix(80))
            case "type" where stack.last == "trk": type = value
            case "Time", "time": point?.date = standard.date(from: value) ?? precise.date(from: value)
            case "LatitudeDegrees": point?.lat = Double(value)
            case "LongitudeDegrees": point?.lon = Double(value)
            case "AltitudeMeters", "ele": point?.elevation = Double(value)
            case "DistanceMeters" where stack.last == "Lap": lapMeters += Double(value) ?? 0
            case "TotalTimeSeconds" where stack.last == "Lap": lapTime += Double(value) ?? 0
            case "trkpt", "Trackpoint":
                if let point { append(point) }
                point = nil
            default: break
            }
        }

        func append(_ point: Point) {
            if let date = point.date {
                if track.start == nil { track.start = date }
                end = date
            }
            if let e = point.elevation, abs(e) < 20_000 {
                if let low, e - low >= 2 {
                    uphill += e - low
                    self.low = e
                } else if e < (low ?? .infinity) {
                    low = e
                }
            }
            guard let lat = point.lat, let lon = point.lon, abs(lat) <= 90, abs(lon) <= 180 else { return }
            if let last = points.last {
                let d = point.distance(from: last)
                meters += d
                if let now = point.date, let then = last.date {
                    let time = now.timeIntervalSince(then)
                    if time > 0 && d / time > 0.5 { moving += time }
                }
            }
            points.append(point)
        }

        func finish() throws -> TrackImport {
            if lapMeters > 0 { meters = lapMeters }
            if moving == 0 { moving = lapTime }
            if moving == 0, let start = track.start, let end { moving = end.timeIntervalSince(start) }
            guard meters >= 0, meters < 2_000_000, moving >= 0, moving <= 172_800, moving > 0 || meters > 0 else {
                throw Failure.invalid
            }
            let key = type.lowercased()
            let sports = [
                (["run", "løp"], "lop"), (["cycl", "bik", "ride"], "sykkel"), (["ski"], "ski"),
                (["walk", "hik"], "tur"), (["swim"], "svom"),
            ]
            track.sport =
                key == "9"
                ? "lop"
                : key == "1"
                    ? "sykkel" : sports.first(where: { terms, _ in terms.contains(where: key.contains) })?.1 ?? ""
            track.kilometers = meters / 1_000
            track.seconds = Int(moving.rounded())
            guard let gain = Int(exactly: uphill.rounded()), gain >= 0 else { throw Failure.invalid }
            track.elevation = gain
            track.route = trace()
            return track
        }

        private func trace() -> String? {
            guard points.count > 5 else { return nil }
            let step = (points.count + 159) / 160
            let factor = cos(points[0].latitude * .pi / 180)
            let coords = points.indices.filter { $0 % step == 0 || $0 == points.count - 1 }
                .map { (points[$0].longitude * factor, -points[$0].latitude) }
            let xs = coords.map(\.0)
            let ys = coords.map(\.1)
            guard let x = xs.min(), let y = ys.min(), let maxX = xs.max(), let maxY = ys.max() else { return nil }
            let w = maxX - x
            let h = maxY - y
            let size = max(w, h)
            guard size > 0 else { return nil }
            return coords.map { pair in
                let u = (pair.0 - x + (size - w) / 2) / size
                let v = (pair.1 - y + (size - h) / 2) / size
                return String(format: "%.1f,%.1f", u * 100, v * 100)
            }.joined(separator: " ")
        }
    }
}
