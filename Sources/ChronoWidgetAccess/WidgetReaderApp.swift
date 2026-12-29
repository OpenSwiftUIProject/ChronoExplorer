import AppKit
import Foundation

package enum WidgetReaderApp {
    package static var url: URL? {
        let url = Bundle.main.bundleURL.deletingLastPathComponent()
            .appendingPathComponent(ReaderConnection.helperName)
        guard let bundle = Bundle(url: url),
              bundle.bundleIdentifier == ReaderConnection.appIdentifier + ".reader",
              let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
        return url
    }

    /// Launch Services gives the Reader its own application identity. A fresh
    /// instance makes a changed privacy decision visible to the next read.
    @MainActor
    package static func send(_ request: WidgetRequest) async throws -> WidgetReply {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let connection = try ReaderConnection()
        try connection.listen()
        defer { connection.closeListener() }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [connection.id.uuidString]
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        let pid = app.processIdentifier
        return try await Task.detached(priority: .userInitiated) {
            try connection.request(request, from: pid, helper: url)
        }.value
    }

    package static func serve() throws {
        let helper = Bundle.main.bundleURL
        let app = helper.deletingLastPathComponent().appendingPathComponent("ChronoExplorer.app")
        guard CommandLine.arguments.count == 2, let id = UUID(uuidString: CommandLine.arguments[1]),
              helper.lastPathComponent == ReaderConnection.helperName
        else { throw POSIXError(.EINVAL) }
        try ReaderConnection(id: id).serve(host: app)
    }
}
