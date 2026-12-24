import Foundation

public enum KeyboardPage: Equatable {
    case letters
    case numbers
    case symbols
}

public enum ShiftState: Equatable {
    case off
    case shifted
    case capsLock

    public var isUppercased: Bool {
        self != .off
    }
}

public enum KeyboardRows {
    public static let lettersRow1 = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    public static let lettersRow2 = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    public static let lettersRow3 = ["z", "x", "c", "v", "b", "n", "m"]

    public static let numbersRow1 = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    public static let numbersRow2 = ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]
    public static let numbersRow3 = [".", ",", "?", "!", "'"]

    public static let symbolsRow1 = ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]
    public static let symbolsRow2 = ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]
    public static let symbolsRow3 = [".", ",", "?", "!", "'"]
}
