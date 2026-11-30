import AppKit

/// 메뉴 안에 넣는 슬라이더 한 줄: 제목, 지금 값(초), 슬라이더. 끄는 동안 바로 적용한다.
final class SliderMenuView: NSView {
    private let valueLabel = NSTextField(labelWithString: "")
    private let slider: NSSlider
    private let step: Double
    private let onChange: (Double) -> Void

    static func seconds(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.minimumIntegerDigits = 1
        return (formatter.string(from: NSNumber(value: value)) ?? "\(value)") + "초"
    }

    init(title: String, value: Double, range: ClosedRange<Double>, step: Double, onChange: @escaping (Double) -> Void) {
        self.step = step
        self.onChange = onChange
        slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 270, height: 52))

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .menuFont(ofSize: 0)
        titleLabel.frame = NSRect(x: 20, y: 28, width: 160, height: 18)
        addSubview(titleLabel)

        valueLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.frame = NSRect(x: 180, y: 28, width: 72, height: 18)
        addSubview(valueLabel)

        slider.frame = NSRect(x: 18, y: 6, width: 236, height: 20)
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(changed)
        addSubview(slider)

        valueLabel.stringValue = SliderMenuView.seconds(value)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func changed() {
        let value = (slider.doubleValue / step).rounded() * step
        valueLabel.stringValue = SliderMenuView.seconds(value)
        onChange(value)
    }
}
