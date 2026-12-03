import UIKit
import SwiftUI

/// 设置 ⇄ 故障报告 的切换波浪（DistortionWavesKit，MIT，Jakub Antalik；见 LICENSES/DistortionWaves-MIT.txt）。
/// 只在 iOS 17 及以上播放；更低版本，或开了「减少动态效果」，直接用原来的切换。
enum SettingsWave {
    /// 设置里的「波浪动效」：微模糊 4 pt；无模糊 0.01（管线不变，几乎不模糊）
    static var blurRadius: Double { 0.01 }      // 苹果不再有「微模糊」：液态玻璃折射失效时就是无模糊

    /// 设置选的是「液态玻璃折射」（苹果里它的值是 soft），并且系统够新（Xcode 26 编译 + iOS 26 运行）
    static var glassOn: Bool {
        guard SettingsStore.get("waveBlur") == "soft" else { return false }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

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
            _ = view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)   // false：不强制提交，隐藏状态不会闪到屏幕上
        }
    }

    /// 把还没显示的页面临时放进窗口（放在最底层，外面的东西盖住它），截下它真实的样子，截完立刻拿掉。
    /// 液态玻璃之类的系统效果只有在窗口里才能截到。
    static func shotPageInWindow(_ vc: UIViewController, in host: UIView, size: CGSize) -> UIImage {
        vc.loadViewIfNeeded()
        (vc as? SettingsPageViewController)?.rebuild()          // 内容在 viewWillAppear 里生成，截图前先生成
        let v = vc.view!
        v.removeFromSuperview()
        host.insertSubview(v, at: 0)
        v.frame = CGRect(origin: .zero, size: size)
        v.setNeedsLayout()
        v.layoutIfNeeded()
        let img = shotHierarchy(of: v, size: size)
        v.removeFromSuperview()
        return img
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
        s.blur = SettingsWave.blurRadius             // 设置里的「波浪动效」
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

/// 可以从外面控制的开关：翻转 = 播放；中途翻回去 = 从当前位置倒放
@available(iOS 17.0, *)
final class SettingsWaveModel: ObservableObject {
    @Published var isRevealed: Bool {
        didSet { onFlip?(isRevealed) }
    }
    var onFlip: ((Bool) -> Void)?                 // 玻璃罩的动画跟着它倒放
    let startRevealed: Bool
    init(startRevealed: Bool) {
        self.startRevealed = startRevealed
        self.isRevealed = startRevealed
    }
}

/// 实时版舞台：content 是「要带走的」画面（静态截图）；revealed 一侧什么都不画，
/// 波浪扫过的区域直接透出下面真实的界面 —— 不截图、边播边能点。
@available(iOS 17.0, *)
private struct SettingsWaveLiveStage: View {
    let content: UIImage
    let source: CGRect
    @ObservedObject var model: SettingsWaveModel
    let onFinish: () -> Void

    private var style: DistortionWaveStyle {
        var s = DistortionWaveStyle.vertical
        s.aberration = 0.35          // 与截图版一致（库里的默认是 0.78）
        s.blur = SettingsWave.blurRadius
        return s
    }

    var body: some View {
        DistortionWave(isRevealed: model.isRevealed, source: source, style: style, onFinish: onFinish) {
            Image(uiImage: content).resizable().ignoresSafeArea()
        } revealed: {
            EmptyView()
        }
        .ignoresSafeArea()
        .onAppear {
            // 第一帧先停在起点，再翻转，动画才会开始（前进：false → true；返回：true → false）
            DispatchQueue.main.async { model.isRevealed = !model.startRevealed }
        }
    }
}

@available(iOS 17.0, *)
enum SettingsWaveRunner {
    /// 启动画面用的实时版（相机页启动时调用，不需要从外面控制）。
    /// onStageUp：舞台第一帧已把 content 画上屏时调用（撤掉真正的启动画面视图）。
    static func playLive(on host: UIViewController, content: UIImage, source: CGRect, onStageUp: @escaping () -> Void) {
        _ = playInteractive(on: host, content: content, source: source, forward: true) { _ in }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: onStageUp)
    }

    /// 实时版（可中途倒放）：覆盖层不拦触摸，触摸落到下面真实的界面。
    /// 返回的模型用来控制（翻转 isRevealed）；播完时 completion 告诉调用方「是否停在 revealed 一侧」。
    @discardableResult
    static func playInteractive(on host: UIViewController, content: UIImage, source: CGRect, forward: Bool, completion: @escaping (Bool) -> Void) -> SettingsWaveModel {
        let model = SettingsWaveModel(startRevealed: !forward)
        var hosting: UIHostingController<SettingsWaveLiveStage>?
        var finished = false
        let stage = SettingsWaveLiveStage(content: content, source: source, model: model, onFinish: {
            guard !finished else { return }
            finished = true
            if let hc = hosting {
                hc.willMove(toParent: nil)
                hc.view.removeFromSuperview()
                hc.removeFromParent()
            }
            hosting = nil
            completion(model.isRevealed)
        })
        let hc = UIHostingController(rootView: stage)
        hosting = hc
        hc.view.backgroundColor = .clear
        hc.view.isUserInteractionEnabled = false        // 关键：触摸全程落到下面的真实界面（返回按钮可以点）
        host.addChild(hc)
        hc.view.frame = host.view.bounds
        hc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.addSubview(hc.view)
        hc.didMove(toParent: host)
        if SettingsWave.glassOn {
            if #available(iOS 26.0, *) {
                SettingsGlassBubble.attach(host: host.view, source: source, model: model, forward: forward, duration: forward ? 3.62 : 2.5)
            }
        }
        return model
    }

    /// 在 host 上播一次波浪；结束后移除覆盖层，再调用 completion
    /// 在 host 上播一次波浪；结束后移除覆盖层，再调用 completion（旧的截图版，设置页已不再使用）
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
    /// 正在播的波浪：播的过程中按返回 = 从当前位置倒放
    static var activeModel: SettingsWaveModel?

    /// 设置 → 故障报告：故障报告页直接放好（底下是真实页面），覆盖层盖着设置的截图「收回」，波浪扫过的地方露出真实页面
    static func forward(nav: UINavigationController, to: UIViewController) {
        let size = nav.view.bounds.size
        nav.view.layoutIfNeeded()
        let content = SettingsWave.shotHierarchy(of: nav.view, size: size)      // 现在看到的（设置）
        (to as? SettingsPageViewController)?.rebuild()
        nav.pushViewController(to, animated: false)
        activeModel = SettingsWaveRunner.playInteractive(on: nav, content: content, source: SettingsWave.source(for: size), forward: true) { endedRevealed in
            activeModel = nil
            if !endedRevealed { nav.popViewController(animated: false) }       // 中途返回倒放到了设置：不要故障报告页
        }
    }

    /// 故障报告 → 设置：故障报告页留在下面，覆盖层从它开始收回，收完露出设置，再把故障报告页移走
    static func back(nav: UINavigationController) {
        let stack = nav.viewControllers
        guard stack.count >= 2, activeModel == nil else { return }
        let under = stack[stack.count - 2]
        let size = nav.view.bounds.size
        nav.view.layoutIfNeeded()
        under.loadViewIfNeeded()
        (under as? SettingsPageViewController)?.rebuild()                       // 右边的当前值要刷新
        under.view.frame = CGRect(origin: .zero, size: size)
        under.view.layoutIfNeeded()
        let content = SettingsWave.shotHierarchy(of: under.view, size: size)   // 要回到的（设置）
        activeModel = SettingsWaveRunner.playInteractive(on: nav, content: content, source: SettingsWave.source(for: size), forward: false) { _ in
            activeModel = nil
            nav.popViewController(animated: false)                              // 波浪收完：故障报告页移走
        }
    }
}


// 液态玻璃折射（系统 UIGlassEffect）：只有 Xcode 26 才编译这一段；更老的 Xcode 直接跳过，设置里的「液态玻璃折射」退回无模糊
#if compiler(>=6.2)
@available(iOS 26.0, *)
enum SettingsGlassBubble {
    /// 玻璃罩从光源长出来（前进）或收回光源（返回），跟着波浪一起运动；波浪结束后玻璃罩消失，下面是实时的画面
    static func attach(host: UIView, source: CGRect, model: SettingsWaveModel, forward: Bool, duration: TimeInterval) {
        let maxR = hypot(host.bounds.width, host.bounds.height)
        let c = CGPoint(x: source.midX, y: source.midY)
        func frame(_ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r) }
        let startR: CGFloat = forward ? 1 : maxR
        let endR: CGFloat = forward ? maxR : 1
        let glass = UIVisualEffectView(effect: UIGlassEffect())
        glass.frame = frame(startR)
        glass.layer.cornerRadius = startR
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        host.addSubview(glass)
        let timing = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.22, y: 1), controlPoint2: CGPoint(x: 0.36, y: 1))
        let anim = UIViewPropertyAnimator(duration: duration, timingParameters: timing)
        anim.addAnimations {
            glass.frame = frame(endR)
            glass.layer.cornerRadius = endR
        }
        anim.addCompletion { pos in
            if pos != .current { glass.removeFromSuperview() }
        }
        model.onFlip = { revealed in
            anim.isReversed = (revealed != forward)     // 开关翻到「终点状态」就正放，翻回去就倒放
        }
        anim.startAnimation()
    }
}
#else
enum SettingsGlassBubble {
    static func attach(host: UIView, source: CGRect, model: SettingsWaveModel, forward: Bool, duration: TimeInterval) {}
}
#endif
