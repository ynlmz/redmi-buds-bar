/// Progress and outcome of a device shortcut, shown in the floating notice.
enum DeviceShortcutFeedback: Equatable {
    case message(String)
    case connecting
    case finishedConnecting(String)
}
