import Foundation
import SwiftUI
import AppKit

enum VeilStyle: String, CaseIterable, Identifiable {
    case frostedLight = "Frost"
    case obsidian = "Obsidian"
    case aurora = "Aurora"

    var id: String { rawValue }
}

enum VeilLockPhase: Equatable {
    case open
    case sealing
    case locked
    case unlocked
}

@MainActor
final class VeilState: ObservableObject {
    @Published var isActive: Bool = false
    @Published var isCurtainDown: Bool = false
    @Published var isRevealed: Bool = false
    @Published var lockPhase: VeilLockPhase = .open
    @Published var sealPulse: Bool = false
    @Published var isAuthenticating: Bool = false
    @Published var style: VeilStyle = .frostedLight
    @Published var now: Date = Date()
    @Published var isHoveringControls: Bool = false

    private var clockTimer: Timer?

    func startClock() {
        now = Date()
        clockTimer?.invalidate()
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.now = Date()
            }
        }
    }

    func stopClock() {
        clockTimer?.invalidate()
        clockTimer = nil
    }
}
