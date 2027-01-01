import AppKit
import SwiftUI

enum ScratchpadLayout {
    static let toolbarBottom: CGFloat = 58
    static let gap: CGFloat = 18

    // WindowServer coordinates start at the top of the visible desktop.
    static func contentArea(_ area: CGRect) -> CGRect {
        let top = toolbarBottom + 12
        return CGRect(x: area.minX + gap, y: area.minY + top,
                      width: max(0, area.width - gap * 2), height: max(0, area.height - top - gap))
    }

    struct Member {
        let id: UInt32
        let size: CGSize
        let flexible: Bool
        var minimum = CGSize(width: 400, height: 250)
        var floorSize: CGSize {
            guard flexible else { return size }
            return CGSize(width: min(size.width, minimum.width), height: min(size.height, minimum.height))
        }
    }

    // Only take space from windows that have room above their minimum.
    private static func fit(_ sizes: [CGFloat], minimums: [CGFloat], within limit: CGFloat) -> [CGFloat] {
        let available = limit - gap * CGFloat(sizes.count - 1)
        let total = sizes.reduce(0, +)
        guard total > available else { return sizes }
        let minimum = minimums.reduce(0, +)
        guard available > minimum else { return minimums }
        let fraction = (available - minimum) / (total - minimum)
        return zip(sizes, minimums).map { size, floorSize in
            floorSize + floor((size - floorSize) * fraction)
        }
    }

    // Preserve free positioning between arrangements. Wrap only when even
    // the minimum widths cannot share one row.
    static func frames(_ members: [Member], in area: CGRect) -> [UInt32: CGRect] {
        let box = contentArea(area)
        guard !members.isEmpty, !box.isEmpty else { return [:] }
        var rows: [[Member]] = [[]]
        var used: CGFloat = 0
        for item in members {
            let width = item.floorSize.width
            if used > 0 && used + gap + width > box.width {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append(item)
            used += (used > 0 ? gap : 0) + width
        }
        let heights = fit(rows.map { $0.map { $0.size.height }.max() ?? 0 },
                          minimums: rows.map { $0.map { $0.floorSize.height }.max() ?? 0 },
                          within: box.height)
        let total = heights.reduce(0,+) + gap * CGFloat(rows.count - 1)
        var y = box.midY - total / 2
        var result: [UInt32: CGRect] = [:]
        for (row, height) in zip(rows, heights) {
            let widths = fit(row.map { $0.size.width }, minimums: row.map { $0.floorSize.width }, within: box.width)
            let length = widths.reduce(0,+) + gap * CGFloat(row.count - 1)
            var x = box.midX - length / 2
            for (item, width) in zip(row, widths) {
                let h = min(height, item.size.height)
                let top = y + (height - h) / 2
                let lower = max(area.minY, min(box.minY, area.maxY - h))
                result[item.id] = CGRect(x: max(area.minX, x.rounded()),
                    y: max(lower, min(top.rounded(), box.maxY - h)), width: width, height: h)
                x += width + gap
            }
            y += height + gap
        }
        return result
    }
}

@MainActor
final class ScratchpadShade: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        title = "NativeColumns · Escritorio flotante"
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        hasShadow = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
    }

    var onDismiss: (() -> Void)?
    var onAdd: (() -> Void)?
    private(set) var empty = false
    override var canBecomeKey: Bool { empty }
    override func sendEvent(_ event: NSEvent) {
        if empty, event.type == .keyDown {
            if event.keyCode == 53 { onDismiss?(); return }
            if event.keyCode == 36 && !event.isARepeat { onAdd?(); return }
        }
        super.sendEvent(event)
    }
    override var canBecomeMain: Bool { false }

    func show(below id: UInt32?, dim: Double) {
        guard let screen = NSScreen.screens.first else { return }
        if frame != screen.visibleFrame { setFrame(screen.visibleFrame, display: false) }
        backgroundColor = NSColor.black.withAlphaComponent(min(0.7, max(0.1, dim)))
        if let id {
            if empty {
                orderOut(nil)
                level = .normal
                contentView = NSView()
                empty = false
                ignoresMouseEvents = true
            }
            order(.below, relativeTo: Int(id))
        } else {
            if !empty {
                // A nonactivating panel at normal level can land behind the front app.
                // Keep the empty desktop above it and below the floating toolbar.
                level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
                empty = true
                ignoresMouseEvents = false
                let host = NSHostingView(rootView: EmptyScratchpad(
                    add: { [weak self] in self?.onAdd?() },
                    dismiss: { [weak self] in self?.onDismiss?() }))
                host.sizingOptions = []
                contentView = host
            }
            orderFrontRegardless()
            if !(NSApp.keyWindow is ScratchpadPicker) { makeKey() }
        }
    }
}

private struct EmptyScratchpad: View {
    let add: () -> Void
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle()).onTapGesture(perform: dismiss)
            VStack(spacing: 14) {
                Image(systemName: "square.stack.3d.up").font(.system(size: 36, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 74, height: 74)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 21))
                Text("Scratchpad vacío").font(.title2.bold())
                Text("Las apps que añadas aquí estarán\ndisponibles en todos tus escritorios.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button(action: add) { Label("Añadir aplicación", systemImage: "plus") }
                    .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 5)
                Text("↩ para añadir   ·   Esc para cerrar").font(.caption).foregroundStyle(.secondary)
            }
            .padding(28).frame(width: 348).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.primary.opacity(0.14)))
            .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
