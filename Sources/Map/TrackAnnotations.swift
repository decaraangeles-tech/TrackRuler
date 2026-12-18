import CoreLocation
import MapKit
import UIKit

final class TrackAnnotation: NSObject, MKAnnotation {
    enum Kind {
        case start
        case end
        case milestone(String)
        case waypoint(TrackWaypoint)
        case rulerA
        case rulerB
        case chartCursor
    }

    let kind: Kind
    @objc dynamic var coordinate: CLLocationCoordinate2D
    @objc var title: String?
    @objc var subtitle: String?

    init(kind: Kind, coordinate: CLLocationCoordinate2D, title: String? = nil, subtitle: String? = nil) {
        self.kind = kind
        self.coordinate = coordinate
        self.title = title
        self.subtitle = subtitle
        super.init()
    }
}

enum TrackAnnotationBadgeFactory {
    static func circleBadge(text: String, fill: UIColor, size: CGFloat = 30, fontSize: CGFloat = 13) -> UIImage {
        let padding: CGFloat = 4
        let canvas = CGSize(width: size + padding * 2, height: size + padding * 2)
        let renderer = UIGraphicsImageRenderer(size: canvas)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(x: padding, y: padding, width: size, height: size)

            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.30).cgColor)
            UIColor.white.setFill()
            cg.fillEllipse(in: rect)
            cg.restoreGState()

            let inner = rect.insetBy(dx: 3, dy: 3)
            fill.setFill()
            cg.fillEllipse(in: inner)

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            let attrStr = NSAttributedString(string: text, attributes: attrs)
            let textSize = attrStr.size()
            let textOrigin = CGPoint(
                x: rect.midX - textSize.width / 2,
                y: rect.midY - textSize.height / 2
            )
            attrStr.draw(at: textOrigin)
        }
    }

    static func milestonePill(text: String) -> UIImage {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let textSize = attrStr.size()
        let width = max(34, textSize.width + 12)
        let height: CGFloat = 20
        let canvas = CGSize(width: width + 4, height: height + 4)

        let renderer = UIGraphicsImageRenderer(size: canvas)
        return renderer.image { ctx in
            let rect = CGRect(x: 2, y: 2, width: width, height: height)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: height / 2)
            UIColor(red: 0.10, green: 0.14, blue: 0.22, alpha: 0.88).setFill()
            path.fill()

            UIColor.white.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 1.5
            path.stroke()

            let origin = CGPoint(
                x: rect.midX - textSize.width / 2,
                y: rect.midY - textSize.height / 2
            )
            attrStr.draw(at: origin)
        }
    }

    static func waypointPin(hasPhoto: Bool) -> UIImage {
        let size = CGSize(width: 34, height: 34)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(x: 3, y: 3, width: 28, height: 28)

            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.28).cgColor)
            UIColor.white.setFill()
            cg.fillEllipse(in: rect)
            cg.restoreGState()

            let inner = rect.insetBy(dx: 2.5, dy: 2.5)
            UIColor(red: 0.54, green: 0.32, blue: 0.96, alpha: 1.0).setFill()
            cg.fillEllipse(in: inner)

            let iconName = hasPhoto ? "camera.fill" : "flag.fill"
            let cfg = UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)
            if let symbol = UIImage(systemName: iconName, withConfiguration: cfg)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) {
                let sSize = symbol.size
                symbol.draw(at: CGPoint(x: rect.midX - sSize.width / 2, y: rect.midY - sSize.height / 2))
            }
        }
    }

    static func chartCursorDot() -> UIImage {
        let size = CGSize(width: 22, height: 22)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let outer = CGRect(x: 3, y: 3, width: 16, height: 16)
            UIColor.white.setFill()
            cg.fillEllipse(in: outer)

            let inner = outer.insetBy(dx: 3, dy: 3)
            UIColor.systemCyan.setFill()
            cg.fillEllipse(in: inner)
        }
    }
}
