import AppKit
import SwiftUI
import CqlbCore
import CqlbCandidateUI

extension Config.Appearance.AccentColor {
    var color: Color {
        switch self {
        case .red:    return .red
        case .orange: return .orange
        case .green:  return .green
        case .blue:   return .blue
        case .purple: return .purple
        case .teal:   return .teal
        }
    }

    var label: String {
        switch self {
        case .red:    return "红色"
        case .orange: return "橙色"
        case .green:  return "绿色"
        case .blue:   return "蓝色"
        case .purple: return "紫色"
        case .teal:   return "青色"
        }
    }
}

struct AppearanceView: View {
    @Bindable var model: SettingsModel

    /// Installed families, CJK-capable ones first. A free-text field let
    /// users save misspelled names that silently fell back to the system font.
    static let fontFamilies: (cjk: [String], other: [String]) = {
        let all = NSFontManager.shared.availableFontFamilies
        let probe = "两笔" as NSString
        func coversCJK(_ family: String) -> Bool {
            guard let font = NSFont(name: family, size: 13) else { return false }
            let set = font.coveredCharacterSet
            return (0..<probe.length).allSatisfy {
                guard let scalar = Unicode.Scalar(probe.character(at: $0)) else { return false }
                return set.contains(scalar)
            }
        }
        let cjk = all.filter(coversCJK)
        let cjkSet = Set(cjk)
        return (cjk, all.filter { !cjkSet.contains($0) })
    }()

    private var fontInstalled: Bool {
        Self.fontFamilies.cjk.contains(model.config.appearance.font)
            || Self.fontFamilies.other.contains(model.config.appearance.font)
    }

    /// Slider without tick marks: bind to a rounded value instead of using
    /// `step:`, which draws one tick per step.
    private var fontSize: Binding<Double> {
        Binding(
            get: { model.config.appearance.fontSize },
            set: { model.config.appearance.fontSize = $0.rounded() }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PreviewStage(config: model.config)

            Card("颜色") {
                SettingRow("外观") {
                    Picker("", selection: $model.config.appearance.colorScheme) {
                        Text("跟随系统").tag(Config.Appearance.ColorScheme.system)
                        Text("浅色").tag(Config.Appearance.ColorScheme.light)
                        Text("深色").tag(Config.Appearance.ColorScheme.dark)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 230)
                }
                RowDivider()
                SettingRow("强调色", hint: "同时用于候选窗口和本窗口") {
                    HStack(spacing: 9) {
                        ForEach(Config.Appearance.AccentColor.allCases, id: \.self) { accent in
                            AccentSwatch(
                                accent: accent,
                                selected: model.config.appearance.accentColor == accent
                            ) {
                                model.config.appearance.accentColor = accent
                            }
                        }
                    }
                }
            }

            Card("候选窗口") {
                SettingRow("布局") {
                    Picker("", selection: $model.config.appearance.layout) {
                        Text("横排").tag(Config.Appearance.Layout.horizontal)
                        Text("竖排").tag(Config.Appearance.Layout.vertical)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)
                }
                RowDivider()
                SettingRow("光效", hint: "流光描边、高亮光晕和染色玻璃") {
                    Toggle("", isOn: $model.config.appearance.glow)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                RowDivider()
                SettingRow("显示编码行", hint: "在候选词上方再显示一遍已输入的编码") {
                    Toggle("", isOn: $model.config.appearance.showPreedit)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                RowDivider()
                SettingRow("每页候选数") {
                    Picker("", selection: $model.config.appearance.candidateCount) {
                        ForEach(1...9, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            Card("字体") {
                SettingRow("字体", hint: fontInstalled ? nil : "未安装该字体，将使用系统字体") {
                    Picker("", selection: $model.config.appearance.font) {
                        if !fontInstalled {
                            Text(model.config.appearance.font).tag(model.config.appearance.font)
                            Divider()
                        }
                        ForEach(Self.fontFamilies.cjk, id: \.self) { Text($0).tag($0) }
                        Divider()
                        ForEach(Self.fontFamilies.other, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                RowDivider()
                SettingRow("字号") {
                    HStack(spacing: 10) {
                        Image(systemName: "textformat.size.smaller")
                            .foregroundStyle(.secondary)
                        Slider(value: fontSize, in: 10...32)
                            .frame(width: 170)
                        Image(systemName: "textformat.size.larger")
                            .foregroundStyle(.secondary)
                        Text("\(Int(model.config.appearance.fontSize)) pt")
                            .font(.system(size: 12.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
        }
    }
}

/// Accent swatch: a gradient disc; the selected one gains an outer ring.
private struct AccentSwatch: View {
    let accent: Config.Appearance.AccentColor
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(accent.color.gradient)
                .frame(width: 20, height: 20)
                .shadow(color: accent.color.opacity(selected ? 0.55 : 0), radius: 5)
                .padding(3)
                .overlay(
                    Circle().strokeBorder(accent.color, lineWidth: 2).opacity(selected ? 1 : 0)
                )
                .scaleEffect(hovering && !selected ? 1.12 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.2), value: selected)
        .animation(.snappy(duration: 0.15), value: hovering)
        .accessibilityLabel(accent.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(accent.label)
    }
}

/// Hero area: the candidate-window preview floating over a gradient in the
/// accent color, the way the real window floats over a document.
private struct PreviewStage: View {
    let config: Config
    @State private var previewEnglish = false
    private var accent: Color { config.appearance.accentColor.color }

    var body: some View {
        if config.functions.tempEnglish {
            Picker("预览", selection: $previewEnglish) {
                Text("中文候选").tag(false)
                Text("临时英文").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
            .frame(maxWidth: .infinity)
        }
        let state = SampleCandidates.state(config: config, english: previewEnglish && config.functions.tempEnglish)
        CandidatePreview(state: state, appearance: config.appearance)
            .allowsHitTesting(false)
            .shadow(color: .black.opacity(0.24), radius: 15, y: 7)
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 216)
            .background {
                ZStack {
                    Rectangle().fill(accent.gradient)
                    Circle()
                        .fill(accent)
                        .hueRotation(.degrees(55))
                        .frame(width: 320)
                        .blur(radius: 70)
                        .offset(x: 190, y: 70)
                    Circle()
                        .fill(accent)
                        .hueRotation(.degrees(-50))
                        .frame(width: 260)
                        .blur(radius: 70)
                        .offset(x: -220, y: -80)
                    Circle()
                        .fill(.white.opacity(0.22))
                        .frame(width: 200)
                        .blur(radius: 60)
                        .offset(x: -60, y: -110)
                }
                .saturation(1.15)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
            )
            .shadow(color: accent.opacity(0.35), radius: 22, y: 10)
    }
}

/// SwiftUI proposes the available width. The same AppKit panel as the IME
/// computes its own height, including wrapped rows and the optional code line.
private struct CandidatePreview: NSViewRepresentable {
    let state: EngineState
    let appearance: Config.Appearance

    final class Host: NSView {
        let panel = CandidatePanelView(frame: .zero)
        var sample: CandidatePreview?

        override func layout() {
            super.layout()
            guard let sample, bounds.width > 0 else { return }
            let size = panel.update(state: sample.state, appearance: sample.appearance, maxWidth: bounds.width)
            panel.frame = NSRect(x: round((bounds.width - size.width) / 2), y: 0,
                                 width: size.width, height: size.height)
        }
    }

    func makeNSView(context: Context) -> Host {
        let host = Host()
        host.addSubview(host.panel)
        return host
    }

    func updateNSView(_ view: Host, context: Context) {
        switch appearance.colorScheme {
        case .system: view.panel.appearance = nil
        case .light:  view.panel.appearance = NSAppearance(named: .aqua)
        case .dark:   view.panel.appearance = NSAppearance(named: .darkAqua)
        }
        view.sample = self
        view.needsLayout = true
        view.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? {
        let width = min(800, proposal.width ?? 800)
        let size = CandidatePanelView.measure(state: state, appearance: appearance, maxWidth: width)
        return CGSize(width: width, height: size.height)
    }
}
