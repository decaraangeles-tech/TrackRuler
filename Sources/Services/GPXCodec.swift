import CoreLocation
import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let gpx = UTType(importedAs: "com.topografix.gpx")
}

struct ImportedGPXTrack {
    let title: String
    let notes: String
    let activityMode: ActivityMode
    let points: [TrackPoint]
    let waypoints: [TrackWaypoint]
    let startDate: Date
    let endDate: Date
    let totalDistance: Double
    let movingDuration: TimeInterval
    let elapsedDuration: TimeInterval
    let elevationGain: Double
    let elevationLoss: Double
    let maxSpeed: Double
    let averageSpeed: Double
}

enum GPXError: LocalizedError {
    case invalidXML
    case noTrackPoints

    var errorDescription: String? {
        switch self {
        case .invalidXML: return "无法解析该 GPX 文件，请检查文件格式是否正确。"
        case .noTrackPoints: return "该 GPX 文件中未找到有效的轨迹坐标点。"
        }
    }
}

enum GPXCodec {

    // MARK: - Export to GPX 1.1

    static func exportGPX(
        title: String,
        notes: String,
        activityMode: ActivityMode,
        points: [TrackPoint],
        waypoints: [TrackWaypoint]
    ) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var lines: [String] = []
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append(#"<gpx version="1.1" creator="TrackRuler iOS" xmlns="http://www.topografix.com/GPX/1/1">"#)
        lines.append("  <metadata>")
        lines.append("    <name>\(xmlEscape(title))</name>")
        if !notes.isEmpty {
            lines.append("    <desc>\(xmlEscape(notes))</desc>")
        }
        if let firstTime = points.first?.timestamp {
            lines.append("    <time>\(iso.string(from: firstTime))</time>")
        }
        lines.append("  </metadata>")

        for wp in waypoints {
            lines.append(#"  <wpt lat="\#(String(format: "%.7f", wp.latitude))" lon="\#(String(format: "%.7f", wp.longitude))">"#)
            lines.append("    <time>\(iso.string(from: wp.timestamp))</time>")
            lines.append("    <name>\(xmlEscape(wp.title))</name>")
            if !wp.note.isEmpty {
                lines.append("    <desc>\(xmlEscape(wp.note))</desc>")
            }
            lines.append("  </wpt>")
        }

        lines.append("  <trk>")
        lines.append("    <name>\(xmlEscape(title))</name>")
        lines.append("    <type>\(xmlEscape(activityMode.rawValue))</type>")

        // Split into <trkseg> blocks by segmentId
        var currentSegId: Int?
        for p in points {
            if currentSegId != p.segmentId {
                if currentSegId != nil {
                    lines.append("    </trkseg>")
                }
                lines.append("    <trkseg>")
                currentSegId = p.segmentId
            }
            lines.append(#"      <trkpt lat="\#(String(format: "%.7f", p.latitude))" lon="\#(String(format: "%.7f", p.longitude))">"#)
            lines.append(String(format: "        <ele>%.2f</ele>", p.altitude))
            lines.append("        <time>\(iso.string(from: p.timestamp))</time>")
            lines.append("      </trkpt>")
        }
        if currentSegId != nil {
            lines.append("    </trkseg>")
        }

        lines.append("  </trk>")
        lines.append("</gpx>")
        return lines.joined(separator: "\n")
    }

    static func writeTempGPXFile(record: TrackRecord) throws -> URL {
        let xml = exportGPX(
            title: record.title,
            notes: record.notes,
            activityMode: record.activityMode,
            points: record.decodedPoints(),
            waypoints: record.decodedWaypoints()
        )
        let safeName = record.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = (safeName.isEmpty ? "TrackRuler_Export" : safeName) + ".gpx"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try xml.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    // MARK: - Import from GPX

    static func parseGPX(data: Data, fallbackTitle: String = "导入的轨迹") throws -> ImportedGPXTrack {
        let parserDelegate = GPXXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate
        guard parser.parse() else {
            throw GPXError.invalidXML
        }
        guard !parserDelegate.rawPoints.isEmpty else {
            throw GPXError.noTrackPoints
        }

        let baseTime = Date()
        var points: [TrackPoint] = []
        var cumulativeDistance: Double = 0
        var movingDuration: TimeInterval = 0
        var maxSpeed: Double = 0
        var gain: Double = 0
        var loss: Double = 0
        var altRef: Double?

        for (index, raw) in parserDelegate.rawPoints.enumerated() {
            let ts = raw.time ?? baseTime.addingTimeInterval(Double(index) * 3.0)
            var speed: Double = 0

            if let prev = points.last {
                let d = RouteMath.haversineDistance(
                    from: prev.coordinate,
                    to: CLLocationCoordinate2D(latitude: raw.lat, longitude: raw.lon)
                )
                let dt = ts.timeIntervalSince(prev.timestamp)
                if prev.segmentId == raw.segmentId {
                    cumulativeDistance += d
                    if dt > 0 && dt < 300 {
                        speed = d / dt
                        movingDuration += dt
                    }
                }
            }

            maxSpeed = max(maxSpeed, speed)

            if let ref = altRef {
                let diff = raw.ele - ref
                if diff >= 2.5 {
                    gain += diff
                    altRef = raw.ele
                } else if diff <= -2.5 {
                    loss += -diff
                    altRef = raw.ele
                }
            } else {
                altRef = raw.ele
            }

            points.append(
                TrackPoint(
                    latitude: raw.lat,
                    longitude: raw.lon,
                    altitude: raw.ele,
                    timestamp: ts,
                    speed: speed,
                    horizontalAccuracy: 5.0,
                    cumulativeDistance: cumulativeDistance,
                    segmentId: raw.segmentId
                )
            )
        }

        let startDate = points.first?.timestamp ?? baseTime
        let endDate = points.last?.timestamp ?? baseTime
        let elapsed = max(0, endDate.timeIntervalSince(startDate))
        let effectiveMoving = movingDuration > 0 ? movingDuration : elapsed
        let avgSpeed = effectiveMoving > 0 ? (cumulativeDistance / effectiveMoving) : 0

        // Infer mode if not explicitly tagged
        let mode: ActivityMode
        if let rawType = parserDelegate.trackType, let parsedMode = ActivityMode(rawValue: rawType.lowercased()) {
            mode = parsedMode
        } else if avgSpeed > 9.5 {
            mode = .driving
        } else if avgSpeed > 4.2 {
            mode = .cycling
        } else if avgSpeed > 2.2 {
            mode = .running
        } else {
            mode = .walking
        }

        let waypoints: [TrackWaypoint] = parserDelegate.rawWaypoints.map { raw in
            let coord = CLLocationCoordinate2D(latitude: raw.lat, longitude: raw.lon)
            let distOffset = RouteMath.closestAnchor(toCoordinate: coord, in: points)?.cumulativeDistance ?? 0
            return TrackWaypoint(
                latitude: raw.lat,
                longitude: raw.lon,
                title: raw.name.isEmpty ? "标记点" : raw.name,
                note: raw.desc,
                timestamp: raw.time ?? startDate,
                distanceOffset: distOffset
            )
        }

        let title = parserDelegate.trackName.trimmingCharacters(in: .whitespacesAndNewlines)
        return ImportedGPXTrack(
            title: title.isEmpty ? fallbackTitle : title,
            notes: parserDelegate.trackDesc,
            activityMode: mode,
            points: points,
            waypoints: waypoints,
            startDate: startDate,
            endDate: endDate,
            totalDistance: cumulativeDistance,
            movingDuration: effectiveMoving,
            elapsedDuration: elapsed,
            elevationGain: gain,
            elevationLoss: loss,
            maxSpeed: maxSpeed,
            averageSpeed: avgSpeed
        )
    }

    private static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

// MARK: - XMLParser Delegate

private final class GPXXMLParserDelegate: NSObject, XMLParserDelegate {
    struct RawPoint {
        var lat: Double
        var lon: Double
        var ele: Double = 0
        var time: Date?
        var segmentId: Int
    }

    struct RawWaypoint {
        var lat: Double
        var lon: Double
        var name: String = ""
        var desc: String = ""
        var time: Date?
    }

    var trackName: String = ""
    var trackDesc: String = ""
    var trackType: String?
    var rawPoints: [RawPoint] = []
    var rawWaypoints: [RawWaypoint] = []

    private var currentElement: String = ""
    private var currentText: String = ""
    private var inTrk = false
    private var inTrkpt = false
    private var inWpt = false
    private var currentSegmentId = -1
    private var pendingPoint: RawPoint?
    private var pendingWaypoint: RawWaypoint?

    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let isoStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        currentText = ""

        switch currentElement {
        case "trk":
            inTrk = true
        case "trkseg":
            currentSegmentId += 1
        case "trkpt", "rtept":
            if let latStr = attributeDict["lat"], let lonStr = attributeDict["lon"],
               let lat = Double(latStr), let lon = Double(lonStr) {
                inTrkpt = true
                if currentSegmentId < 0 { currentSegmentId = 0 }
                pendingPoint = RawPoint(lat: lat, lon: lon, segmentId: currentSegmentId)
            }
        case "wpt":
            if let latStr = attributeDict["lat"], let lonStr = attributeDict["lon"],
               let lat = Double(latStr), let lon = Double(lonStr) {
                inWpt = true
                pendingWaypoint = RawWaypoint(lat: lat, lon: lon)
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.lowercased()
        let value = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if inTrkpt {
            switch tag {
            case "ele":
                pendingPoint?.ele = Double(value) ?? 0
            case "time":
                pendingPoint?.time = parseDate(value)
            case "trkpt", "rtept":
                if let pt = pendingPoint {
                    rawPoints.append(pt)
                }
                pendingPoint = nil
                inTrkpt = false
            default:
                break
            }
        } else if inWpt {
            switch tag {
            case "name":
                pendingWaypoint?.name = value
            case "desc", "cmt":
                if pendingWaypoint?.desc.isEmpty == true {
                    pendingWaypoint?.desc = value
                }
            case "time":
                pendingWaypoint?.time = parseDate(value)
            case "wpt":
                if let wp = pendingWaypoint {
                    rawWaypoints.append(wp)
                }
                pendingWaypoint = nil
                inWpt = false
            default:
                break
            }
        } else {
            switch tag {
            case "name":
                if trackName.isEmpty || inTrk {
                    trackName = value
                }
            case "desc":
                if trackDesc.isEmpty {
                    trackDesc = value
                }
            case "type":
                if inTrk && !value.isEmpty {
                    trackType = value
                }
            case "trk":
                inTrk = false
            default:
                break
            }
        }
        currentText = ""
    }

    private func parseDate(_ string: String) -> Date? {
        isoFractional.date(from: string) ?? isoStandard.date(from: string)
    }
}
