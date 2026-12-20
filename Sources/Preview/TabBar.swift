import Columns
import SwiftUI

private struct TabRow: View {
    let items: [MenuWindow]
    let selection: UInt32
    let width: CGFloat
    let accent: Color
    let motion: Animation?
    let choose: (SavedWindow) -> Void
    @State private var hover: UInt32?
    @Namespace private var indicator

    var body: some View {
        let cell = max(88, (width - 8) / CGFloat(items.count))
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(items) { item in
                        let selected = selection == item.id
                        Button { choose(item.record) } label: {
                            HStack(spacing: 6) {
                                if let icon = item.icon {
                                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                                }
                                Text(item.name).font(.system(size: 12, weight: selected ? .semibold : .regular))
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            .padding(.horizontal, 8).frame(width: cell, height: 26)
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 7).fill(accent.opacity(0.19))
                                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(accent.opacity(0.5)))
                                        .matchedGeometryEffect(id: "selection", in: indicator)
                                } else if hover == item.id {
                                    RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(0.08))
                                }
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(item.id).help(item.name)
                        .accessibilityIdentifier("nativecolumns.tab.\(item.id)")
                        .accessibilityLabel(item.name).accessibilityAddTraits(selected ? .isSelected : [])
                        .onHover { over in hover = over ? item.id : (hover == item.id ? nil : hover) }
                    }
                }.animation(motion, value: selection)
            }
            .onChange(of: selection, initial: true) { old, new in
                withAnimation(old == new ? nil : motion) { reader.scrollTo(new, anchor: .center) }
            }
        }
        .padding(4).frame(width: width, height: 34)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.14)))
    }
}

private final class TabPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "NativeColumns Tabs"
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
        isMovable = false
        level = .normal
    }

    func present(_ row: TabRow, frame: CGRect, above id: UInt32) {
        if let host = contentView as? NSHostingView<TabRow> {
            host.rootView = row
        } else {
            contentView = NSHostingView(rootView: row)
        }
        setFrame(frame, display: true)
        order(.above, relativeTo: Int(id))
    }
}

@MainActor
final class TabBars {
    private var panels: [UInt32: TabPanel] = [:]
    private var members: [UInt32: Window] = [:]
    private var sharedOwners = Set<pid_t>()
    private var presentation = TabPresentationCache()
    var choose: ((SavedWindow) -> Void)?

    func hide() {
        for panel in panels.values { panel.orderOut(nil) }
    }

    func clear() {
        hide()
        panels.removeAll()
        members.removeAll()
        sharedOwners.removeAll()
        presentation = TabPresentationCache()
    }

    func prepare(_ strip: Strip, windows: [Window], refreshTitles: Bool) {
        let ids = Set(strip.tabGroups.flatMap(\.ids))
        guard !ids.isEmpty else { clear(); return }
        var seen = Set<pid_t>()
        sharedOwners.removeAll(keepingCapacity: true)
        members.removeAll(keepingCapacity: true)
        for window in windows where ids.contains(window.id) {
            members[window.id] = window
            if !seen.insert(window.record.pid).inserted { sharedOwners.insert(window.record.pid) }
        }
        // Full scans also cover applications that omit title notifications.
        presentation.retain(ids, refreshTitles: refreshTitles)
    }

    func titleChanged(owner: pid_t, element: AXUIElement?) -> Bool {
        guard sharedOwners.contains(owner) else { return false }
        let id = element.flatMap { ax in
            members.values.first { $0.record.pid == owner && CFEqual($0.ax, ax) }?.id
        }
        return presentation.invalidateTitle(owner: owner, window: id)
    }

    private func item(_ window: Window) -> MenuWindow {
        presentation.item(for: window.record, needsTitle: sharedOwners.contains(window.record.pid),
                          name: window.app.localizedName ?? "Ventana", icon: window.app.icon) {
            Performance.shared.measure(.tabTitleRead) { attribute(window.ax, kAXTitleAttribute) as? String }
        }
    }

    func sync(_ strip: Strip, frames: [UInt32: CGRect], desktop: Desktop, preferences: Preferences) {
        guard !members.isEmpty, let screen = NSScreen.screens.first,
              Desktop.currentID() == desktop.id else { hide(); return }
        var live = Set<UInt32>()
        let timing = Timing(style: preferences.motionStyle, speed: preferences.motionSpeed, distance: 140,
                            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let motion = timing.style.layerCurve.map { curve in
            var a: [Float] = [0,0], b: [Float] = [0,0]
            curve.getControlPoint(at: 1, values: &a)
            curve.getControlPoint(at: 2, values: &b)
            return Animation.timingCurve(Double(a[0]), Double(a[1]), Double(b[0]), Double(b[1]), duration: timing.duration)
        }
        for group in strip.tabGroups {
            guard let key = group.ids.min(), let frame = frames[group.selected],
                  group.ids.allSatisfy({ frames[$0] == frame && members[$0]?.record.space == desktop.id })
            else { continue }
            let visible = frame.intersection(desktop.area)
            guard visible.width >= 96, desktop.contains(group.selected) else { continue }
            let width = min(visible.width, 8 + 152 * CGFloat(group.ids.count))
            let rect = CGRect(x: (visible.midX - width / 2).rounded(),
                              y: screen.frame.maxY - frame.minY + 6, width: width, height: 34)
            let labels = group.ids.compactMap { id in members[id].map { item($0) } }
            let row = TabRow(items: labels, selection: group.selected,
                             width: width, accent: Color(nsColor: preferences.accent.color),
                             motion: motion) { [weak self] record in
                guard let self, self.panels[key]?.isVisible == true,
                      self.members[record.id]?.record.matches(record) == true,
                      Desktop.currentID() == record.space else { return }
                self.choose?(record)
            }
            let panel = panels[key] ?? TabPanel()
            panels[key] = panel
            live.insert(key)
            panel.present(row, frame: rect, above: group.selected)
        }
        for key in Set(panels.keys).subtracting(live) { panels.removeValue(forKey: key)?.orderOut(nil) }
    }
}
