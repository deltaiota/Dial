import AppKit
import ApplicationServices

@MainActor
enum AXSliderUnderCursorLocator {
    private static let messagingTimeout: Float = 0.2
    private static let maximumAncestorCount = 32

    struct Lookup<Element> {
        let hitTest: (CGPoint) -> Element?
        let parent: (Element) -> Element?
        let role: (Element) -> String?
        let isEnabled: (Element) -> Bool?
        let frame: (Element) -> CGRect?
        let isValueSettable: (Element) -> Bool
        let areEqual: (Element, Element) -> Bool
    }

    static func target() -> (any AdjustableSliderTarget)? {
        guard AXIsProcessTrusted(), let location = CGEvent(source: nil)?.location else { return nil }
        return target(at: location, in: AXUIElementCreateSystemWide())
    }

    static func target(at location: CGPoint, in systemWide: AXUIElement) -> (any AdjustableSliderTarget)? {
        guard AXUIElementSetMessagingTimeout(systemWide, messagingTimeout) == .success else { return nil }
        defer { AXUIElementSetMessagingTimeout(systemWide, 0) }

        let lookup = Lookup<AXUIElement>(
            hitTest: { point in
                var hit: AXUIElement?
                guard AXUIElementCopyElementAtPosition(
                    systemWide,
                    Float(point.x),
                    Float(point.y),
                    &hit
                ) == .success else { return nil }
                return hit
            },
            parent: { attribute(kAXParentAttribute, of: $0) },
            role: { attribute(kAXRoleAttribute, of: $0) },
            isEnabled: { attribute(kAXEnabledAttribute, of: $0) },
            frame: frame,
            isValueSettable: isValueSettable,
            areEqual: { CFEqual($0, $1) }
        )

        guard let element = slider(at: location, using: lookup) else { return nil }
        return AXSliderTarget(element: element)
    }

    static func slider<Element>(at location: CGPoint, using lookup: Lookup<Element>) -> Element? {
        guard location.isFinite,
              let initialHit = lookup.hitTest(location),
              let candidate = firstSliderAncestor(from: initialHit, using: lookup),
              isUsable(candidate, at: location, using: lookup),
              let currentHit = lookup.hitTest(location),
              let currentCandidate = firstSliderAncestor(from: currentHit, using: lookup),
              lookup.areEqual(candidate, currentCandidate),
              isUsable(candidate, at: location, using: lookup)
        else { return nil }
        return candidate
    }

    static func safeLabel(title: String?, description: String?) -> String? {
        [title, description]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    private static func firstSliderAncestor<Element>(
        from hit: Element,
        using lookup: Lookup<Element>
    ) -> Element? {
        var element = hit
        for _ in 0 ..< maximumAncestorCount {
            guard let role = lookup.role(element) else { return nil }
            if role == kAXSliderRole as String { return element }
            guard let parent = lookup.parent(element), !lookup.areEqual(parent, element) else { return nil }
            element = parent
        }
        return nil
    }

    private static func isUsable<Element>(
        _ element: Element,
        at location: CGPoint,
        using lookup: Lookup<Element>
    ) -> Bool {
        guard lookup.isEnabled(element) == true,
              lookup.isValueSettable(element),
              let frame = lookup.frame(element),
              frame.isUsable,
              frame.contains(location)
        else { return false }
        return true
    }

    private static func isValueSettable(_ element: AXUIElement) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success
            && settable.boolValue
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let positionValue: AXValue = attribute(kAXPositionAttribute, of: element),
              AXValueGetType(positionValue) == .cgPoint,
              let sizeValue: AXValue = attribute(kAXSizeAttribute, of: element),
              AXValueGetType(sizeValue) == .cgSize
        else { return nil }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue, .cgPoint, &position),
              AXValueGetValue(sizeValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    fileprivate static func attribute<Value>(_ name: String, of element: AXUIElement) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? Value
    }
}

@MainActor
private final class AXSliderTarget: AdjustableSliderTarget {
    private let element: AXUIElement
    private let minimum: Double
    private let maximum: Double
    let label: String?

    init?(element: AXUIElement) {
        guard let minimum = Self.number(kAXMinValueAttribute, element: element),
              let maximum = Self.number(kAXMaxValueAttribute, element: element),
              minimum.isFinite, maximum.isFinite, maximum > minimum,
              Self.number(kAXValueAttribute, element: element)?.isFinite == true
        else { return nil }
        self.element = element
        AXUIElementSetMessagingTimeout(element, 0.2)
        self.minimum = minimum
        self.maximum = maximum
        self.label = AXSliderUnderCursorLocator.safeLabel(
            title: AXSliderUnderCursorLocator.attribute(kAXTitleAttribute, of: element),
            description: AXSliderUnderCursorLocator.attribute(kAXDescriptionAttribute, of: element)
        )
    }

    var normalizedValue: Double? {
        guard let value = Self.number(kAXValueAttribute, element: element),
              value.isFinite
        else { return nil }
        return min(1, max(0, (value - minimum) / (maximum - minimum)))
    }

    func setNormalizedValue(_ value: Double) -> Bool {
        guard value.isFinite, isUsable else { return false }
        let rawValue = minimum + min(1, max(0, value)) * (maximum - minimum)
        return AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, rawValue as CFNumber) == .success
    }

    private var isUsable: Bool {
        guard let role: String = AXSliderUnderCursorLocator.attribute(kAXRoleAttribute, of: element),
              role == kAXSliderRole as String,
              let enabled: Bool = AXSliderUnderCursorLocator.attribute(kAXEnabledAttribute, of: element),
              enabled
        else { return false }

        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success
            && settable.boolValue
    }

    private static func number(_ attribute: String, element: AXUIElement) -> Double? {
        let number: NSNumber? = AXSliderUnderCursorLocator.attribute(attribute, of: element)
        return number?.doubleValue
    }
}

private extension CGPoint {
    var isFinite: Bool { x.isFinite && y.isFinite }
}

private extension CGRect {
    var isUsable: Bool {
        origin.x.isFinite && origin.y.isFinite
            && size.width.isFinite && size.height.isFinite
            && size.width > 0 && size.height > 0
    }
}
