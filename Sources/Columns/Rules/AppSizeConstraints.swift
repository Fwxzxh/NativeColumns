import Foundation

public enum AppSizeConstraints {
    public static func minimum(_ bundle: String) -> CGSize {
        let size: (Int, Int)
        switch bundle.lowercased() {
        case "com.mitchellh.ghostty": size = (90, 48)
        case "dev.zed.zed": size = (360, 240)
        case "com.apple.safari": size = (574, 220)
        case "com.apple.mobilesms": size = (660, 320)
        case "com.openai.codex", "com.spotify.client": size = (800, 600)
        case "com.hnc.discord": size = (800, 500)
        case "com.google.chrome": size = (500, 375)
        case "org.mozilla.firefox": size = (500, 120)
        case "app.zen-browser.zen": size = (500, 495)
        case "company.thebrowser.dia": size = (500, 420)
        case "com.microsoft.outlook": size = (930, 650)
        case "com.eltima.cmd1.pro.mas": size = (950, 550)
        default: size = (400, 250)
        }
        return CGSize(width: size.0, height: size.1)
    }
}

extension Strip {
    public func constrained(in area: CGRect, minimums: [UInt32: CGSize], focus: UInt32,
                            gap: CGFloat = 12) -> [UInt32: CGRect] {
        var copy = self
        return copy.scroll(in: area, minimums: minimums, focus: focus, gap: gap)
    }

    // Preview only the portion of the logical strip inside the viewport.
    public mutating func scroll(in area: CGRect, minimums: [UInt32: CGSize], focus: UInt32,
                                gap: CGFloat = 12) -> [UInt32: CGRect] {
        let box = area.insetBy(dx: gap, dy: gap)
        return allFrames(in: area, minimums: minimums, focus: focus, gap: gap)
            .filter { $0.value.intersects(box) }
    }

    public mutating func allFrames(in area: CGRect, minimums: [UInt32: CGSize], focus: UInt32,
                                   gap: CGFloat = 12) -> [UInt32: CGRect] {
        let box = area.insetBy(dx: gap, dy: gap)
        let shown = columns
        guard gap >= 0, area.width > 2 * gap, area.height > 2 * gap,
              let index = shown.firstIndex(where: { $0.ids.contains(focus) }),
              let needed = minimums[focus], needed.width <= box.width, needed.height <= box.height
        else { return [:] }

        func rows(_ column: Column) -> [UInt32] {
            let ids = column.ids
            let required = ids.reduce(gap * CGFloat(ids.count - 1)) { $0 + (minimums[$1]?.height ?? .infinity) }
            if required <= box.height { return ids }
            return [ids.contains(focus) ? focus : column.selected]
        }

        func place(_ ids: [UInt32], _ rect: CGRect) -> [UInt32: CGRect] {
            var remaining = rect.height - gap * CGFloat(ids.count - 1)
            var pending = ids
            var sizes: [UInt32: CGFloat] = [:]
            // Pin rows at their minimum, then divide the remaining space proportionally.
            func weight(_ id: UInt32) -> CGFloat { heights[id] ?? 1 / CGFloat(ids.count) }
            while !pending.isEmpty {
                let total = pending.reduce(CGFloat.zero) { $0 + weight($1) }
                guard let fixed = pending.first(where: { remaining * weight($0) / total < (minimums[$0]?.height ?? 0) }) else {
                    for id in pending { sizes[id] = remaining * weight(id) / total }
                    break
                }
                sizes[fixed] = minimums[fixed]?.height
                remaining -= sizes[fixed] ?? 0
                pending.removeAll { $0 == fixed }
            }
            var result: [UInt32: CGRect] = [:]
            var y = rect.minY
            for id in ids {
                let end = id == ids.last ? rect.maxY : (y + (sizes[id] ?? 0)).rounded()
                result[id] = CGRect(x: rect.minX, y: y, width: rect.width, height: end - y)
                y = end + gap
            }
            return result
        }

        var spans: [CGRect] = []
        var x: CGFloat = 0
        for column in shown {
            let minimum = column.ids.compactMap { minimums[$0]?.width }.max() ?? 0
            let preferred = column.full || shown.count == 1 ? box.width : ((box.width - gap) * column.width).rounded()
            let width = min(box.width, max(minimum, preferred))
            spans.append(CGRect(x: x, y: box.minY, width: width, height: box.height))
            x += width + gap
        }
        let target = spans[index]
        let limit = max(0, x - gap - box.width)
        // Scroll only far enough to reveal the focused column.
        offset = min(limit, max(0, min(target.minX, max(offset, target.maxX - box.width))))
        var result: [UInt32: CGRect] = [:]
        for (i, span) in spans.enumerated() {
            let frame = span.offsetBy(dx: box.minX - offset, dy: 0)
            let column = shown[i]
            if column.showsTabs, column.ids.allSatisfy({ id in
                guard let size = minimums[id] else { return false }
                return size.width <= frame.width && size.height + Self.tabInset <= frame.height
            }) {
                let shared = frame.divided(atDistance: Self.tabInset, from: .minYEdge).remainder
                for id in column.ids { result[id] = shared }
                continue
            }
            let ids = rows(column)
            guard ids.allSatisfy({ id in
                guard let size = minimums[id] else { return false }
                return size.width <= frame.width && size.height <= frame.height
            }) else { continue }
            result.merge(place(ids, frame)) { a, _ in a }
        }
        return result
    }
}
