import Combine
import Foundation

/// A flexible gap that pushes its siblings apart.
final class SpacerRuntime: StaticWidgetRuntime {
    init(spec: WidgetSpec, theme: Theme) {
        super.init(model: WidgetModel(spec: spec, flexible: true, paddingX: 0))
    }
}

/// Static icon + text.
final class TextRuntime: StaticWidgetRuntime {
    init(spec: WidgetSpec, theme: Theme) {
        let model = WidgetFactory.baseModel(
            spec,
            theme: theme,
            icon: spec.string("icon"),
            label: spec.string("text") ?? spec.string("label") ?? ""
        )
        super.init(model: model)
    }
}

/// A small separator glyph (defaults to a Nerd Font chevron).
final class ChevronRuntime: StaticWidgetRuntime {
    init(spec: WidgetSpec, theme: Theme) {
        let model = WidgetFactory.baseModel(
            spec,
            theme: theme,
            icon: WidgetFactory.resolvedIcon(spec) ?? "\u{ea9c}",
            label: ""
        )
        super.init(model: model)
    }
}

/// The Apple logo. Clicking it toggles the app launcher (unless an `action`
/// is configured).
final class AppleRuntime: StaticWidgetRuntime {
    init(spec: WidgetSpec, theme: Theme) {
        let model = WidgetFactory.baseModel(
            spec,
            theme: theme,
            icon: WidgetFactory.resolvedIcon(spec) ?? "\u{f8ff}",
            label: ""
        )
        model.iconFont = spec.string("icon_font") ?? "SF Pro Display"
        if let action = spec.string("action"), !action.isEmpty {
            model.action = { Shell.run(action) }
        } else {
            model.action = { EventBus.post("app_launcher_toggle") }
        }
        super.init(model: model)
    }
}

/// Keep-awake: a coffee cup that keeps the Mac and display from sleeping while
/// it's lit. Click to toggle (or `kshell trigger keep_awake_toggle`).
final class CaffeineRuntime: WidgetRuntime {
    let model: WidgetModel
    private let onColour: RGBA?
    private let offColour: RGBA?
    private var watch: AnyCancellable?

    init(spec: WidgetSpec, theme: Theme) {
        model = WidgetFactory.baseModel(spec, theme: theme, icon: WidgetFactory.resolvedIcon(spec) ?? "\u{f0f4}", label: "")
        onColour = spec.color("on_color") ?? theme.mid ?? theme.accent
        offColour = spec.color("icon_color") ?? theme.dim
        model.action = { KeepAwake.shared.toggle() }
    }

    func start() {
        watch = KeepAwake.shared.$isOn
            .receive(on: RunLoop.main)
            .sink { [weak self] on in
                guard let self else { return }
                self.model.iconColor = on ? self.onColour : self.offColour
                self.model.label = on ? "awake" : ""
            }
    }

    func stop() { watch = nil }
}

/// The animations switch: a wand that's lit while kshell animates, dim and
/// labelled "still" while everything simply appears (see `AnimationSwitch`).
/// Click to flip it (or `kshell trigger animations_toggle`).
final class AnimationSwitchRuntime: WidgetRuntime {
    let model: WidgetModel
    private let onColour: RGBA?
    private let offColour: RGBA?
    private var watch: AnyCancellable?

    init(spec: WidgetSpec, theme: Theme) {
        model = WidgetFactory.baseModel(spec, theme: theme, icon: WidgetFactory.resolvedIcon(spec) ?? "\u{f0d0}", label: "")
        onColour = spec.color("on_color") ?? theme.mid ?? theme.accent
        offColour = spec.color("icon_color") ?? theme.dim
        model.action = { EventBus.post("animations_toggle") }
    }

    func start() {
        watch = AnimationSwitch.shared.$isOn
            .receive(on: RunLoop.main)
            .sink { [weak self] on in
                guard let self else { return }
                self.model.iconColor = on ? self.onColour : self.offColour
                self.model.label = on ? "" : "still"
            }
    }

    func stop() { watch = nil }
}

/// Clips: a camera that's lit while the screen is being kept, with "clip"
/// beside it for a moment when one is saved. Click to pause or resume (or
/// `kshell trigger clips_toggle`).
final class ClipsRuntime: WidgetRuntime {
    let model: WidgetModel
    private let onColour: RGBA?
    private let offColour: RGBA?
    private var watch: AnyCancellable?

    init(spec: WidgetSpec, theme: Theme) {
        model = WidgetFactory.baseModel(spec, theme: theme, icon: WidgetFactory.resolvedIcon(spec) ?? "\u{f03d}", label: "")
        onColour = spec.color("on_color") ?? theme.highlight ?? theme.accent
        offColour = spec.color("icon_color") ?? theme.dim
        model.action = { Clips.shared.toggle() }
    }

    func start() {
        let clips = Clips.shared
        watch = clips.$recording.combineLatest(clips.$justSaved)
            .receive(on: RunLoop.main)
            .sink { [weak self] recording, saved in
                guard let self else { return }
                self.model.iconColor = recording ? self.onColour : self.offColour
                self.model.label = saved ? "clip" : ""
            }
    }

    func stop() { watch = nil }
}
