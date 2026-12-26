import BudsProtocol

/// On/off settings stored on the earbuds.
enum BudsToggle: CaseIterable {
    case wearingDetection, adaptiveNoiseCancelling, adaptiveSound, doubleConnection, autoAnswer

    var title: String {
        switch self {
        case .wearingDetection: tr("Wearing detection")
        case .adaptiveNoiseCancelling: tr("Adaptive noise cancelling")
        case .adaptiveSound: tr("Adaptive sound")
        case .doubleConnection: tr("Dual device connection")
        case .autoAnswer: tr("Auto-answer calls")
        }
    }
}

extension BudsViewModel {
    /// Nil if the model lacks the setting or the earbuds have not reported it yet.
    func value(of toggle: BudsToggle) -> Bool? {
        switch toggle {
        case .wearingDetection: budsModel.supportsWearingDetection ? state.wearingDetection : nil
        case .adaptiveNoiseCancelling: budsModel.supportsAdaptiveNoiseCancelling ? state.adaptiveNoiseCancelling : nil
        case .adaptiveSound: budsModel.supportsAdaptiveSound ? state.adaptiveSound : nil
        case .doubleConnection: budsModel.supportsDoubleConnection ? state.doubleConnection : nil
        case .autoAnswer: budsModel.supportsAutoAnswer ? state.autoAnswer : nil
        }
    }

    func set(_ toggle: BudsToggle, to on: Bool) {
        switch toggle {
        case .wearingDetection: setWearingDetection(on)
        case .adaptiveNoiseCancelling: setAdaptiveNoiseCancelling(on)
        case .adaptiveSound: setAdaptiveSound(on)
        case .doubleConnection: setDoubleConnection(on)
        case .autoAnswer: setAutoAnswer(on)
        }
    }
}
