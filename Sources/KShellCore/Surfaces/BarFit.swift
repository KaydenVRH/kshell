import AppKit
import SwiftUI

/// Keeps a bar's widgets inside it. Each run of widgets reports how wide it
/// wants to be and how much room it has; while it doesn't fit, the least
/// important widget with an icon drops its label — the brew count before the
/// git branch, the memory before the battery, the clock last of all — and a
/// label comes back once there's room for it again. A collapsed widget shows
/// its label under the pointer.
///
/// One per bar: the same widgets on a narrower display collapse sooner.
final class BarFit: ObservableObject {
    @Published private(set) var collapsed: Set<ObjectIdentifier> = []
    /// Long labels cut short first (a song title), before going to an icon.
    @Published private(set) var shortened: Set<ObjectIdentifier> = []
    /// A label longer than this is shortened to it before it's dropped.
    static let shortLength = 22
    /// How wide each run wants to be.
    private var ideals: [String: CGFloat] = [:]
    /// How much room each pool of runs has.
    private var rooms: [String: CGFloat] = [:]
    /// How much room each collapsed widget's label took: it comes back once
    /// its pool has that much to spare.
    private var savings: [ObjectIdentifier: CGFloat] = [:]
    private var shortSavings: [ObjectIdentifier: CGFloat] = [:]
    /// The widget each pool collapsed last, and how wide the pool wanted to
    /// be just before: the next measure says what dropping its label saved.
    private var lastCollapse: [String: (id: ObjectIdentifier, step: Step, before: CGFloat, at: Date)] = [:]
    /// Each step taken, in order: the last in is the first back out.
    private enum Step: Equatable { case shorten, collapse }
    private var order: [(id: ObjectIdentifier, step: Step)] = []
    /// The widgets under the pointer, and since when: while a label is out
    /// under it, nothing moves. Kept by widget rather than counted, because a
    /// widget that goes while the pointer is on it (what's playing, when the
    /// music stops) never hears it leave — a count stuck above zero froze the
    /// fit for good.
    private var hovered: [ObjectIdentifier: Date] = [:]
    private var pending: Set<String> = []

    /// A pool of runs that share some room: `keys` are its runs.
    struct Pool {
        let name: String
        let keys: [String]
        let runtimes: [WidgetRuntime]
    }

    func ideal(_ key: String, _ width: CGFloat, in pool: Pool) {
        guard ideals[key] != width else { return }
        ideals[key] = width
        settleSoon(pool)
    }

    func room(_ width: CGFloat, for pool: Pool) {
        guard rooms[pool.name] != width else { return }
        rooms[pool.name] = width
        settleSoon(pool)
    }

    func hover(_ model: WidgetModel, _ inside: Bool) {
        hovered[ObjectIdentifier(model)] = inside ? Date() : nil
    }

    /// Whether a label in `pool` is out under the pointer now: a widget still
    /// on the bar, hovered within the last few seconds.
    private func hovering(in pool: Pool) -> Bool {
        hovered = hovered.filter { Date().timeIntervalSince($0.value) < 10 }
        return pool.runtimes.contains { runtime in
            let model = runtime.model
            return hovered[ObjectIdentifier(model)] != nil && !model.hidden && !model.switchedOff
        }
    }

    func isCollapsed(_ model: WidgetModel) -> Bool { collapsed.contains(ObjectIdentifier(model)) }
    func isShortened(_ model: WidgetModel) -> Bool { shortened.contains(ObjectIdentifier(model)) }

    private func settleSoon(_ pool: Pool) {
        guard !pending.contains(pool.name) else { return }
        pending.insert(pool.name)
        DispatchQueue.main.async { [weak self] in
            self?.pending.remove(pool.name)
            self?.settle(pool)
        }
    }

    /// One step towards fitting: collapse one widget, or bring one back.
    private func settle(_ pool: Pool) {
        guard !hovering(in: pool), let room = rooms[pool.name] else { return }
        let want = pool.keys.compactMap { ideals[$0] }.reduce(0, +)
        let members = Set(pool.runtimes.map { ObjectIdentifier($0.model) })
        if let last = lastCollapse[pool.name] {
            if want < last.before {
                if last.step == .shorten {
                    shortSavings[last.id] = last.before - want
                } else {
                    savings[last.id] = last.before - want
                }
                lastCollapse[pool.name] = nil
            } else if Date().timeIntervalSince(last.at) < 1 {
                // the last one hasn't been measured without its label yet
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.settle(pool) }
                return
            } else {
                lastCollapse[pool.name] = nil
            }
        }
        if want > room + 0.5 {
            let candidates = pool.runtimes
                .filter { Self.collapsible($0.model) && !collapsed.contains(ObjectIdentifier($0.model)) }
                .sorted { Self.priority($0.model) < Self.priority($1.model) }
            guard let next = candidates.first else { return }
            let id = ObjectIdentifier(next.model)
            // a long label is cut short before it's dropped altogether
            let step: Step = next.model.label.count > Self.shortLength + 2 && !shortened.contains(id) ? .shorten : .collapse
            lastCollapse[pool.name] = (id, step, want, Date())
            order.append((id, step))
            withAnimation(.kLayout) {
                if step == .shorten { _ = shortened.insert(id) } else { _ = collapsed.insert(id) }
            }
        } else if let last = order.last(where: { members.contains($0.id) }) {
            let saving = last.step == .shorten ? shortSavings[last.id] : savings[last.id]
            guard let saving, want + saving + 2 <= room else { return }
            order.removeAll { $0 == last }
            withAnimation(.kLayout) {
                if last.step == .shorten {
                    shortSavings[last.id] = nil
                    _ = shortened.remove(last.id)
                } else {
                    savings[last.id] = nil
                    _ = collapsed.remove(last.id)
                }
            }
        }
    }

    /// Whether a widget can do without its label: it has an icon to stand
    /// for it, and a label to drop.
    static func collapsible(_ model: WidgetModel) -> Bool {
        guard !(model.icon?.isEmpty ?? true), !model.label.isEmpty, !model.hidden, !model.switchedOff else { return false }
        return !["workspaces", "apple", "text", "spacer"].contains(model.spec.type)
    }

    /// Lower goes first. `priority = n` on a widget overrides it.
    static func priority(_ model: WidgetModel) -> Int {
        if let set = model.spec.int("priority") { return set }
        if model.name == "now_playing" { return 65 }
        switch model.spec.type {
        case "script": return 10
        case "js": return 20
        case "ram": return 30
        case "cpu": return 35
        case "bluetooth": return 40
        case "wifi": return 45
        case "battery": return 50
        case "volume": return 55
        case "front_app": return 70
        case "clock": return 90
        default: return 60
        }
    }
}

extension View {
    /// Report this run's natural width (it must be fixed-size) to `fit`.
    func fitting(_ fit: BarFit, key: String, pool: BarFit.Pool) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fit.ideal(key, $0, in: pool) }
    }

    /// Report the room this view has (flexible) to `fit`.
    func fittingRoom(_ fit: BarFit, pool: BarFit.Pool) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fit.room($0, for: pool) }
    }
}
