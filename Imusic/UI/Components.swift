import SwiftUI
import UIKit

struct OrangeSlider: UIViewRepresentable {
    @Binding var value: Float
    var range: ClosedRange<Float> = 0...1
    var onEditingChanged: ((Bool) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.minimumValue = range.lowerBound
        slider.maximumValue = range.upperBound
        slider.minimumTrackTintColor = UIColor(Theme.orange)
        slider.maximumTrackTintColor = UIColor(Theme.inactive)
        slider.thumbTintColor = UIColor(Theme.orange)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.started(_:)), for: .touchDown)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.ended(_:)), for: [.touchUpInside, .touchUpOutside])
        return slider
    }

    func updateUIView(_ uiView: UISlider, context: Context) {
        uiView.value = value
    }

    final class Coordinator: NSObject {
        var parent: OrangeSlider
        init(_ parent: OrangeSlider) { self.parent = parent }

        @objc func changed(_ slider: UISlider) { parent.value = slider.value }
        @objc func started(_ slider: UISlider) { parent.onEditingChanged?(true) }
        @objc func ended(_ slider: UISlider) { parent.onEditingChanged?(false) }
    }
}

struct ArtworkView: View {
    let path: String?
    var cornerRadius: CGFloat = 8

    var body: some View {
        Group {
            if let path, let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.black
                    Image(systemName: "music.note")
                        .font(Theme.font(.ui, size: 38, weight: .thin))
                        .foregroundColor(Theme.inactive)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Theme.hairline, lineWidth: 1))
    }
}

struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(Theme.font(.label, .footnote, weight: .semibold))
            .tracking(1.2)
            .foregroundColor(Theme.inactive)
    }
}

// MARK: - Rotary dial

struct Arc: View {
    var start: Double
    var end: Double
    var color: Color
    var width: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            Path { path in
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let radius = min(geo.size.width, geo.size.height) / 2 - width / 2 - 1
                path.addArc(center: center,
                            radius: radius,
                            startAngle: .degrees(start),
                            endAngle: .degrees(max(start, end)),
                            clockwise: false)
            }
            .stroke(color, lineWidth: width)
            .animation(nil)
        }
    }
}

struct Knob: View {
    @Binding var value: Float
    let range: ClosedRange<Float>
    let label: String
    var step: Float = 0.5
    var unit: String = ""
    var neutral: Float? = nil
    var toggleable: Bool = true
    var onValue: Float? = nil
    var formatter: ((Float) -> String)? = nil

    @State private var base: Float = 0
    @State private var dragging = false
    @State private var lastActive: Float? = nil

    private var resolvedNeutral: Float {
        neutral ?? (range.contains(0) ? 0 : range.lowerBound)
    }

    private var isOn: Bool {
        !toggleable || abs(value - resolvedNeutral) > 0.0001
    }

    private var activeColor: Color { isOn ? Theme.orange : Theme.inactive }

    private var isBipolar: Bool { range.lowerBound < 0 && range.upperBound > 0 }

    private var fallbackOnValue: Float {
        if let onValue { return onValue }
        return isBipolar ? 3 : range.lowerBound + (range.upperBound - range.lowerBound) * 0.25
    }

    private var fraction: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(min(1, max(0, (value - range.lowerBound) / span)))
    }

    private var display: String {
        if let formatter { return formatter(value) }
        return String(format: "%+.1f%@", value, unit)
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Arc(start: -135, end: 135, color: Theme.hairline)
                Arc(start: -135, end: -135 + 270 * Double(fraction), color: activeColor)
                    .shadow(color: isOn ? Theme.orange.opacity(0.55) : .clear, radius: isOn ? 7 : 0)
                Circle()
                    .fill(Color.black)
                    .overlay(Circle().stroke(activeColor, lineWidth: 1))
                    .shadow(color: isOn ? Theme.orange.opacity(0.45) : .clear, radius: isOn ? 7 : 0)
                    .padding(9)
                Rectangle()
                    .fill(activeColor)
                    .frame(width: 2.5, height: 15)
                    .offset(y: -19)
                    .rotationEffect(.degrees(-135 + 270 * Double(fraction)))
                    .shadow(color: isOn ? Theme.orange.opacity(0.7) : .clear, radius: isOn ? 4 : 0)
            }
            .frame(width: 66, height: 66)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard isOn else { return }
                        if !dragging {
                            dragging = true
                            base = value
                            Haptics.prepareDial()
                        }
                        let span = range.upperBound - range.lowerBound
                        let delta = Float(-gesture.translation.height / 140) * span
                        let raw = min(range.upperBound, max(range.lowerBound, base + delta))
                        let stepped = step > 0 ? (raw / step).rounded() * step : raw
                        let clamped = min(range.upperBound, max(range.lowerBound, stepped))
                        if clamped != value {
                            value = clamped
                            Haptics.tick()
                        }
                    }
                    .onEnded { _ in dragging = false }
            )
            .onTapGesture(count: 2) {
                Haptics.changed()
                if isOn {
                    lastActive = value
                    value = resolvedNeutral
                } else {
                    value = lastActive ?? fallbackOnValue
                }
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.6)
                    .onEnded { _ in
                        Haptics.changed()
                        value = resolvedNeutral
                        lastActive = nil
                    }
            )

            Text(label)
                .font(Theme.font(.label, .caption, weight: .semibold))
                .foregroundColor(activeColor)
                .lineLimit(1)
            Text(display)
                .font(Theme.font(.mono, .caption2, weight: .bold))
                .foregroundColor(activeColor)
                .lineLimit(1)
        }
        .frame(width: 78)
    }
}

struct OrangeToggle: View {
    @Binding var isOn: Bool
    let label: String

    var body: some View {
        Button(action: {
            isOn.toggle()
            Haptics.changed()
        }) {
            HStack {
                Text(label)
                    .font(Theme.font(.ui, .body))
                    .foregroundColor(isOn ? Theme.text : Theme.inactive)
                Spacer(minLength: 8)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(isOn ? Theme.orange : Theme.hairline)
                        .overlay(Capsule().stroke(isOn ? Theme.orange : Theme.inactive, lineWidth: 1))
                    Circle()
                        .fill(isOn ? Color.black : Theme.inactive)
                        .frame(width: 20, height: 20)
                        .offset(x: isOn ? 18 : 0)
                        .animation(.easeInOut(duration: 0.15), value: isOn)
                }
                .frame(width: 44, height: 26)
                .shadow(color: isOn ? Theme.orange.opacity(0.6) : .clear, radius: isOn ? 7 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
