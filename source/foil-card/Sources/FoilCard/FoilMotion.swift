//
//  FoilMotion.swift
//  FoilCard
//
//  Touch and device-tilt input for `.foilSticker(_:)`, and how they blend
//  with the pointer. Written for this package. Sticker has its own drag and
//  accelerometer effects, which this file does not use.
//

import SwiftUI
#if os(iOS)
import CoreMotion
import UIKit
#endif

extension FoilStickerStyle {
    /// What moves the foil. Pass `.none` for a foil that stays still.
    public struct Motion: OptionSet, Hashable, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// A mouse or trackpad pointer over the view.
        public static let hover = Motion(rawValue: 1 << 0)
        /// A finger, or a pressed pointer, dragged across the view.
        public static let drag = Motion(rawValue: 1 << 1)
        /// Tilting the device. iPhone and iPad only, and paused while Reduce
        /// Motion is on.
        public static let gyro = Motion(rawValue: 1 << 2)

        public static let all: Motion = [.hover, .drag, .gyro]
        public static let none: Motion = []
    }
}

/// Where the foil points for one frame.
struct FoilPose: Equatable {
    /// Offset from the view's center, in points.
    var point: CGPoint
    /// 0 at rest, 1 fully eased in.
    var engagement: CGFloat

    /// Blends the pointer or touch with the device's tilt. A pointer or touch
    /// takes over as it eases in, and hands back to the tilt as it eases out.
    ///
    /// - Parameters:
    ///   - pointer: Pointer or touch offset from the view's center.
    ///   - engagement: 0 with no pointer or touch, 1 while one is active.
    ///   - tilt: Device tilt away from rest, each axis -1...1.
    ///   - reach: How far a full tilt moves the foil, where 1 reaches the
    ///     view's edge.
    init(pointer: CGPoint, engagement: CGFloat, tilt: CGPoint, reach: Double, size: CGSize) {
        // The tilt eases in with its own size: full strength by 40% of its
        // range. Strength times distance keeps small movements faint, so
        // sensor noise never shows and a resting device looks untouched.
        let ambient = min(1, hypot(tilt.x, tilt.y) / 0.4)
        let total = engagement + (1 - engagement) * ambient
        guard total > 0 else {
            self.point = pointer
            self.engagement = 0
            return
        }
        let direct = engagement / total
        let tiltPoint = CGPoint(
            x: tilt.x * size.width / 2 * reach,
            y: tilt.y * size.height / 2 * reach
        )
        self.point = CGPoint(
            x: tiltPoint.x + (pointer.x - tiltPoint.x) * direct,
            y: tiltPoint.y + (pointer.y - tiltPoint.y) * direct
        )
        self.engagement = total
    }
}

#if os(iOS)
/// Device tilt for every foil view, from one shared motion manager. The
/// sensor runs only while a view is listening.
@MainActor
final class FoilDeviceTilt {
    static let shared = FoilDeviceTilt()

    /// Gravity change that counts as a full tilt. About 17 degrees.
    private static let range: CGFloat = 0.3
    /// Seconds for a held angle to become the new rest. Tilts fade back
    /// instead of leaving the foil stuck off-center.
    private static let settleTime: TimeInterval = 3

    private let manager = CMMotionManager()
    private var listeners: [UUID: AsyncStream<CGPoint>.Continuation] = [:]
    /// Gravity at rest, in interface coordinates. Follows the device slowly.
    private var rest: CGPoint?
    private var lastTime: TimeInterval = 0
    private var lastAxes = InterfaceAxes.current

    /// Tilt away from how the device was recently held, each axis -1...1, in
    /// the interface's coordinates: x toward the right edge, y toward the
    /// bottom. Empty on devices without motion sensors, like the Simulator.
    func updates() -> AsyncStream<CGPoint> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: CGPoint.self, bufferingPolicy: .bufferingNewest(1))
        listeners[id] = continuation
        continuation.onTermination = { _ in
            Task { @MainActor in FoilDeviceTilt.shared.remove(id) }
        }
        start()
        return stream
    }

    private func remove(_ id: UUID) {
        listeners[id] = nil
        if listeners.isEmpty {
            manager.stopDeviceMotionUpdates()
        }
    }

    private func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        rest = nil
        manager.deviceMotionUpdateInterval = 1.0 / 60
        manager.startDeviceMotionUpdates(to: .main) { motion, _ in
            guard let motion else { return }
            let gravity = CGPoint(x: motion.gravity.x, y: motion.gravity.y)
            let time = motion.timestamp
            MainActor.assumeIsolated {
                FoilDeviceTilt.shared.receive(gravity: gravity, at: time)
            }
        }
    }

    private func receive(gravity: CGPoint, at time: TimeInterval) {
        let axes = InterfaceAxes.current
        let now = axes.interface(gravity)
        // Start from rest, and again after the interface rotates, so the
        // foil never jumps.
        guard let rest, axes == lastAxes else {
            self.rest = now
            lastAxes = axes
            lastTime = time
            send(.zero)
            return
        }
        let elapsed = min(max(time - lastTime, 0), 0.1)
        lastTime = time
        let follow = 1 - exp(-elapsed / Self.settleTime)
        let settled = CGPoint(
            x: rest.x + (now.x - rest.x) * follow,
            y: rest.y + (now.y - rest.y) * follow
        )
        self.rest = settled
        send(CGPoint(
            x: min(max((now.x - settled.x) / Self.range, -1), 1),
            y: min(max((now.y - settled.y) / Self.range, -1), 1)
        ))
    }

    private func send(_ tilt: CGPoint) {
        for listener in listeners.values {
            listener.yield(tilt)
        }
    }
}

/// How the device's fixed axes sit in the rotated interface.
private struct InterfaceAxes: Equatable {
    /// The device's right, as a direction in the interface.
    var right: CGVector
    /// The device's bottom, as a direction in the interface.
    var down: CGVector

    @MainActor static var current: InterfaceAxes {
        let screen = UIScreen.main
        let origin = screen.fixedCoordinateSpace.convert(CGPoint.zero, to: screen.coordinateSpace)
        let right = screen.fixedCoordinateSpace.convert(CGPoint(x: 1, y: 0), to: screen.coordinateSpace)
        let down = screen.fixedCoordinateSpace.convert(CGPoint(x: 0, y: 1), to: screen.coordinateSpace)
        return InterfaceAxes(
            right: CGVector(dx: (right.x - origin.x).rounded(), dy: (right.y - origin.y).rounded()),
            down: CGVector(dx: (down.x - origin.x).rounded(), dy: (down.y - origin.y).rounded())
        )
    }

    /// Core Motion's gravity (x toward the device's right, y toward its top)
    /// as an interface direction (x right, y down).
    func interface(_ gravity: CGPoint) -> CGPoint {
        let x = gravity.x
        let y = -gravity.y
        return CGPoint(
            x: x * right.dx + y * down.dx,
            y: x * right.dy + y * down.dy
        )
    }
}
#endif
