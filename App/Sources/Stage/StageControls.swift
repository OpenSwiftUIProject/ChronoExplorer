import ChronoExplorerCore
import SwiftUI

/// Moves through an archive’s states by timeline entry and environment value.
struct StageControls: View {
    @Bindable var stage: StageModel
    let archive: StageModel.LoadedArchive

    private var entries: [ChronoAuxiliaryData.TimelineEntryInfo] { archive.auxiliary?.entries ?? [] }
    private var axes: [ChronoAuxiliaryData.EnvironmentAxis] { archive.auxiliary?.multiValuedAxes ?? [] }

    var body: some View {
        HStack(spacing: 16) {
            stateStepper
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    if let coordinate = stage.coordinate {
                        entryPicker(coordinate)
                        ForEach(axes) { axisPicker($0, coordinate: coordinate) }
                    }
                }
            }
            .scrollIndicators(.never)
            Toggle("Hit Map", systemImage: "viewfinder", isOn: $stage.options.showsHitMap)
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .controlSize(.small)
                .help("Toggle Hit Map Overlay (⇧⌘H)")
            zoomControl
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var stateStepper: some View {
        HStack(spacing: 8) {
            ControlGroup {
                Button("Previous State", systemImage: "chevron.left") { stage.stepState(by: -1) }
                Button("Next State", systemImage: "chevron.right") { stage.stepState(by: 1) }
            }
            .labelStyle(.iconOnly)
            .fixedSize()
            .disabled(!stage.hasMultipleStates)
            Text("\(stage.stateIndex + 1) of \(archive.session.stateCount)")
                .monospacedDigit()
        }
    }

    @ViewBuilder
    private func entryPicker(_ coordinate: ChronoAuxiliaryData.StateCoordinate) -> some View {
        if entries.count > 1 {
            Picker(archive.binary.isLiveActivity ? "Surface" : "Entry", selection: Binding(
                get: { coordinate.entryIndex },
                set: { stage.selectEntry($0) }
            )) {
                ForEach(entries) { Text($0.formattedDate).tag($0.index) }
            }
            .fixedSize()
        }
    }

    private func axisPicker(
        _ axis: ChronoAuxiliaryData.EnvironmentAxis,
        coordinate: ChronoAuxiliaryData.StateCoordinate
    ) -> some View {
        Picker(axis.friendlyName, selection: Binding(
            get: { coordinate.axisValueIndices[axis.key] ?? 0 },
            set: { stage.selectValue($0, forAxis: axis.key) }
        )) {
            ForEach(axis.displayValues.indices, id: \.self) { Text(axis.displayValues[$0]).tag($0) }
        }
        .fixedSize()
    }

    private var zoomControl: some View {
        HStack(spacing: 6) {
            Button("Zoom Out", systemImage: "minus") { stage.zoom(by: -1) }
                .disabled(stage.zoomScale <= StageModel.zoomRange.lowerBound)
            Button {
                stage.zoomScale = 1
            } label: {
                Text(stage.zoomScale, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .frame(width: 44)
            }
            .help("Actual size")
            Button("Zoom In", systemImage: "plus") { stage.zoom(by: 1) }
                .disabled(stage.zoomScale >= StageModel.zoomRange.upperBound)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}
