import Columns
import SwiftUI

struct GapControls: View {
    @ObservedObject var model: Preferences
    @State private var linked = false
    @State private var editing: WritableKeyPath<Gaps, Int>?
    @State private var hovered: WritableKeyPath<Gaps, Int>?
    @State private var draft: Int?

    private var gaps: Gaps {
        guard let editing, let draft else { return model.config.gaps }
        return changing(editing, to: draft)
    }

    private func changing(_ key: WritableKeyPath<Gaps, Int>, to value: Int) -> Gaps {
        var next = model.config.gaps
        if linked && key != \.inner {
            next.left = value
            next.right = value
            next.top = value
            next.bottom = value
        } else {
            next[keyPath: key] = value
        }
        return next
    }

    private func apply(_ next: Gaps) {
        if next.valid && next != model.config.gaps { model.updateGaps?(next) }
    }

    private func row(_ title: String, _ symbol: String, _ key: WritableKeyPath<Gaps, Int>) -> some View {
        let value = gaps[keyPath: key]
        return HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 16)
                .foregroundStyle((editing ?? hovered) == key ? Color.accentColor : .secondary)
                .accessibilityHidden(true)
            Text(title).frame(width: 96, alignment: .leading)
            Slider(value: Binding(
                get: { Double(gaps[keyPath: key]) },
                set: { newValue in
                    if editing == key { draft = Int(newValue.rounded()) }
                    else { apply(changing(key, to: Int(newValue.rounded()))) }
                }), in: 0...80,
                onEditingChanged: { dragging in
                    if dragging {
                        editing = key
                    } else {
                        apply(gaps)
                        editing = nil
                        draft = nil
                    }
                })
                .accessibilityLabel(title)
                .accessibilityValue("\(value) puntos")
            Text("\(value) pt").monospacedDigit().frame(width: 43, alignment: .trailing)
            Stepper(title, value: Binding(
                get: { model.config.gaps[keyPath: key] },
                set: { apply(changing(key, to: $0)) }), in: 0...80)
                .labelsHidden().fixedSize()
        }
        .frame(height: 27).contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = key } else if hovered == key { hovered = nil }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Se aplica a todos los escritorios en tiling.").foregroundStyle(.secondary)
            GapPreview(gaps: gaps, active: editing ?? hovered, linked: linked)
                .frame(height: 122).padding(.bottom, 4)
            HStack {
                Text("Bordes exteriores").font(.headline)
                Spacer()
                Toggle("Vincular bordes", isOn: $linked).toggleStyle(.switch).controlSize(.small)
                    .help("Al ajustar un borde, los cuatro tomarán el mismo valor.")
            }
            row("Superior", "rectangle.topthird.inset.filled", \.top)
                .help("Se mide desde el área útil, debajo de la barra de menús.")
            row("Inferior", "rectangle.bottomthird.inset.filled", \.bottom)
            row("Izquierdo", "rectangle.leftthird.inset.filled", \.left)
            row("Derecho", "rectangle.rightthird.inset.filled", \.right)
            Divider()
            row("Entre ventanas", "rectangle.split.2x1", \.inner)
            HStack {
                Spacer()
                Button("Restablecer a 12 pt") { apply(Gaps()) }
                    .disabled(model.config.gaps == Gaps())
            }
        }
    }
}

private struct GapPreview: View {
    let gaps: Gaps
    let active: WritableKeyPath<Gaps, Int>?
    let linked: Bool

    private func band(_ key: WritableKeyPath<Gaps, Int>) -> some View {
        let highlighted = active == key || (linked && active != nil && active != \.inner && key != \.inner)
        return Color.accentColor.opacity(highlighted ? 0.95 : 0.09)
    }

    private func window(_ focused: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(0..<3) { _ in Circle().frame(width: 4, height: 4) }
                Spacer()
            }.padding(.horizontal, 7).frame(height: 13)
                .foregroundStyle(.secondary).background(.primary.opacity(0.06))
            Spacer(minLength: 0)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(
            focused ? Color.accentColor : Color.secondary.opacity(0.42), lineWidth: focused ? 1.5 : 1))
    }

    var body: some View {
        let scale = CGFloat(0.35)
        let gap = CGFloat(gaps.inner) * scale
        VStack(spacing: 0) {
            band(\.top).frame(height: CGFloat(gaps.top) * scale)
            HStack(spacing: 0) {
                band(\.left).frame(width: CGFloat(gaps.left) * scale)
                window(true)
                band(\.inner).frame(width: gap)
                VStack(spacing: 0) {
                    window(false)
                    band(\.inner).frame(height: gap)
                    window(false)
                }
                band(\.right).frame(width: CGFloat(gaps.right) * scale)
            }
            band(\.bottom).frame(height: CGFloat(gaps.bottom) * scale)
        }
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .accessibilityHidden(true)
    }
}
