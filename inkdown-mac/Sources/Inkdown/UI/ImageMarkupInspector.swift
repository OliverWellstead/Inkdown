import AppKit
import SwiftUI

enum MarkupInspectorTab: String, CaseIterable, Identifiable {
    case layers
    case adjust
    case brush

    var id: String { rawValue }

    var title: String {
        switch self {
        case .layers: "Layers"
        case .adjust: "Adjust"
        case .brush: "Brush"
        }
    }
}

/// The right-hand inspector for the advanced Markup editor. It mirrors the
/// panel model used by image editors: a layer stack on top, colour grading and
/// effects below it, and the current brush settings in a third tab.
struct ImageMarkupInspector: View {
    @ObservedObject var model: ImageMarkupModel
    @Binding var tab: MarkupInspectorTab

    var body: some View {
        VStack(spacing: 0) {
            Picker("Markup inspector", selection: $tab) {
                ForEach(MarkupInspectorTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)

            Divider()

            ScrollView {
                content
                    .padding(12)
            }
        }
        .background(Theme.chromeBackground)
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .layers:
            layersPanel
        case .adjust:
            adjustmentsPanel
        case .brush:
            brushPanel
        }
    }

    // MARK: Layers

    private var layersPanel: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("LAYERS")
                    .inkFont(9.5, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .tracking(0.8)
                Spacer()
                Text("\(model.layers.count)")
                    .inkFont(9.5)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }

            if let layer = model.selectedLayer {
                Picker("Blend mode", selection: Binding(
                    get: { model.selectedLayer?.blendMode ?? .normal },
                    set: { model.setBlendMode($0) }
                )) {
                    ForEach(MarkupBlendMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("Layer blend mode")

                HStack(spacing: 6) {
                    Text("Opacity")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { model.selectedLayer?.opacity ?? 1 },
                            set: { model.setLayerOpacity($0) }
                        ),
                        in: 0...1,
                        onEditingChanged: { editing in
                            if editing {
                                model.beginContinuousEdit()
                            } else {
                                model.endContinuousEdit()
                            }
                        }
                    )
                    .controlSize(.small)
                    Text("\(Int((layer.opacity * 100).rounded()))%")
                        .inkFont(9.5)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 34, alignment: .trailing)
                }

                Text(layer.isVisible ? "Visible" : "Hidden")
                    .inkFont(9)
                    .foregroundStyle(layer.isVisible ? .tertiary : .secondary)
            }

            Divider()

            VStack(spacing: 2) {
                ForEach(Array(model.layers.reversed())) { layer in
                    layerRow(layer)
                }
            }

            HStack(spacing: 3) {
                inspectorButton("plus", help: "New layer") {
                    model.addLayer()
                }
                .disabled(!model.canAddLayer)

                inspectorButton("plus.square.on.square", help: "Duplicate layer") {
                    model.duplicateSelectedLayer()
                }
                .disabled(!model.canAddLayer || model.selectedLayer == nil)

                inspectorButton("trash", help: "Delete layer") {
                    model.deleteSelectedLayer()
                }
                .disabled(model.layers.count <= 1)

                Spacer(minLength: 4)

                inspectorButton("chevron.up", help: "Move layer up") {
                    model.moveSelectedLayer(up: true)
                }
                .disabled(!model.canMoveSelectedLayer(up: true))

                inspectorButton("chevron.down", help: "Move layer down") {
                    model.moveSelectedLayer(up: false)
                }
                .disabled(!model.canMoveSelectedLayer(up: false))
            }

            Divider()

            HStack(spacing: 7) {
                Image(systemName: "eye")
                    .inkFont(9.5)
                    .foregroundStyle(.tertiary)
                    .frame(width: 16)
                Image(systemName: "photo")
                    .inkFont(9.5)
                    .foregroundStyle(.secondary)
                Text("Background")
                    .inkFont(10.5)
                Spacer()
                Text("Base image")
                    .inkFont(9)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 4)

            if let layer = model.selectedLayer, !model.canEditSelectedLayer {
                Label(
                    layer.isLocked ? "Layer is locked" : "Layer is hidden",
                    systemImage: layer.isLocked ? "lock.fill" : "eye.slash"
                )
                .inkFont(9.5)
                .foregroundStyle(.secondary)
                .padding(.top, 1)
            }
        }
    }

    private func layerRow(_ layer: MarkupLayer) -> some View {
        let selected = model.selectedLayerID == layer.id
        let name = Binding(
            get: {
                model.layers.first(where: { $0.id == layer.id })?.name ?? layer.name
            },
            set: { model.renameLayer(id: layer.id, to: $0) }
        )

        return HStack(spacing: 5) {
            Button {
                model.toggleLayerVisibility(id: layer.id)
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .inkFont(9.5)
                    .foregroundStyle(layer.isVisible ? Color.secondary : Color.secondary.opacity(0.45))
                    .frame(width: 16, height: 18)
            }
            .buttonStyle(.plain)
            .help(layer.isVisible ? "Hide layer" : "Show layer")
            .accessibilityLabel(layer.isVisible ? "Hide \(layer.name)" : "Show \(layer.name)")

            Button {
                model.toggleLayerLock(id: layer.id)
            } label: {
                Image(systemName: layer.isLocked ? "lock.fill" : "lock.open")
                    .inkFont(9)
                    .foregroundStyle(layer.isLocked ? Theme.accent : Color.secondary.opacity(0.45))
                    .frame(width: 15, height: 18)
            }
            .buttonStyle(.plain)
            .help(layer.isLocked ? "Unlock layer" : "Lock layer")
            .accessibilityLabel(layer.isLocked ? "Unlock \(layer.name)" : "Lock \(layer.name)")

            Image(systemName: "square.on.square")
                .inkFont(9.5)
                .foregroundStyle(selected ? Theme.accent : Color.secondary)
                .frame(width: 16)

            TextField(
                "Layer name",
                text: name,
                onEditingChanged: { editing in
                    if editing {
                        model.beginContinuousEdit()
                    } else {
                        model.endContinuousEdit()
                    }
                },
                onCommit: {
                    model.endContinuousEdit()
                }
            )
            .textFieldStyle(.plain)
            .inkFont(10.5, weight: selected ? .semibold : .regular)
            .foregroundStyle(layer.isVisible ? Color.primary : Color.secondary)
            .help("Rename layer")

            Spacer(minLength: 0)

            if layer.isLocked {
                Image(systemName: "lock.fill")
                    .inkFont(8)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.13) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectLayer(id: layer.id)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Layer \(layer.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func inspectorButton(
        _ symbol: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .inkFont(10.5, weight: .medium)
                .foregroundStyle(Color.secondary)
                .frame(width: 25, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: Adjustments

    private var adjustmentsPanel: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("PRESETS")
                .inkFont(9.5, weight: .semibold)
                .foregroundStyle(.secondary)
                .tracking(0.8)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 5),
                    GridItem(.flexible(), spacing: 5),
                ],
                spacing: 5
            ) {
                ForEach(MarkupAdjustmentPreset.allCases) { preset in
                    let active = model.adjustments == preset.adjustments
                    Button(preset.label) {
                        model.applyAdjustmentPreset(preset)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(active ? Theme.accent : Color.secondary)
                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                }
            }

            Divider()

            Text("LIGHT & COLOUR")
                .inkFont(9.5, weight: .semibold)
                .foregroundStyle(.secondary)
                .tracking(0.8)

            adjustmentSlider(
                "Exposure",
                value: adjustmentBinding(\.exposure),
                range: -2...2,
                display: String(format: "%+.2f EV", model.adjustments.exposure)
            )
            adjustmentSlider(
                "Contrast",
                value: adjustmentBinding(\.contrast),
                range: 0.5...1.5,
                display: "\(Int((model.adjustments.contrast * 100).rounded()))%"
            )
            adjustmentSlider(
                "Saturation",
                value: adjustmentBinding(\.saturation),
                range: 0...2,
                display: "\(Int((model.adjustments.saturation * 100).rounded()))%"
            )
            adjustmentSlider(
                "Vibrance",
                value: adjustmentBinding(\.vibrance),
                range: -1...1,
                display: String(format: "%+.0f", model.adjustments.vibrance * 100)
            )
            adjustmentSlider(
                "Warmth",
                value: adjustmentBinding(\.warmth),
                range: 2000...11000,
                display: "\(Int(model.adjustments.warmth)) K"
            )
            adjustmentSlider(
                "Tint",
                value: adjustmentBinding(\.tint),
                range: -100...100,
                display: String(format: "%+.0f", model.adjustments.tint)
            )

            Divider()

            Text("EFFECTS")
                .inkFont(9.5, weight: .semibold)
                .foregroundStyle(.secondary)
                .tracking(0.8)

            adjustmentSlider(
                "Sepia",
                value: adjustmentBinding(\.sepia),
                range: 0...1,
                display: "\(Int((model.adjustments.sepia * 100).rounded()))%"
            )
            adjustmentSlider(
                "Sharpen",
                value: adjustmentBinding(\.sharpness),
                range: 0...1,
                display: "\(Int((model.adjustments.sharpness * 100).rounded()))%"
            )
            adjustmentSlider(
                "Blur",
                value: adjustmentBinding(\.blur),
                range: 0...20,
                display: String(format: "%.1f px", model.adjustments.blur)
            )
            adjustmentSlider(
                "Vignette",
                value: adjustmentBinding(\.vignette),
                range: 0...2,
                display: "\(Int((model.adjustments.vignette * 100).rounded()))%"
            )

            Divider()

            HStack(spacing: 6) {
                Button("Reset") {
                    model.resetAdjustments()
                }
                .controlSize(.small)
                .disabled(!model.hasAdjustments)

                Spacer()

                Button("Apply to Image") {
                    model.applyAdjustments()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(!model.hasAdjustments)
            }

            Text("Adjustments affect the background and stay undoable. Apply bakes them in; markup layers remain editable above it.")
                .inkFont(9)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func adjustmentBinding(
        _ keyPath: WritableKeyPath<MarkupAdjustments, Double>
    ) -> Binding<Double> {
        Binding(
            get: { model.adjustments[keyPath: keyPath] },
            set: { value in
                model.setAdjustments { $0[keyPath: keyPath] = value }
            }
        )
    }

    private func adjustmentSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        display: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text(title)
                    .inkFont(10)
                    .foregroundStyle(.primary)
                Spacer()
                Text(display)
                    .inkFont(9)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(
                value: value,
                in: range,
                onEditingChanged: { editing in
                    if editing {
                        model.beginContinuousEdit()
                    } else {
                        model.endContinuousEdit()
                    }
                }
            )
            .controlSize(.small)
        }
    }

    // MARK: Brush

    private var brushPanel: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("BRUSH")
                .inkFont(9.5, weight: .semibold)
                .foregroundStyle(.secondary)
                .tracking(0.8)

            HStack(spacing: 8) {
                ColorPicker(
                    "Markup colour",
                    selection: Binding(
                        get: { Color(hex: model.colorHex) },
                        set: { newValue in
                            if let hex = newValue.hexString {
                                model.useColor(hex)
                            }
                        }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
                .frame(width: 26)

                Text(model.colorHex.uppercased())
                    .inkFont(10, design: .monospaced)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            adjustmentSlider(
                "Size",
                value: Binding(
                    get: { model.lineWidth },
                    set: { model.lineWidth = $0 }
                ),
                range: 1...40,
                display: "\(Int(model.lineWidth)) px"
            )

            adjustmentSlider(
                "Opacity",
                value: Binding(
                    get: { model.brushOpacity },
                    set: { model.brushOpacity = $0 }
                ),
                range: 0.05...1,
                display: "\(Int((model.brushOpacity * 100).rounded()))%"
            )

            Toggle("Fill rectangles and ellipses", isOn: $model.shapeFilled)
                .toggleStyle(.checkbox)
                .inkFont(10.5)

            Text("The brush applies to the selected layer. Use the eraser to remove marks from that layer only.")
                .inkFont(9.5)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            VStack(alignment: .leading, spacing: 3) {
                Text("DRAWING ON")
                    .inkFont(9, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .tracking(0.8)
                Text(model.selectedLayerName)
                    .inkFont(11, weight: .medium)
                    .lineLimit(1)
                if !model.canEditSelectedLayer {
                    Label("Select a visible, unlocked layer to draw.", systemImage: "exclamationmark.triangle")
                        .inkFont(9.5)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
