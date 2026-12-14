// The panel of the menu: the title, then the temperatures, with a °C/°F switch, and the fans next to them. When it is
// higher than the screen (Apple silicon Macs have dozens of temperatures), the whole panel scrolls, so that the menu
// fits.

import AppKit

final class SensorsView: NSView {
    private static let rowHeight: CGFloat = 19
    private static let margin: CGFloat = 14

    private var sensors: HostSensors
    private var temperatureLabels: [String: NSTextField] = [:]
    private var fanLabels: [String: NSTextField] = [:]
    private let unitControl = NSSegmentedControl(labels: ["°C", "°F"], trackingMode: .selectOne, target: nil, action: nil)

    private static let fahrenheitKey = "Fahrenheit"
    private var usesFahrenheit: Bool {
        if let fahrenheit = UserDefaults.standard.object(forKey: Self.fahrenheitKey) as? Bool {
            return fahrenheit
        }
        return !Locale.current.usesMetricSystem
    }

    init(sensors: HostSensors, maximumHeight: CGFloat) {
        self.sensors = sensors
        super.init(frame: .zero)
        layOut(maximumHeight: maximumHeight)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// New values for the same sensors: the labels change in place, also while the menu is open
    func update(_ sensors: HostSensors) {
        self.sensors = sensors
        for temperature in sensors.temperatures {
            temperatureLabels[temperature.key]?.stringValue = format(temperature)
        }
        for fan in sensors.fans {
            fanLabels[fan.name]?.stringValue = Self.format(fan)
        }
    }

    private func layOut(maximumHeight: CGFloat) {
        let title = NSTextField(labelWithString: NSLocalizedString("sensors", comment: ""))
        title.font = .systemFont(ofSize: 17, weight: .bold)

        var columns: [NSView] = []
        if !sensors.temperatures.isEmpty {
            unitControl.selectedSegment = usesFahrenheit ? 1 : 0
            unitControl.controlSize = .small
            unitControl.target = self
            unitControl.action = #selector(unitChanged)
            let rows = sensors.temperatures.map { temperature -> (String, NSTextField) in
                let value = Self.valueLabel(format(temperature))
                temperatureLabels[temperature.key] = value
                return (temperature.name, value)
            }
            columns.append(column(symbol: ["thermometer.medium", "thermometer"], accessory: unitControl, rows: rows))
        }
        if !sensors.fans.isEmpty {
            let rows = sensors.fans.map { fan -> (String, NSTextField) in
                let value = Self.valueLabel(Self.format(fan))
                fanLabels[fan.name] = value
                return (fan.name, value)
            }
            columns.append(column(symbol: ["fan", "fanblades", "wind"], accessory: nil, rows: rows))
        }

        let columnStack = NSStackView(views: columns)
        columnStack.orientation = .horizontal
        columnStack.alignment = .top
        columnStack.spacing = 40
        let stack = NSStackView(views: [title, columnStack])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = FlippedView()
        content.addSubview(stack)
        // Not edgeInsets, which a stack view aligned to the leading edge does not keep on the trailing one
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.margin),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.margin),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -6),
        ])
        // The grids only know their size after a first layout
        content.setFrameSize(content.fittingSize)
        content.layoutSubtreeIfNeeded()
        content.setFrameSize(content.fittingSize)

        let size = content.frame.size
        guard size.height > maximumHeight else {
            addSubview(content)
            setFrameSize(size)
            return
        }
        let scrollerWidth = NSScroller.scrollerWidth(for: .regular, scrollerStyle: NSScroller.preferredScrollerStyle)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: size.width + scrollerWidth, height: maximumHeight))
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = content
        addSubview(scrollView)
        setFrameSize(scrollView.frame.size)
    }

    /// An icon and an optional control above a grid of names and values
    private func column(symbol: [String], accessory: NSView?, rows: [(String, NSTextField)]) -> NSView {
        let icon = NSImageView()
        icon.image = symbol.lazy.compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }.first
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        icon.contentTintColor = .labelColor

        let grid = NSGridView(views: rows.map { name, value in
            let nameLabel = NSTextField(labelWithString: name)
            nameLabel.textColor = .secondaryLabelColor
            return [nameLabel, value]
        })
        grid.rowSpacing = Self.rowHeight - NSFont.systemFontSize - 4
        grid.columnSpacing = 24
        if grid.numberOfColumns == 2 {
            grid.column(at: 1).xPlacement = .trailing
        }

        let header = NSGridView(views: [[icon, accessory ?? NSGridCell.emptyContentView]])
        header.column(at: 1).xPlacement = .trailing
        header.rowAlignment = .none

        let stack = NSStackView(views: [header, grid])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        header.translatesAutoresizingMaskIntoConstraints = false
        header.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
        // As high as its rows, at the top of the panel, also next to a longer column
        for view in [grid, header, stack] {
            view.setContentHuggingPriority(.required, for: .vertical)
        }
        return stack
    }

    @objc private func unitChanged() {
        UserDefaults.standard.set(unitControl.selectedSegment == 1, forKey: Self.fahrenheitKey)
        update(sensors)
    }

    private func format(_ temperature: HostSensors.Temperature) -> String {
        usesFahrenheit
            ? String(format: "%.0f °F", temperature.celsius * 9 / 5 + 32)
            : String(format: "%.0f °C", temperature.celsius)
    }

    private static func format(_ fan: HostSensors.Fan) -> String {
        String(format: "%.0f rpm", fan.rpm)
    }

    private static func valueLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        label.alignment = .right
        return label
    }
}

/// The panel, which as the document of a scroll view starts at the top
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
