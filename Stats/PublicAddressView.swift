import AppKit

/// Public addresses drawn in the network menu.
/// IPv6 wraps inside the menu width, breaking after a colon, and a click copies the address under the pointer.
final class PublicAddressView: NSView {
    private var addresses = PublicAddresses()

    static let horizontalPadding: CGFloat = 14
    static let verticalPadding: CGFloat = 4

    private static let font = NSFont.menuFont(ofSize: 0)
    private static let label = "Public  "
    private static let labelWidth = (label as NSString).size(withAttributes: [.font: font]).width
    private static let lineHeight: CGFloat = {
        let sample = NSAttributedString(string: "Public", attributes: [.font: font])
        return ceil(sample.boundingRect(
            with: NSSize(width: 200, height: 80),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height)
    }()

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { true }

    func show(_ addresses: PublicAddresses, width: CGFloat) {
        self.addresses = addresses
        let height = Self.height(for: addresses, width: width)
        setFrameSize(NSSize(width: width, height: height))
        toolTip = addresses.isEmpty ? nil : "Click to copy"
        setAccessibilityLabel(Self.accessibilityLabel(for: addresses))
        needsDisplay = true
    }

    func fit(width: CGFloat) {
        guard frame.width != width else { return }
        show(addresses, width: width)
    }

    static func height(for addresses: PublicAddresses, width: CGFloat) -> CGFloat {
        let textWidth = max(1, width - horizontalPadding * 2)
        let rect = attributed(addresses, highlighted: false, enabled: true).boundingRect(
            with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return ceil(rect.height) + verticalPadding * 2
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseUp(with event: NSEvent) {
        guard let item = enclosingMenuItem, item.isEnabled else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), let action = item.action else { return }
        NSApp.sendAction(action, to: item.target, from: item)
        item.menu?.cancelTracking()
    }

    func address(for event: NSEvent) -> String? {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return nil }
        return address(at: point)
    }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = enclosingMenuItem?.isHighlighted == true && enclosingMenuItem?.isEnabled == true
        let enabled = enclosingMenuItem?.isEnabled ?? false
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            bounds.fill()
        }
        let textRect = bounds.insetBy(dx: Self.horizontalPadding, dy: Self.verticalPadding)
        Self.attributed(addresses, highlighted: highlighted, enabled: enabled).draw(
            with: textRect,
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
    }

    /// The first line is IPv4 when both families are shown. The wrapped lines under it are IPv6.
    private func address(at point: NSPoint) -> String? {
        switch (addresses.v4, addresses.v6) {
        case (nil, nil):
            return nil
        case (let v4?, nil):
            return v4
        case (nil, let v6?):
            return v6
        case (let v4?, let v6?):
            let yInText = point.y - Self.verticalPadding
            return yInText <= Self.lineHeight ? v4 : v6
        }
    }

    private static func attributed(
        _ addresses: PublicAddresses,
        highlighted: Bool,
        enabled: Bool
    ) -> NSAttributedString {
        let color: NSColor
        if highlighted {
            color = .selectedMenuItemTextColor
        } else if enabled {
            color = .labelColor
        } else {
            color = .disabledControlTextColor
        }

        let result = NSMutableAttributedString()
        switch (addresses.v4, addresses.v6) {
        case (nil, nil):
            result.append(line(label + "—", indent: 0, color: color))
        case (let v4?, nil):
            result.append(line(label + v4, indent: 0, color: color))
        case (nil, let v6?):
            result.append(line(label + wrapping(v6), indent: 0, color: color))
        case (let v4?, let v6?):
            result.append(line(label + v4 + "\n", indent: 0, color: color))
            result.append(line(wrapping(v6), indent: labelWidth, color: color))
        }
        return result
    }

    private static func line(_ text: String, indent: CGFloat, color: NSColor) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.firstLineHeadIndent = indent
        style.headIndent = indent == 0 ? labelWidth : indent
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ])
    }

    /// A zero-width space after each colon lets the line break between hextets.
    private static func wrapping(_ address: String) -> String {
        address.replacingOccurrences(of: ":", with: ":\u{200B}")
    }

    private static func accessibilityLabel(for addresses: PublicAddresses) -> String {
        let values = [addresses.v4, addresses.v6].compactMap { $0 }
        guard !values.isEmpty else { return "Public address unavailable" }
        return "Public " + values.joined(separator: ", ")
    }
}
