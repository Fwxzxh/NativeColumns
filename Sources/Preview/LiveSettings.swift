import AppKit
import Columns

// The manager validates the entire patch before touching UserDefaults.
struct MenuTiming: Codable, Equatable {
    // Optional for compatibility with menuTiming saved by 0.60–0.63.
    var focusMS: Int?
    var viewportMS: Int?
    var focusCurve: String?
    var delayMS = 140
    var slideMS = 380
    var rollDelayMS = 90
    var rollMS = 220
    var braking = 0.34
}

struct LiveSettings {
    static let flags = ["compactBar", "showSpaceNumber", "outline", "animateOutline", "automaticRadius", "continuousCorners"]
    static let ranges = ["focusMS": 0...650, "viewportMS": 0...650, "thickness": 1...5, "manualRadius": 0...48, "borderGap": 0...8,
                         "delayMS": 0...500, "slideMS": 100...650, "rollDelayMS": 0...500, "rollMS": 100...650]
    static let styles: [String: MotionStyle] = ["native": .native, "instant": .instant, "smooth": .smooth, "spring": .spring]
    static let colors: [String: Accent] = ["blue": .blue, "mint": .mint, "orange": .orange, "purple": .purple, "pink": .pink]
    static let fields = flags + ranges.keys.sorted() + ["style","accent","speed","braking","mode","focusCurve"]

    static func validate(_ patch: [String:String]) throws {
        for (key, value) in patch {
            let valid: Bool
            switch key {
            case "focusCurve": valid = ["follow","native","smooth","spring"].contains(value)
            case "style": valid = styles[value] != nil
            case "accent": valid = colors[value] != nil
            case "speed": valid = Double(value).map { (0.5...1.5).contains($0) } == true
            case "braking": valid = Double(value).map { (0.32...0.95).contains($0) } == true
            case "mode": valid = WriteMode(rawValue: value) != nil
            default:
                if flags.contains(key) { valid = Bool(value) != nil }
                else if let range = ranges[key], let number = Int(value) { valid = range.contains(number) }
                else { valid = false }
            }
            guard valid else { throw AgentError("invalid_setting", "Ajuste o valor no válido para \(key).") }
        }
    }

    @MainActor static func apply(_ patch: [String:String], to p: Preferences) throws -> [String:String] {
        try validate(patch)
        var timing = p.menuTiming
        for (key,value) in patch {
            switch key {
            case "compactBar": p.compactBar = Bool(value)!
            case "showSpaceNumber": p.showSpaceNumber = Bool(value)!
            case "outline": p.outline = Bool(value)!
            case "animateOutline": p.animateOutline = Bool(value)!
            case "automaticRadius": p.automaticRadius = Bool(value)!
            case "continuousCorners": p.continuousCorners = Bool(value)!
            case "thickness": p.thickness = Int(value)!
            case "manualRadius": p.manualRadius = Int(value)!
            case "borderGap": p.borderGap = Int(value)!
            case "style": p.motionStyle = styles[value]!
            case "speed": p.motionSpeed = Double(value)!
            case "mode": p.writeMode = WriteMode(rawValue: value)!
            case "accent": p.accent = colors[value]!
            case "focusMS": timing.focusMS = Int(value)
            case "viewportMS": timing.viewportMS = Int(value)
            case "focusCurve": timing.focusCurve = value
            case "delayMS": timing.delayMS = Int(value)!
            case "slideMS": timing.slideMS = Int(value)!
            case "rollDelayMS": timing.rollDelayMS = Int(value)!
            case "rollMS": timing.rollMS = Int(value)!
            case "braking": timing.braking = Double(value)!
            default: throw AgentError.usage
            }
        }
        if timing != p.menuTiming { p.menuTiming = timing }
        return ["compactBar":String(p.compactBar), "showSpaceNumber":String(p.showSpaceNumber),
                "outline":String(p.outline), "animateOutline":String(p.animateOutline),
                "automaticRadius":String(p.automaticRadius), "continuousCorners":String(p.continuousCorners),
                "thickness":String(p.thickness), "manualRadius":String(p.manualRadius), "borderGap":String(p.borderGap),
                "style":styles.first { $0.value == p.motionStyle }!.key, "speed":String(p.motionSpeed),
                "mode":p.writeMode.rawValue, "accent":colors.first { $0.value == p.accent }!.key,
                "focusMS":String(timing.focusMS ?? 180), "viewportMS":String(timing.viewportMS ?? 0),
                "focusCurve":timing.focusCurve ?? "follow", "delayMS":String(timing.delayMS), "slideMS":String(timing.slideMS),
                "rollDelayMS":String(timing.rollDelayMS), "rollMS":String(timing.rollMS), "braking":String(timing.braking)]
    }
}

enum SettingsRequest: Codable {
    case appearance([String:String])
    case shortcuts(String?, String?)

    init(arguments: [String]) throws {
        switch Array(arguments.prefix(2)) {
        case ["appearance","show"] where arguments.count == 2: self = .appearance([:])
        case ["appearance","set"] where arguments.count > 2:
            var values: [String:String] = [:]
            for pair in arguments.dropFirst(2) {
                let parts = pair.split(separator: "=", maxSplits: 1)
                guard parts.count == 2, values[String(parts[0])] == nil else { throw AgentError.usage }
                values[String(parts[0])] = String(parts[1])
            }
            try LiveSettings.validate(values)
            self = .appearance(values)
        case ["shortcuts","show"] where arguments.count == 2: self = .shortcuts(nil,nil)
        case ["shortcuts","set"] where arguments.count == 4: self = .shortcuts(arguments[2],arguments[3])
        case ["shortcuts","reset"] where arguments.count == 3: self = .shortcuts(arguments[2],nil)
        default: throw AgentError.usage
        }
    }

    @MainActor func execute(_ preferences: Preferences) throws -> Data {
        switch self {
        case .appearance(let patch): return try JSONEncoder().encode(LiveSettings.apply(patch, to: preferences))
        case .shortcuts(let action, let chord):
            let model = preferences.keyboard
            if let action { try model.change(action, chord) }
            return try JSONEncoder().encode(["shortcuts": model.report])
        }
    }
}
