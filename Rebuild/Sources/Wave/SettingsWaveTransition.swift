import UIKit
import SwiftUI

/// 设置 ⇄ 故障报告 的切换波浪（DistortionWavesKit，MIT，Jakub Antalik；见 LICENSES/DistortionWaves-MIT.txt）。
/// 只在 iOS 17 及以上播放；更低版本，或开了「减少动态效果」，直接用原来的切换。
enum SettingsWave {
    static var canPlay: Bool {
        if #available(iOS 17.0, *) { return !UIAccessibility.isReduceMotionEnabled }
        return false
    }

    /// 光源：屏幕底部的一条（与安卓版一致）
    static func source(for size: CGSize) -> CGRect {
        CGRect(x: 20, y: size.height - 92, width: size.width - 40, height: 58)
    }

    /// 截取屏幕上正在显示的视图（能截到系统渲染的内容，例如相机预览）
    static func shotHierarchy(of view: UIView, size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            _ = view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
    }

    /// 把一个视图的当前样子画成图片（离屏也可以）
    static func snapshot(of view: UIView, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            view.layer.render(in: ctx.cgContext)
        }
    }
}

/// 波浪的舞台：两张截图，一个开关。翻转开关 = 播放。
@available(iOS 17.0, *)
private struct SettingsWaveStage: View {
    let content: UIImage
    let revealed: UIImage
    let startRevealed: Bool
    let source: CGRect
    let onFinish: () -> Void

    @State private var isRevealed: Bool

    init(content: UIImage, revealed: UIImage, startRevealed: Bool, source: CGRect, onFinish: @escaping () -> Void) {
        self.content = content
        self.revealed = revealed
        self.startRevealed = startRevealed
        self.source = source
        self.onFinish = onFinish
        _isRevealed = State(initialValue: startRevealed)
    }

    private var style: DistortionWaveStyle {
        var s = DistortionWaveStyle.vertical
        s.aberration = 0.35          // dsh-go 的 App 里实际用的色散值（库里的默认是 0.78）
        return s
    }

    var body: some View {
        DistortionWave(isRevealed: isRevealed, source: source, style: style, onFinish: onFinish) {
            Image(uiImage: content).resizable().ignoresSafeArea()
        } revealed: {
            Image(uiImage: revealed).resizable().ignoresSafeArea()
        }
        .ignoresSafeArea()
        .onAppear {
            // 先让第一帧显示起点画面，再翻转，动画才会开始
            DispatchQueue.main.async { isRevealed = !startRevealed }
        }
    }
}

@available(iOS 17.0, *)
enum SettingsWaveRunner {
    /// 在 host 上播一次波浪；结束后移除覆盖层，再调用 completion
    static func play(on host: UIViewController, content: UIImage, revealed: UIImage, forward: Bool, completion: @escaping () -> Void) {
        let size = host.view.bounds.size
        let src = SettingsWave.source(for: size)
        var hosting: UIHostingController<SettingsWaveStage>?
        let stage = SettingsWaveStage(content: content, revealed: revealed, startRevealed: !forward, source: src) {
            if let hc = hosting {
                hc.willMove(toParent: nil)
                hc.view.removeFromSuperview()
                hc.removeFromParent()
            }
            completion()
        }
        let hc = UIHostingController(rootView: stage)
        hosting = hc
        hc.view.backgroundColor = .clear
        host.addChild(hc)
        hc.view.frame = host.view.bounds
        hc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.addSubview(hc.view)
        hc.didMove(toParent: host)
    }
}

/// 设置页的导航：前进（进入故障报告）与返回（离开故障报告）
@available(iOS 17.0, *)
enum SettingsWaveNav {
    static func forward(nav: UINavigationController, to: UIViewController) {
        let size = nav.view.bounds.size
        nav.view.layoutIfNeeded()
        let content = SettingsWave.snapshot(of: nav.view, size: size)      // 现在看到的（设置）
        to.loadViewIfNeeded()
        (to as? SettingsPageViewController)?.rebuild()     // 内容在 viewWillAppear 里生成，截图前先生成
        to.view.frame = CGRect(origin: .zero, size: size)
        to.view.layoutIfNeeded()
        let revealed = SettingsWave.snapshot(of: to.view, size: size)      // 要进入的（故障报告）
        SettingsWaveRunner.play(on: nav, content: content, revealed: revealed, forward: true) {
            nav.pushViewController(to, animated: false)
        }
    }

    static func back(nav: UINavigationController) {
        let stack = nav.viewControllers
        guard stack.count >= 2 else { nav.popViewController(animated: true); return }
        let under = stack[stack.count - 2]
        let size = nav.view.bounds.size
        nav.view.layoutIfNeeded()
        let revealed = SettingsWave.snapshot(of: nav.view, size: size)    // 现在看到的（故障报告）
        under.loadViewIfNeeded()
        (under as? SettingsPageViewController)?.rebuild()                  // 右边的当前值要刷新
        under.view.frame = CGRect(origin: .zero, size: size)
        under.view.layoutIfNeeded()
        let content = SettingsWave.snapshot(of: under.view, size: size)  // 要回到的（设置）
        SettingsWaveRunner.play(on: nav, content: content, revealed: revealed, forward: false) {
            nav.popViewController(animated: false)
        }
    }
}
