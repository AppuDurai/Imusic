import Foundation

enum SleepTimer: Equatable {
    case off
    case minutes(Int)
    case endOfTrack

    var label: String {
        switch self {
        case .off: return "Off"
        case .minutes(let value): return "\(value) min"
        case .endOfTrack: return "End of track"
        }
    }
}
