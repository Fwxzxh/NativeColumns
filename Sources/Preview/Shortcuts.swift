import Carbon.HIToolbox
import Columns

struct Shortcut {
    let command: Command
    let code: Int
    let modifiers: UInt32

    init(_ command: Command, _ code: Int, shift: Bool = false, control: Bool = false) {
        self.command = command
        self.code = code
        self.modifiers = UInt32(optionKey | (shift ? shiftKey : 0) | (control ? controlKey : 0))
    }

    static let global = [
        Shortcut(.tile, kVK_ANSI_T),
        Shortcut(.toggleLayout, kVK_ANSI_L, shift: true),
        Shortcut(.restore, kVK_ANSI_T, shift: true),
        Shortcut(.settings, kVK_ANSI_Comma, control: true),
        Shortcut(.quit, kVK_ANSI_Q, control: true)
    ]
    static let floating = [Shortcut(.toggleFloating, kVK_Space, shift: true)]
    static let navigation = [
        Shortcut(.left, kVK_LeftArrow),
        Shortcut(.right, kVK_RightArrow),
        Shortcut(.moveLeft, kVK_LeftArrow, shift: true),
        Shortcut(.moveRight, kVK_RightArrow, shift: true),
        Shortcut(.swapLeft, kVK_LeftArrow, shift: true, control: true),
        Shortcut(.swapRight, kVK_RightArrow, shift: true, control: true),
        Shortcut(.up, kVK_UpArrow),
        Shortcut(.down, kVK_DownArrow),
        Shortcut(.swapUp, kVK_UpArrow, shift: true),
        Shortcut(.swapDown, kVK_DownArrow, shift: true),
        Shortcut(.groupLeft, kVK_ANSI_LeftBracket),
        Shortcut(.groupRight, kVK_ANSI_RightBracket),
        Shortcut(.previous, kVK_Tab),
        Shortcut(.firstColumn, kVK_Home),
        Shortcut(.lastColumn, kVK_End),
        Shortcut(.smaller, kVK_ANSI_Comma),
        Shortcut(.larger, kVK_ANSI_Period),
        Shortcut(.shrink, kVK_ANSI_Minus),
        Shortcut(.grow, kVK_ANSI_Equal),
        Shortcut(.balance, kVK_ANSI_B, shift: true),
        Shortcut(.fullWidth, kVK_ANSI_F, shift: true),
        Shortcut(.shorter, kVK_ANSI_Minus, shift: true),
        Shortcut(.taller, kVK_ANSI_Equal, shift: true),
        Shortcut(.resetHeight, kVK_ANSI_R, control: true)
    ]
}
