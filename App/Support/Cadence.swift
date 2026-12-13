import Foundation

enum Cadence: String, CaseIterable, Identifiable {
    case halfSecond = "0.5 s"
    case oneSecond = "1 s"
    case twoSeconds = "2 s"
    case paused = "Paused"

    var id: String { rawValue }

    var interval: Duration {
        switch self {
        case .halfSecond: .milliseconds(500)
        case .oneSecond: .seconds(1)
        case .twoSeconds: .seconds(2)
        case .paused: .seconds(1)
        }
    }
}
