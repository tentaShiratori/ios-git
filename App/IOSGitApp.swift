import SwiftUI
import UIKit

@main
struct IOSGitApp: App {
    var body: some Scene {
        WindowGroup {
            DocumentsFolderListView()
        }
    }
}

extension View {
    /// `e2e/` の `screen.getByTestId` が読む識別子。
    func e2eTestId(_ id: String) -> some View {
        accessibilityIdentifier(id)
    }

    @ViewBuilder
    func e2eTestId(_ id: String?) -> some View {
        if let id {
            e2eTestId(id)
        } else {
            self
        }
    }

    /// ツールバーのボタン用。SwiftUI は同じ識別子をバー項目と中のボタンの両方に付けるので、
    /// バー項目側の識別子は外し、中のボタンだけに残す。
    func e2eToolbarTestId(_ id: String) -> some View {
        accessibilityIdentifier(id)
            .background {
                E2EToolbarTestId(identifier: id)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
    }
}

/// ツールバー項目の内側のボタンにだけ識別子を付ける。
private struct E2EToolbarTestId: UIViewRepresentable {
    var identifier: String

    func makeUIView(context: Context) -> E2EToolbarTestIdView {
        let view = E2EToolbarTestIdView()
        view.identifier = identifier
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: E2EToolbarTestIdView, context: Context) {
        uiView.identifier = identifier
        uiView.apply()
    }
}

private final class E2EToolbarTestIdView: UIView {
    var identifier = ""
    private var keepAlive: DispatchSourceTimer?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        apply()
        keepAlive?.cancel()
        keepAlive = nil
        guard window != nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(50), leeway: .milliseconds(10))
        timer.setEventHandler { [weak self] in
            self?.apply()
        }
        keepAlive = timer
        timer.resume()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        apply()
    }

    func apply() {
        guard !identifier.isEmpty else { return }
        var current: UIView? = self
        while let node = current {
            if String(describing: type(of: node)).contains("BarItemHost"),
               let elements = node.accessibilityElements,
               elements.count == 1 {
                let child = elements[0] as AnyObject
                if child.accessibilityIdentifier != identifier {
                    child.setValue(identifier, forKey: "accessibilityIdentifier")
                }
                if node.accessibilityIdentifier != nil {
                    node.accessibilityIdentifier = nil
                }
                return
            }
            current = node.superview
        }
    }
}
