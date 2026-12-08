import AppKit

enum MenuBarIcon {
    case idle
    case locked
    case restoring
    case attention

    func image(accessibilityDescription: String) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width / size.width, y: rect.height / size.height)
            self.draw(in: context)
            context.restoreGState()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }

    private func draw(in context: CGContext) {
        if self == .attention {
            context.setLineCap(.round)
            context.setStrokeColor(gray: 0, alpha: 1)
            context.setLineWidth(2.4)
            context.move(to: CGPoint(x: 10, y: 4))
            context.addLine(to: CGPoint(x: 10, y: 9.6))
            context.strokePath()
            context.setFillColor(gray: 0, alpha: 1)
            context.fillEllipse(in: CGRect(x: 8.7, y: 12.1, width: 2.6, height: 2.6))
            return
        }

        let opacity: CGFloat = switch self {
        case .idle: 0.86
        case .restoring: 0.93
        case .locked, .attention: 1
        }
        context.setFillColor(gray: 0, alpha: opacity)

        let keyboard = CGMutablePath()
        for x in [1.25, 7.5, 13.75] {
            keyboard.addRoundedRect(in: CGRect(x: x, y: 3.25, width: 5, height: 5.1),
                                    cornerWidth: 1.4, cornerHeight: 1.4)
        }
        for x in [1.25, 16.0] {
            keyboard.addRoundedRect(in: CGRect(x: x, y: 9.65, width: 2.75, height: 5.1),
                                    cornerWidth: 1.2, cornerHeight: 1.2)
        }
        keyboard.addRoundedRect(in: CGRect(x: 5.25, y: 9.65, width: 9.5, height: 5.1),
                                cornerWidth: 1.4, cornerHeight: 1.4)
        context.addPath(keyboard)
        context.fillPath()
    }
}
