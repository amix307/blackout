import AppKit
import BlackoutCore
import BlackoutPresentation
import BlackoutSystem

@MainActor
extension AppController {
    // MARK: - Displayed text

    var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev"
    }

    var statusFormatter: StatusTextFormatter {
        StatusTextFormatter(localization: localization)
    }

    func monitorStatusLine() -> String {
        statusFormatter.monitorStatusLine(engine.monitorState)
    }

    func lastCommandLine() -> String {
        statusFormatter.lastCommandLine(engine.persisted.lastCommand)
    }

    func pauseLine(at now: Date) -> String? {
        statusFormatter.pauseLine(engine.pauseStatus(at: now))
    }

    func automationLines(at now: Date) -> [String] {
        statusFormatter.automationLines(settings: settings, engine: engine, at: now)
    }

    func nextScheduleDescription(at now: Date = Date()) -> String? {
        statusFormatter.nextScheduleDescription(settings: settings, engine: engine, at: now)
    }

    func diagnosticsText() -> String {
        let builder = DiagnosticsReportBuilder(
            store: store,
            logger: logger,
            displayService: displayService,
            activityReader: activityReader,
            detector: detector,
            engine: engine,
            settings: settings,
            localization: localization,
            appVersion: appVersion,
            hotKeyRegistrationError: hotKeyRegistrationError
        )
        return builder.build()
    }

    // MARK: - Notices

    func setNotice(_ text: String, seconds: TimeInterval = 8) {
        notice = text
        noticeUntil = Date().addingTimeInterval(seconds)
    }

    func clearNotice() {
        notice = nil
        noticeUntil = nil
    }

}
