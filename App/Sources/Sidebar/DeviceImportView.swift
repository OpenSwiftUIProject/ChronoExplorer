import ChronoExplorerCore
import SwiftUI

struct DeviceImportView: View {
    let onImport: (ChronoSourceGroup) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var phones: [ChronoDeviceImporter.Phone] = []
    @State private var phone: ChronoDeviceImporter.Phone?
    @State private var containers: [ChronoDeviceImporter.Container] = []
    @State private var container: ChronoDeviceImporter.Container?
    @State private var folder = ""
    @State private var message: String?
    @State private var progress: String?
    @State private var transfer: Task<ChronoSourceGroup, Error>?
    @State private var refresh = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Import from iPhone").font(.title2.bold())
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { refresh += 1 }
                    .disabled(progress != nil)
            }
            Text("Choose a development app or shared App Group. Only exported archives are copied to this Mac. iOS keeps system widget data private.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Form {
                if !phones.isEmpty {
                    Picker("iPhone", selection: $phone) {
                        ForEach(phones) { device in
                            Text("\(device.name) · iOS \(device.version) · \(device.id.prefix(6))").tag(Optional(device))
                        }
                    }
                }
                if !containers.isEmpty {
                    Picker("Container", selection: $container) {
                        Text("Select an app or group…").tag(nil as ChronoDeviceImporter.Container?)
                        ForEach(containers) { entry in
                            Text("\(entry.isAppGroup ? "Group" : "App") · \(entry.identifier)").tag(Optional(entry))
                        }
                    }
                    if let container {
                        TextField("Export folder", text: $folder, prompt: Text(container.defaultFolder))
                            .help("Path relative to the selected container")
                    }
                }
            }
            .disabled(progress != nil)
            if let progress {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(progress)
                }
            } else if let message {
                Text(message)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    transfer?.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Import") { startImport() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(progress != nil || container == nil || phone == nil)
            }
        }
        .padding(24)
        .frame(width: 520)
        .task(id: refresh) { await loadPhones() }
        .task(id: phone) {
            if let phone { await loadContainers(on: phone) }
        }
        .onChange(of: container) {
            folder = container?.defaultFolder ?? ""
            if container != nil { message = nil }
        }
        .onDisappear { transfer?.cancel() }
    }

    private func loadPhones() async {
        progress = "Looking for paired iPhones…"
        message = nil
        phones = []
        phone = nil
        containers = []
        container = nil
        defer { progress = nil }
        do {
            phones = try await Task.detached { try ChronoDeviceImporter().phones() }.value
            phone = phones.first
            if phones.isEmpty {
                message = "Connect and unlock an iPhone paired with Xcode, then refresh."
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func loadContainers(on phone: ChronoDeviceImporter.Phone) async {
        progress = "Checking accessible containers…"
        message = nil
        containers = []
        container = nil
        defer { progress = nil }
        do {
            containers = try await Task.detached { try ChronoDeviceImporter().containers(on: phone) }.value
            if containers.isEmpty {
                message = "No accessible containers. Install a development build with Xcode and check Developer Mode."
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func startImport() {
        guard let phone, let container else { return }
        let path = folder.isEmpty ? container.defaultFolder : folder
        progress = "Importing archives…"
        message = nil
        let task = Task.detached {
            try ChronoDeviceImporter().importArchives(from: phone, container: container, folder: path)
        }
        transfer = task
        Task {
            defer {
                progress = nil
                transfer = nil
            }
            do {
                let group = try await task.value
                if !task.isCancelled { onImport(group) }
            } catch {
                if !task.isCancelled { message = error.localizedDescription }
            }
        }
    }
}
