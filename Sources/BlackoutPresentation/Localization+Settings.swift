import BlackoutCore
import Foundation

/// Settings-window strings. Kept out of the view code so each section stays short and readable.
extension Localization {
    // MARK: Language

    public var settingsLanguageTitle: String { t("Язык интерфейса", "Interface Language") }
    public var settingsLanguageSubtitle: String {
        t(
            "Применяется сразу, без перезапуска. «Как в системе» использует основной язык macOS; при первом запуске выбрано это значение.",
            "Applies immediately without restarting. “Follow system” uses the primary language of macOS; it is selected on first launch."
        )
    }

    // MARK: Manual control

    public var settingsManualTitle: String { t("Ручное управление", "Manual Control") }
    public var settingsTurnOffTitle: String { t("Отключить монитор", "Turn Off Monitor") }
    public var settingsTurnOffCaption: String {
        t(
            "Глобальная горячая клавиша. Работает при паузе автоматики и при любых исключениях бездействия.",
            "Global hotkey. Works while automation is paused and during any idle exception."
        )
    }
    public var settingsTurnOnTitle: String { t("Включить монитор", "Turn On Monitor") }
    public var settingsTurnOnCaption: String {
        t(
            "Явная команда и горячая клавиша. Поле можно очистить клавишей Delete. Случайный ввод после ручного отключения монитор не включает.",
            "Explicit command and hotkey. Press Delete to clear the field. Accidental input never turns the monitor back on after a manual turn-off."
        )
    }
    public var hotkeyRecorderOffLabel: String { t("Горячая клавиша отключения монитора", "Turn-off monitor hotkey") }
    public var hotkeyRecorderOnLabel: String { t("Горячая клавиша включения монитора", "Turn-on monitor hotkey") }

    public func settingsMechanismCaption(mechanismName: String) -> String {
        t(
            "Механизм: \(mechanismName) (динамически найдена приватная функция SkyLight/CoreGraphics). Отключение и программное включение выполняются через эту функцию; результат каждой команды подтверждается по списку активных дисплеев.",
            "Mechanism: \(mechanismName) (a private SkyLight/CoreGraphics function resolved at runtime). Turn-off and turn-on are performed through this function; every command result is confirmed against the active display list."
        )
    }

    public var settingsTurnOnUnavailableText: String {
        t(
            "Программное включение не подтверждено: системная функция SLSConfigureDisplayEnabled/CGSConfigureDisplayEnabled не найдена. Кнопка «Включить монитор» и автовключение недоступны; включайте монитор кнопкой питания.",
            "Programmatic turn-on is unavailable: the system function SLSConfigureDisplayEnabled/CGSConfigureDisplayEnabled was not found. “Turn On Monitor” and auto-wake are unavailable; use the monitor’s power button."
        )
    }

    // MARK: Ordinary idle

    public var settingsDayIdleTitle: String { t("Обычное бездействие", "Ordinary Idle") }
    public var settingsDayIdleSubtitle: String {
        t(
            "Однократное отключение, когда пользовательский ввод отсутствует дольше тайм-аута. После отключения цикл считается обработанным; новый цикл начинается после ввода или подтверждённого включения монитора.",
            "A single turn-off when there has been no user input for longer than the timeout. After turning off, the cycle is considered handled; a new cycle starts after input or a confirmed turn-on of the monitor."
        )
    }
    public var settingsDayIdleToggle: String {
        t("Отключать монитор при бездействии", "Turn off the monitor when idle")
    }
    public var settingsDayIdleTimeout: String { t("Тайм-аут бездействия", "Idle timeout") }
    public var settingsDayIdleCaption: String {
        t(
            "Начальное значение — 15 минут. После окончания исключения, паузы или включения монитора отсчёт начинается заново на полный тайм-аут.",
            "The initial value is 15 minutes. After an exception ends, after a pause, or after the monitor is turned on, the countdown restarts from the full timeout."
        )
    }

    // MARK: Night idle

    public var settingsNightIdleTitle: String { t("Ночное бездействие", "Night Idle") }
    public var settingsNightIdleSubtitle: String {
        t(
            "Внутри ночного интервала ночной тайм-аут заменяет обычный. Работать можно сколько угодно: таймер сбрасывается при вводе. В конце интервала просто возвращается обычный тайм-аут — монитор принудительно не включается.",
            "Inside the night interval the night timeout replaces the ordinary one. You can work as long as you like: input resets the timer. When the interval ends, the ordinary timeout simply returns — the monitor is never forced on."
        )
    }
    public var settingsNightIdleToggle: String { t("Включить ночной режим бездействия", "Enable night idle mode") }
    public var settingsNightInterval: String { t("Интервал:", "Interval:") }
    public var settingsFrom: String { t("с", "from") }
    public var settingsTo: String { t("до", "to") }
    public var settingsNightStartAccessibility: String { t("Начало ночного интервала", "Night interval start") }
    public var settingsNightEndAccessibility: String { t("Конец ночного интервала", "Night interval end") }
    public var settingsNightTimeout: String { t("Ночной тайм-аут", "Night timeout") }
    public var settingsNightEmptyInterval: String {
        t(
            "Начало и конец интервала совпадают — ночной интервал считается пустым и не срабатывает.",
            "The start and end of the interval are the same — the night interval is empty and will not fire."
        )
    }
    public var settingsNightIdleCaption: String {
        t(
            "Начальные значения: 00:00–08:00 и 2 минуты. Интервал может переходить через полночь, например 22:00–06:00. Ночное правило можно использовать и без обычного.",
            "Initial values: 00:00–08:00 and 2 minutes. The interval may cross midnight, for example 22:00–06:00. The night rule can be used without the ordinary one."
        )
    }

    // MARK: Strict schedule

    public var settingsScheduleTitle: String { t("Строгое расписание", "Strict Schedule") }
    public var settingsScheduleSubtitle: String {
        t(
            "Одно отключение в назначенное время и выбранные дни недели, даже если идёт видео, звонок, демонстрация экрана или активно выбранное приложение. Это не запрет пользоваться монитором до утра: после ручного включения действуют обычный или ночной тайм-аут и их исключения.",
            "One turn-off at the specified time on the selected weekdays, even during video, a call, screen sharing, or while a selected application is active. It does not forbid using the monitor until morning: after a manual turn-on, the ordinary or night timeout and their exceptions apply."
        )
    }
    public var settingsScheduleToggle: String { t("Включить строгое расписание", "Enable strict schedule") }
    public var settingsScheduleTime: String { t("Время:", "Time:") }
    public var settingsScheduleTimeAccessibility: String { t("Время строгого расписания", "Strict schedule time") }
    public var settingsScheduleDays: String { t("Дни:", "Days:") }
    public var settingsScheduleNotFiring: String {
        t(
            "Расписание не сработает: выберите хотя бы один день недели.",
            "The schedule will not fire: select at least one weekday.")
    }

    public func settingsScheduleNext(relative: String) -> String {
        t("Ближайшее срабатывание: \(relative)", "Next occurrence: \(relative)")
    }

    public var settingsScheduleCaption: String {
        t(
            "Пауза автоматики останавливает и расписание; событие, пропущенное из-за паузы, не выполняется задним числом. Пропущенные события при запуске приложения, пробуждении Mac, переводе часов или смене часового пояса также не выполняются: следующее событие — ближайшее будущее срабатывание. Уже исполненное событие не повторяется после ручного включения, переоценки правил или перезапуска. Часовой пояс: \(TimeZone.current.identifier).",
            "Pausing automation also stops the schedule; an occurrence missed during a pause is not replayed later. Occurrences missed at app launch, Mac wake, clock changes, or time zone changes are not replayed either: the next occurrence is the nearest future one. An occurrence that has already fired is not repeated after a manual turn-on, rule re-evaluation, or restart. Time zone: \(TimeZone.current.identifier)."
        )
    }

    public var weekdayShortNames: [String] {
        if language == .russian {
            return ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
        }
        return ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    }

    // MARK: Exceptions

    public var settingsExceptionsTitle: String { t("Исключения для бездействия", "Idle Exceptions") }
    public var settingsExceptionsSubtitle: String {
        t(
            "Все четыре исключения приостанавливают только обычный и ночной таймеры. Ручное отключение и строгое расписание они не останавливают. После последнего исключения запускается полный новый тайм-аут. Исключение не включает ранее отключённый монитор.",
            "All four exceptions pause only the ordinary and night timers. They do not stop a manual turn-off or the strict schedule. After the last exception ends, a full new timeout starts. An exception never turns on a monitor that was previously turned off."
        )
    }
    public var settingsVideoToggle: String { t("Видео", "Video") }
    public var settingsVideoCaption: String {
        t(
            "Срабатывает на системный запрос не выключать дисплей от видео: Google Chrome — «Video Wake Lock», Firefox — «video-playing». Проверено на аудио и видео: музыка сама по себе не блокирует. IINA (её запрос не отличает аудио от видео), Safari и другие плееры автоматически не определяются — добавьте приложение в список ниже или используйте паузу.",
            "Triggered by a system request to keep the display awake from video: Google Chrome — “Video Wake Lock”, Firefox — “video-playing”. Verified with both audio and video: music alone does not block. IINA (its request does not distinguish audio from video), Safari, and other players are not detected automatically — add the application to the list below or use a pause."
        )
    }
    public var settingsCallsToggle: String { t("Звонки — активный микрофон", "Calls — active microphone") }
    public var settingsCallsCaption: String {
        t(
            "Наблюдаемый признак: приложение из списка (Telegram, Zoom, Google Chrome, Firefox, Safari, Jitsi, Яндекс Телемост, Контур.Толк, FaceTime) реально захватывает микрофон. Это не доказывает именно звонок: голосовое сообщение тоже приостановит таймер. Демонстрация экрана без микрофона так не определяется.",
            "Observed sign: an application from the list (Telegram, Zoom, Google Chrome, Firefox, Safari, Jitsi, Yandex Telemost, Kontur.Talk, FaceTime) is actually capturing the microphone. This does not prove a call is in progress: a voice message will also pause the timer. Screen sharing without a microphone is not detected this way."
        )
    }
    public var settingsScreenShareToggle: String {
        t("Демонстрация экрана — Zoom (CptHost)", "Screen sharing — Zoom (CptHost)")
    }
    public var settingsScreenShareCaption: String {
        t(
            "Наблюдаемый признак: запущен вспомогательный процесс Zoom CptHost. Демонстрация экрана из браузера и других приложений автоматически не определяется — используйте паузу или исключение приложения.",
            "Observed sign: Zoom’s helper process CptHost is running. Screen sharing from browsers and other applications is not detected automatically — use a pause or an application exception."
        )
    }
    public var settingsSelectedAppsToggle: String { t("Выбранные приложения", "Selected Applications") }
    public var settingsSelectedAppsCaption: String {
        t(
            "«Пока приложение активно» — приложение является самым передним. «Пока приложение запущено» — работает и в фоне. Можно добавить несколько приложений с разными режимами.",
            "“While the application is active” — the application is frontmost. “While the application is running” — it also counts in the background. You can add several applications with different modes."
        )
    }
    public var settingsOn: String { t("Вкл", "On") }
    public var settingsRemove: String { t("Удалить", "Remove") }
    public var settingsAddApplication: String { t("Добавить приложение…", "Add Application…") }

    public func settingsSelectedAppEnabledAccessibility(name: String) -> String {
        t("Приложение \(name) включено", "Application \(name) enabled")
    }

    public func settingsSelectedAppModeAccessibility(name: String) -> String {
        t("Режим исключения для \(name)", "Exception mode for \(name)")
    }

    // MARK: Auto-wake

    public var settingsAutoWakeTitle: String {
        t("Включение после автоматического отключения", "Turn-On After Automatic Turn-Off")
    }
    public var settingsAutoWakeSubtitle: String {
        t(
            "Автовключение относится только к отключению по бездействию или строгому расписанию. Ручное отключение случайным вводом не отменяется: для него есть явная команда и горячая клавиша. События самого отключения не считаются вводом для включения.",
            "Auto-wake applies only to a turn-off by idle or by the strict schedule. A manual turn-off is never cancelled by accidental input: use the explicit command or hotkey instead. Events from the turn-off itself do not count as wake input."
        )
    }
    public var settingsAutoWakeMode: String { t("Режим:", "Mode:") }
    public var settingsAutoWakeCaption: String {
        t(
            "По умолчанию автовключение выключено. «От клавиатуры» реагирует на нажатие клавиши или модификатора; «от клавиатуры и мыши» — также на движение и кнопки мыши, прокрутку и перетаскивание. Физическая кнопка питания может изменить состояние вне приложения — приложение обнаружит монитор в списке активных и начнёт новый цикл без немедленного повторного отключения.",
            "Auto-wake is off by default. “Keyboard” reacts to a key or modifier press; “keyboard and mouse” also reacts to mouse movement, buttons, scrolling, and dragging. A physical power button can change the state outside the app — the app will notice the monitor in the active list and start a new cycle without immediately turning it off again."
        )
    }
    public var settingsAutoWakeUnavailable: String {
        t(
            "Программное включение не подтверждено на этой системе, поэтому автовключение от ввода недоступно. Приложение продолжает выполнять отключение; включайте монитор кнопкой питания.",
            "Programmatic turn-on is not available on this system, so wake-on-input is unavailable. The app still performs turn-off; use the monitor’s power button to turn it on."
        )
    }

    // MARK: Launch at login and footer

    public var settingsLoginTitle: String { t("Запуск при входе в систему", "Launch at Login") }
    public var settingsLoginToggle: String { t("Запускать Blackout при входе", "Launch Blackout at login") }

    public func settingsLoginCaption(agentPath: String) -> String {
        t(
            "Создаётся пользовательский LaunchAgent: \(agentPath). Отключить запуск можно этим переключателем или в «Системные настройки → Основные → Элементы входа». Перемещение приложения меняет путь агента при следующем запуске; при необходимости включите переключатель заново.",
            "A per-user LaunchAgent is created: \(agentPath). You can disable it with this switch or in “System Settings → General → Login Items”. Moving the app updates the agent path on the next launch; if needed, turn the switch off and on again."
        )
    }

    public func settingsStorageCaption(path: String) -> String {
        t("Настройки хранятся локально: \(path)", "Settings are stored locally: \(path)")
    }

    public var settingsFooterCaption: String {
        t(
            "Автоматические правила при первом запуске выключены; включите их после проверки отключения и настройки времени. Приложение не отправляет Mac в сон и не меняет настройки питания macOS.",
            "Automatic rules are off on first launch; enable them after testing turn-off and configuring the times. The app never puts the Mac to sleep and does not change macOS power settings."
        )
    }
}
