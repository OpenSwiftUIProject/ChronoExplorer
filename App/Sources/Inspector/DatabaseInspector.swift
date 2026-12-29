import ChronoExplorerCore
import SwiftUI

struct DatabaseInspector: View {
    let database: ChronoDatabaseSummary?

    var body: some View {
        if let database {
            List {
                Section(database.databaseURL.lastPathComponent) {
                    LabeledContent("Extensions", value: "\(database.extensions.count)")
                    LabeledContent("Configured widgets", value: "\(database.configuredWidgets.count)")
                    LabeledContent("Host configurations (database)", value: "\(database.hostConfigCount)")
                    LabeledContent("Push subscriptions (database)", value: "\(database.pushSubscriptionCount)")
                }
                Section("Descriptors (\(database.descriptors.count))") {
                    ForEach(database.descriptors) { descriptor in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(descriptor.displayName ?? descriptor.kind ?? "Untitled")
                                Spacer()
                                Text(descriptor.descriptorTypeName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(descriptor.kind ?? descriptor.cleanBundleIdentifier)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .help(descriptor.widgetDescription ?? descriptor.cleanBundleIdentifier)
                    }
                }
            }
            .font(.callout)
        } else {
            ContentUnavailableView(
                "No Database",
                systemImage: "cylinder.split.1x2",
                description: Text("Select a source with a database, or open a chrono.sql file.")
            )
        }
    }
}
