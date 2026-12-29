import UIKit

// VoiceRecorderView
// =================
// Takes the tool pill's place while the microphone is on: ✕, the sound wave, the time and the
// stop button, in the pill's own shape and the keyboard's greys. Mirrors the Android view.

final class VoiceRecorderView: UIView {
    static let height: CGFloat = 44
    private static let waveHeight: CGFloat = 28
    private static let stopDisc: CGFloat = 31
    private static let stopSquare: CGFloat = 10

    var onCancel: (() -> Void)?
    var onStop: (() -> Void)?

    let cancelButton = UIButton(type: .custom)
    let stopButton = UIButton(type: .custom)
    private let wave = SoundWaveView()
    private let time = UILabel()
    private var shownSeconds = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.borderWidth = 1.3
        layer.cornerRadius = Self.height / 2

        cancelButton.setImage(
            UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)),
            for: .normal
        )
        cancelButton.tintColor = .label
        cancelButton.accessibilityLabel = VoiceCopy.discard
        cancelButton.addAction(UIAction { [weak self] _ in self?.onCancel?() }, for: .touchUpInside)
        stopButton.accessibilityLabel = VoiceCopy.stop
        stopButton.addAction(UIAction { [weak self] _ in self?.onStop?() }, for: .touchUpInside)
        time.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        time.textColor = .label
        time.setContentCompressionResistancePriority(.required, for: .horizontal)
        time.setContentHuggingPriority(.required, for: .horizontal)

        for view in [cancelButton, wave, time, stopButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            cancelButton.leadingAnchor.constraint(equalTo: leadingAnchor),
            cancelButton.widthAnchor.constraint(equalToConstant: Self.height),
            cancelButton.heightAnchor.constraint(equalToConstant: Self.height),
            wave.leadingAnchor.constraint(equalTo: cancelButton.trailingAnchor),
            wave.heightAnchor.constraint(equalToConstant: Self.waveHeight),
            time.leadingAnchor.constraint(equalTo: wave.trailingAnchor, constant: 12),
            stopButton.leadingAnchor.constraint(equalTo: time.trailingAnchor, constant: 6),
            stopButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            stopButton.widthAnchor.constraint(equalToConstant: Self.height),
            stopButton.heightAnchor.constraint(equalToConstant: Self.height),
        ])
        updateColors()
        setElapsed(0)
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    func setElapsed(_ elapsed: TimeInterval) {
        let seconds = Int(elapsed)
        guard seconds != shownSeconds else { return }
        shownSeconds = seconds
        time.text = Self.timeText(seconds)
    }

    // `height` is 0...1 of the wave (Loudness.height).
    func addBar(_ height: Float) { wave.add(CGFloat(height)) }

    func reset() {
        wave.clear()
        setElapsed(0)
    }

    static func timeText(_ seconds: Int) -> String {
        String(format: "%d:%02d", locale: Locale(identifier: "en_US_POSIX"), seconds / 60, seconds % 60)
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateColors()
    }

    private func updateColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let accent = GlassColorSpec.voiceAccent(isDark: isDark)
        backgroundColor = GlassColorSpec.backgroundColor(isDark: isDark)
        layer.borderColor = accent.cgColor
        wave.color = accent
        stopButton.setImage(Self.stopImage(disc: accent, square: GlassColorSpec.voiceStopMark(isDark: isDark)), for: .normal)
    }

    private static func stopImage(disc: UIColor, square: UIColor) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: stopDisc, height: stopDisc)
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            disc.setFill()
            UIBezierPath(ovalIn: bounds).fill()
            square.setFill()
            let inset = (stopDisc - stopSquare) / 2
            UIBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerRadius: 2).fill()
        }
    }
}

// The newest sound at the right, moving left.
private final class SoundWaveView: UIView {
    private static let pitch: CGFloat = 6
    private static let bar: CGFloat = 3
    private static let limit = 200

    var color = UIColor.label { didSet { setNeedsDisplay() } }
    private var bars: [CGFloat] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    func add(_ height: CGFloat) {
        bars.append(height)
        if bars.count > Self.limit { bars.removeFirst() }
        setNeedsDisplay()
    }

    func clear() {
        bars = []
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        color.setFill()
        for i in 0..<Int(bounds.width / Self.pitch) {
            let height = i < bars.count ? bars[bars.count - 1 - i] : CGFloat(Loudness.flat)
            let h = max(Self.bar, height * bounds.height)
            let x = bounds.width - Self.bar - CGFloat(i) * Self.pitch
            UIBezierPath(
                roundedRect: CGRect(x: x, y: (bounds.height - h) / 2, width: Self.bar, height: h),
                cornerRadius: Self.bar / 2
            ).fill()
        }
    }
}
