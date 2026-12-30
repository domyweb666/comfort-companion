import SwiftUI

/// 雲朵在畫面上的位置和大小（日記頁把牠移開、縮小用）。x、y：牠平常待著的那一點（畫面寬的一半、高的 homeFrac）要落在畫面的哪裡（點）；
/// sx、sy：以那一點為中心縮放。星空不跟著動
struct CloudPose: Equatable {
    var x: CGFloat
    var y: CGFloat
    var sx: CGFloat
    var sy: CGFloat
    init(x: CGFloat, y: CGFloat, sx: CGFloat = 1, sy: CGFloat = 1) {
        self.x = x; self.y = y; self.sx = sx; self.sy = sy
    }
}

/// SwiftUI wrapper around the UIKit slime view (UIKit gives us raw multi-touch,
/// coalesced and predicted touches, and a 120Hz display link).
struct SlimeCanvas: UIViewRepresentable {
    @ObservedObject var controller: SlimeController
    /// nil：照原本的位置和大小畫
    var pose: CloudPose? = nil

    final class Coordinator {
        var slime: SlimeKind?   // v2.23: the colours follow the chosen slime
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SlimeView {
        let view = SlimeView(rig: controller.rig, colors: controller.slime.colors)
        view.kind = controller.slime   // v2.57
        view.winId = controller.winId   // v2.59 窗景
        view.look = controller.look
        let controller = self.controller
        view.onFrame = { [weak controller] dt in controller?.frame(dt: dt) }
        view.onWindowFail = { [weak controller] in controller?.windowFailed() }
        view.onStats = { [weak controller] s in controller?.report(s) }
        view.latencyTest = controller.latencyTest
        view.labGrey = controller.labGrey; view.labCircle = controller.labCircle; view.labLayersOff = controller.labLayersOff
        context.coordinator.slime = controller.slime
        return view
    }

    func updateUIView(_ view: SlimeView, context: Context) {
        if context.coordinator.slime != controller.slime {
            context.coordinator.slime = controller.slime
            view.colors = controller.slime.colors
            view.kind = controller.slime
        }
        if view.pose != pose { view.pose = pose }
        if view.look != controller.look { view.look = controller.look }
        if view.winId != controller.winId { view.winId = controller.winId }
        if view.latencyTest != controller.latencyTest {
            view.latencyTest = controller.latencyTest
        }
        // v2.52 量測: the grey box, the bare circle and the layer switches (each setter does its own work only on a change)
        if view.labGrey != controller.labGrey { view.labGrey = controller.labGrey }
        if view.labCircle != controller.labCircle { view.labCircle = controller.labCircle }
        if view.labLayersOff != controller.labLayersOff { view.labLayersOff = controller.labLayersOff }
    }
}
