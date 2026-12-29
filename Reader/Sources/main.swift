import AppKit
import ChronoWidgetAccess

// No window, agent, persisted content or general-purpose command-line interface.
NSApplication.shared.finishLaunching()
do {
    try WidgetReaderApp.serve()
} catch {
    exit(EXIT_FAILURE)
}
