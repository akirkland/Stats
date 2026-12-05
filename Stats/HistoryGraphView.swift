import AppKit

struct GraphSeries {
    var title: String?
    var values: [Double]
    var color: NSColor
    /// Fixed top of the scale. `nil` scales to the largest sample in the window.
    var limit: Double?
    /// Curve through the samples so a one-second spike is a hill instead of a point.
    var smooth: Bool = false
}

/// Sparkline drawn inside a menu item. Newest sample sits on the right.
final class HistoryGraphView: NSView {
    var series: [GraphSeries] = []
    var capacity: Int = 30

    static let plotHeight: CGFloat = 32
    static let labelHeight: CGFloat = 14
    static let gap: CGFloat = 8
    static let verticalPadding: CGFloat = 6
    static let horizontalPadding: CGFloat = 14

    static func height(seriesCount: Int, showsLabels: Bool) -> CGFloat {
        let row = (showsLabels ? labelHeight : 0) + plotHeight
        let gaps = CGFloat(max(seriesCount - 1, 0)) * gap
        return verticalPadding * 2 + CGFloat(seriesCount) * row + gaps
    }

    func show(_ series: [GraphSeries]) {
        self.series = series
        needsDisplay = true
    }

    override var allowsVibrancy: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        var cursor = bounds.maxY - Self.verticalPadding
        for (index, entry) in series.enumerated() {
            if entry.title != nil {
                cursor -= Self.labelHeight
                drawLabel(entry, in: NSRect(
                    x: Self.horizontalPadding,
                    y: cursor,
                    width: bounds.width - Self.horizontalPadding * 2,
                    height: Self.labelHeight
                ))
            }
            cursor -= Self.plotHeight
            drawPlot(entry, in: NSRect(
                x: Self.horizontalPadding,
                y: cursor,
                width: max(0, bounds.width - Self.horizontalPadding * 2),
                height: Self.plotHeight
            ))
            if index < series.count - 1 {
                cursor -= Self.gap
            }
        }
    }

    private func drawLabel(_ entry: GraphSeries, in rect: NSRect) {
        guard let title = entry.title else { return }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: entry.color,
            .paragraphStyle: style,
        ]
        title.draw(in: rect, withAttributes: attributes)
    }

    private func drawPlot(_ entry: GraphSeries, in rect: NSRect) {
        let baseline = NSBezierPath()
        baseline.move(to: NSPoint(x: rect.minX, y: rect.minY + 0.5))
        baseline.line(to: NSPoint(x: rect.maxX, y: rect.minY + 0.5))
        NSColor.separatorColor.setStroke()
        baseline.lineWidth = 1
        baseline.stroke()

        let values = entry.values
        guard !values.isEmpty, rect.width > 0, capacity > 1 else { return }

        let peak = entry.limit ?? (values.max() ?? 0)
        let limit = peak > 0 ? peak : 1
        let step = rect.width / CGFloat(capacity - 1)
        let start = capacity - values.count

        func point(at offset: Int) -> NSPoint {
            let fraction = min(max(values[offset] / limit, 0), 1)
            return NSPoint(
                x: rect.minX + CGFloat(start + offset) * step,
                y: rect.minY + CGFloat(fraction) * (rect.height - 2) + 1
            )
        }

        if values.count == 1 {
            let dot = NSBezierPath(ovalIn: NSRect(x: point(at: 0).x - 1.5, y: point(at: 0).y - 1.5, width: 3, height: 3))
            entry.color.setFill()
            dot.fill()
            return
        }

        let points = values.indices.map { point(at: $0) }
        let line = entry.smooth ? smoothPath(through: points, in: rect) : straightPath(through: points)

        let fill = line.copy() as! NSBezierPath
        fill.line(to: NSPoint(x: point(at: values.count - 1).x, y: rect.minY))
        fill.line(to: NSPoint(x: point(at: 0).x, y: rect.minY))
        fill.close()
        entry.color.withAlphaComponent(0.22).setFill()
        fill.fill()

        entry.color.setStroke()
        line.lineWidth = 1.5
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        line.stroke()
    }

    private func straightPath(through points: [NSPoint]) -> NSBezierPath {
        let line = NSBezierPath()
        for (offset, point) in points.enumerated() {
            if offset == 0 {
                line.move(to: point)
            } else {
                line.line(to: point)
            }
        }
        return line
    }

    /// Catmull-Rom through every sample. The crest stays at the sample, and the sides curve into it.
    private func smoothPath(through points: [NSPoint], in rect: NSRect) -> NSBezierPath {
        let line = NSBezierPath()
        guard let first = points.first else { return line }
        line.move(to: first)
        guard points.count >= 3 else {
            if points.count == 2 {
                line.line(to: points[1])
            }
            return line
        }

        for index in 0..<(points.count - 1) {
            let p0 = points[max(index - 1, 0)]
            let p1 = points[index]
            let p2 = points[index + 1]
            let p3 = points[min(index + 2, points.count - 1)]
            let control1 = clamped(
                NSPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                in: rect
            )
            let control2 = clamped(
                NSPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6),
                in: rect
            )
            line.curve(to: p2, controlPoint1: control1, controlPoint2: control2)
        }
        return line
    }

    private func clamped(_ point: NSPoint, in rect: NSRect) -> NSPoint {
        NSPoint(x: point.x, y: min(max(point.y, rect.minY), rect.maxY))
    }
}
