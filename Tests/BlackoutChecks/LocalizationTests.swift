import BlackoutCore
import Foundation

final class LocalizationTests: TestCase {
    private let russian = Localization(language: .russian)
    private let english = Localization(language: .english)

    @objc func testLanguageResolution() {
        XCTAssertEqual(Localization.resolve(.system, preferredLanguages: ["ru-RU", "en-RU"]), .russian)
        XCTAssertEqual(Localization.resolve(.system, preferredLanguages: ["ru"]), .russian)
        XCTAssertEqual(Localization.resolve(.system, preferredLanguages: ["en-US", "ru-RU"]), .english)
        XCTAssertEqual(Localization.resolve(.system, preferredLanguages: ["de-DE"]), .english)
        XCTAssertEqual(Localization.resolve(.system, preferredLanguages: []), .english)
        XCTAssertEqual(Localization.resolve(.russian, preferredLanguages: ["en-US"]), .russian)
        XCTAssertEqual(Localization.resolve(.english, preferredLanguages: ["ru-RU"]), .english)
        XCTAssertEqual(ResolvedLanguage.russian.locale.identifier, "ru_RU")
        XCTAssertEqual(ResolvedLanguage.english.locale.identifier, "en_US")
    }

    @objc func testTitlesSwitchBetweenRussianAndEnglish() {
        XCTAssertEqual(CommandOutcome.confirmed.title(using: russian), "состояние подтверждено")
        XCTAssertEqual(CommandOutcome.confirmed.title(using: english), "state confirmed")
        XCTAssertEqual(CommandAction.off.verb(using: russian), "отключить")
        XCTAssertEqual(CommandAction.on.verb(using: russian), "включить")
        XCTAssertEqual(CommandAction.off.verb(using: english), "turn off")
        XCTAssertEqual(CommandAction.on.verb(using: english), "turn on")
        XCTAssertEqual(CommandReason.strictSchedule.title(using: russian), "строгое расписание")
        XCTAssertEqual(CommandReason.strictSchedule.title(using: english), "strict schedule")
        XCTAssertEqual(CommandReason.autoWakeMouse.title(using: english), "mouse movement/input")

        XCTAssertEqual(AutoWakeMode.keyboardAndMouse.title(using: russian), "от клавиатуры и мыши")
        XCTAssertEqual(AutoWakeMode.keyboardAndMouse.title(using: english), "keyboard and mouse")
        XCTAssertEqual(AutoWakeMode.off.title(using: english), "off")
        XCTAssertEqual(AppExceptionMode.active.title(using: russian), "пока приложение активно")
        XCTAssertEqual(AppExceptionMode.active.title(using: english), "while the application is active")
        XCTAssertEqual(AppExceptionMode.running.title(using: english), "while the application is running")

        let video = IdleException.video(appName: "Google Chrome", assertion: "Video Wake Lock")
        XCTAssertEqual(
            video.menuReason(using: russian), "Таймер приостановлен: видео — Google Chrome — «Video Wake Lock»")
        XCTAssertEqual(video.menuReason(using: english), "Timer paused: video — Google Chrome — “Video Wake Lock”")
        XCTAssertEqual(video.categoryTitle(using: russian), "Видео")
        XCTAssertEqual(video.categoryTitle(using: english), "Video")

        let telegram = IdleException.call(appName: "Telegram", englishName: "Telegram")
        XCTAssertEqual(telegram.menuReason(using: russian), "Таймер приостановлен: активный микрофон — Telegram")
        XCTAssertEqual(telegram.menuReason(using: english), "Timer paused: active microphone — Telegram")
        XCTAssertEqual(telegram.categoryTitle(using: russian), "Активный микрофон")

        let telemost = IdleException.call(appName: "Яндекс Телемост", englishName: "Yandex Telemost")
        XCTAssertEqual(telemost.menuReason(using: russian), "Таймер приостановлен: активный микрофон — Яндекс Телемост")
        XCTAssertEqual(telemost.menuReason(using: english), "Timer paused: active microphone — Yandex Telemost")

        let share = IdleException.screenShare(appName: "Zoom", process: "CptHost")
        XCTAssertEqual(share.menuReason(using: english), "Timer paused: screen sharing — Zoom (CptHost process)")
        XCTAssertEqual(
            share.menuReason(using: russian), "Таймер приостановлен: демонстрация экрана — Zoom (процесс CptHost)")
        XCTAssertEqual(share.categoryTitle(using: english), "Screen sharing")
        XCTAssertEqual(share.categoryTitle(using: russian), "Демонстрация экрана")

        let activeApp = IdleException.selectedApp(name: "Xcode", bundleID: "com.apple.dt.Xcode", mode: .active)
        XCTAssertEqual(
            activeApp.menuReason(using: russian), "Таймер приостановлен: выбранное приложение — Xcode (активно)")
        XCTAssertEqual(activeApp.menuReason(using: english), "Timer paused: selected application — Xcode (active)")
        let runningApp = IdleException.selectedApp(name: "Xcode", bundleID: "com.apple.dt.Xcode", mode: .running)
        XCTAssertEqual(
            runningApp.menuReason(using: russian), "Таймер приостановлен: выбранное приложение — Xcode (запущено)")
        XCTAssertEqual(runningApp.menuReason(using: english), "Timer paused: selected application — Xcode (running)")

        XCTAssertEqual(Fixtures.dummy.displayName(using: russian), "монитор 16")
        XCTAssertEqual(Fixtures.dummy.displayName(using: english), "monitor 16")
        XCTAssertEqual(Fixtures.monitor.displayName(using: russian), "34R83Q")
        XCTAssertEqual(Fixtures.monitor.technicalName, "34R83Q")
        XCTAssertEqual(Fixtures.dummy.technicalName, "monitor 16")

        XCTAssertEqual(AppLanguage.system.title(using: russian), "Как в системе")
        XCTAssertEqual(AppLanguage.system.title(using: english), "Follow system")
        XCTAssertEqual(AppLanguage.russian.title(using: english), "Русский")
        XCTAssertEqual(AppLanguage.english.title(using: russian), "English")
        XCTAssertEqual(english.locale.identifier, "en_US")
        XCTAssertEqual(russian.locale.identifier, "ru_RU")
    }

    @objc func testPluralForms() {
        // Russian: 1 монитор, 2 монитора, 5 мониторов, 11 мониторов, 21 монитор, 22 монитора.
        XCTAssertEqual(russian.plural(1, one: "монитор", few: "монитора", many: "мониторов"), "монитор")
        XCTAssertEqual(russian.plural(2, one: "монитор", few: "монитора", many: "мониторов"), "монитора")
        XCTAssertEqual(russian.plural(5, one: "монитор", few: "монитора", many: "мониторов"), "мониторов")
        XCTAssertEqual(russian.plural(11, one: "монитор", few: "монитора", many: "мониторов"), "мониторов")
        XCTAssertEqual(russian.plural(21, one: "монитор", few: "монитора", many: "мониторов"), "монитор")
        XCTAssertEqual(russian.plural(22, one: "монитор", few: "монитора", many: "мониторов"), "монитора")
        XCTAssertEqual(russian.plural(25, one: "монитор", few: "монитора", many: "мониторов"), "мониторов")

        // English: singular only for exactly one.
        let forms = (
            one: "external monitor", few: "external monitors", many: "external monitors",
            englishOne: "external monitor", englishMany: "external monitors"
        )
        XCTAssertEqual(
            english.plural(
                1, one: forms.one, few: forms.few, many: forms.many,
                englishOne: forms.englishOne, englishMany: forms.englishMany),
            "external monitor"
        )
        XCTAssertEqual(
            english.plural(
                0, one: forms.one, few: forms.few, many: forms.many,
                englishOne: forms.englishOne, englishMany: forms.englishMany),
            "external monitors"
        )
        XCTAssertEqual(
            english.plural(
                2, one: forms.one, few: forms.few, many: forms.many,
                englishOne: forms.englishOne, englishMany: forms.englishMany),
            "external monitors"
        )
    }

    @objc func testOutcomeIssueCodesAreTranslated() {
        XCTAssertEqual(
            CommandOutcome.sentUnconfirmed(CommandIssue.displayStillActive).title(using: english),
            "command sent, state not confirmed: monitor remained in the active display list"
        )
        XCTAssertEqual(
            CommandOutcome.sentUnconfirmed(CommandIssue.displayNotAppeared).title(using: english),
            "command sent, state not confirmed: monitor did not appear in the active display list"
        )
        XCTAssertEqual(
            CommandOutcome.failed(CommandIssue.displayIDTaken(3)).title(using: english),
            "error: display ID 3 now belongs to another monitor — command not sent"
        )
        XCTAssertEqual(
            CommandOutcome.failed(CommandIssue.displayNotFound).title(using: english),
            "error: monitor is not in the active display list — command not sent"
        )
        XCTAssertEqual(
            CommandOutcome.failed(CommandIssue.configureReturned("SLSConfigureDisplayEnabled", -536_870_210)).title(
                using: english),
            "error: SLSConfigureDisplayEnabled returned code -536870210"
        )
        XCTAssertEqual(
            CommandOutcome.failed(CommandIssue.beginFailed(-1)).title(using: english),
            "error: CGBeginDisplayConfiguration: code -1"
        )
        XCTAssertEqual(
            CommandOutcome.failed("some legacy text").title(using: english),
            "error: some legacy text"
        )

        XCTAssertEqual(
            CommandOutcome.sentUnconfirmed(CommandIssue.displayStillActive).title(using: russian),
            "команда отправлена, состояние не подтверждено: монитор остался в списке активных"
        )
        XCTAssertEqual(
            CommandOutcome.failed(CommandIssue.displayIDTaken(7)).title(using: russian),
            "ошибка: display ID 7 теперь принадлежит другому монитору — команда не отправлена"
        )
        XCTAssertEqual(
            CommandOutcome.failed(CommandIssue.completeFailed(-2)).title(using: russian),
            "ошибка: CGCompleteDisplayConfiguration: код -2"
        )
        XCTAssertEqual(
            CommandOutcome.failed(CommandIssue.manualNoEnable).title(using: russian),
            "ошибка: программное включение недоступно на этой системе"
        )
    }

    @objc func testLanguagePreferenceInSettings() {
        XCTAssertEqual(Settings().language, .system)

        let missing = #"{"idleEnabled": true}"#.data(using: .utf8)!
        let decodedMissing = try! JSONDecoder().decode(Settings.self, from: missing)
        XCTAssertEqual(decodedMissing.language, .system)
        XCTAssertTrue(decodedMissing.idleEnabled)

        let invalid = #"{"language": "de", "idleEnabled": true}"#.data(using: .utf8)!
        let decodedInvalid = try! JSONDecoder().decode(Settings.self, from: invalid)
        XCTAssertEqual(decodedInvalid.language, .system)
        XCTAssertTrue(decodedInvalid.idleEnabled)

        for language in AppLanguage.allCases {
            var settings = Settings()
            settings.language = language
            let data = try! JSONEncoder().encode(settings)
            let decoded = try! JSONDecoder().decode(Settings.self, from: data)
            XCTAssertEqual(decoded.language, language)
        }

        var englishSettings = Settings()
        englishSettings.language = .english
        let data = try! JSONEncoder().encode(englishSettings)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"language\":\"en\""), "settings JSON should contain the language key")
    }
}
