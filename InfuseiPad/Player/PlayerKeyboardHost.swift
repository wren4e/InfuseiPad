import SwiftUI
import UIKit

/// Hardware keyboard bridge supporting Bluetooth, Smart Connector, and USB keyboards across iPadOS windows.
struct PlayerKeyboardHost: UIViewControllerRepresentable {
    var shouldHoldFocus: Bool
    var onKeyAction: (PlayerKeyAction) -> Void

    func makeUIViewController(context: Context) -> PlayerKeyboardHostViewController {
        let vc = PlayerKeyboardHostViewController()
        vc.shouldHoldFocus = shouldHoldFocus
        vc.onKeyAction = onKeyAction
        return vc
    }

    func updateUIViewController(_ uiViewController: PlayerKeyboardHostViewController, context: Context) {
        uiViewController.shouldHoldFocus = shouldHoldFocus
        uiViewController.onKeyAction = onKeyAction
        uiViewController.claimFocusIfNeeded()
    }
}

final class PlayerKeyboardHostViewController: UIViewController {
    var shouldHoldFocus: Bool = true
    var onKeyAction: ((PlayerKeyAction) -> Void)?
    private var observers: [NSObjectProtocol] = []

    override var canBecomeFirstResponder: Bool { true }
    override var prefersPointerLocked: Bool { false }

    override var keyCommands: [UIKeyCommand]? {
        let specs: [(input: String, title: String, action: Selector)] = [
            (UIKeyCommand.inputLeftArrow, "Seek Backward", #selector(handleLeftArrow)),
            (UIKeyCommand.inputRightArrow, "Seek Forward", #selector(handleRightArrow)),
            (UIKeyCommand.inputUpArrow, "Volume Up", #selector(handleUpArrow)),
            (UIKeyCommand.inputDownArrow, "Volume Down", #selector(handleDownArrow)),
            (" ", "Play / Pause", #selector(handleSpace))
        ]
        return specs.map { spec in
            let cmd = UIKeyCommand(title: spec.title, action: spec.action, input: spec.input, modifierFlags: [])
            cmd.wantsPriorityOverSystemBehavior = true
            return cmd
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let nc = NotificationCenter.default
        let names: [Notification.Name] = [
            UIWindow.didBecomeKeyNotification,
            UIApplication.didBecomeActiveNotification
        ]
        for name in names {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.claimFocusIfNeeded()
            })
        }
    }

    deinit {
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        claimFocusIfNeeded()
    }

    func claimFocusIfNeeded() {
        guard shouldHoldFocus, view.window != nil else { return }
        if !isFirstResponder {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.shouldHoldFocus, self.view.window != nil, !self.isFirstResponder else { return }
                _ = self.becomeFirstResponder()
            }
        }
    }

    @objc private func handleLeftArrow() { onKeyAction?(.seekBackward) }
    @objc private func handleRightArrow() { onKeyAction?(.seekForward) }
    @objc private func handleUpArrow() { onKeyAction?(.volumeUp) }
    @objc private func handleDownArrow() { onKeyAction?(.volumeDown) }
    @objc private func handleSpace() { onKeyAction?(.togglePause) }
}
