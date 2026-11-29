import Foundation

enum AlertTone: String, CaseIterable, Codable, Identifiable {
    case stillChime
    case feltPiano
    case kalimba
    case glass
    case wood
    case tink
    case focusStart

    var id: Self { self }

    var displayName: String {
        switch self {
        case .stillChime: "Still chime"
        case .feltPiano: "Felt piano"
        case .kalimba: "Kalimba"
        case .glass: "Glass bell"
        case .wood: "Wood block"
        case .tink: "Soft tap"
        case .focusStart: "Focus start"
        }
    }

    /// `nil` denotes the macOS-provided Tink sound rather than an app bundle resource.
    var resourceName: String? {
        switch self {
        case .stillChime: "StillChime"
        case .feltPiano: "StillFeltPiano"
        case .kalimba: "StillKalimba"
        case .glass: "StillGlass"
        case .wood: "StillWood"
        case .tink: nil
        case .focusStart: "StillFocusStart"
        }
    }

    /// Timer sounds must be bundled so notifications can play them after Still quits.
    static let timerChoices: [Self] = [.stillChime, .feltPiano, .kalimba, .glass, .wood]
    static let inactivityChoices: [Self] = timerChoices + [.tink]
}
