import BlackoutCore
import Foundation

extension Localization {
    public var cliUsage: String {
        if language == .russian {
            return """
                blackoutctl — диагностика и явные аппаратные тесты Blackout.

                Команды:
                  status                         состояние дисплеев, механизма, настроек и детекторов
                  probe                          подробная диагностика ввода, power assertions и микрофона
                  test-cycle [--off-seconds N]   ЯВНЫЙ тест: отключить монитор, подождать N секунд (по умолчанию 4),
                                                 затем включить обратно и проверить оба состояния
                  off [--hold] [--seconds N]     отключить монитор и оставить выключенным (для теста кнопкой питания);
                                                 без --hold автоматически включит обратно через N секунд (по умолчанию 6)
                  on                             включить монитор, отключённый командой off
                  help                           эта справка

                Переменная BLACKOUT_DATA_DIR задаёт каталог состояния (по умолчанию
                ~/Library/Application Support/MonitorBlackout).
                Язык вывода следует настройке «Язык интерфейса» приложения (по умолчанию — язык системы).
                """
        }
        return """
            blackoutctl — diagnostics and explicit hardware tests for Blackout.

            Commands:
              status                         state of displays, mechanism, settings and detectors
              probe                          detailed input, power assertion and microphone diagnostics
              test-cycle [--off-seconds N]   EXPLICIT test: turn the monitor off, wait N seconds (default 4),
                                             then turn it back on and verify both states
              off [--hold] [--seconds N]     turn the monitor off and leave it off (to test the power button);
                                             without --hold it turns back on automatically after N seconds (default 6)
              on                             turn on the monitor turned off by the off command
              help                           this help

            The BLACKOUT_DATA_DIR environment variable overrides the state directory (default
            ~/Library/Application Support/MonitorBlackout).
            The output language follows the app's Interface Language setting (system language by default).
            """
    }

    public func cliArgumentError(_ error: CLIArgumentError) -> String {
        switch error {
        case .unknownCommand(let command):
            return t(
                "Неизвестная команда: \(command). Используйте «blackoutctl help».",
                "Unknown command: \(command). Use “blackoutctl help”."
            )
        case .unknownOption(let option):
            return t(
                "Неизвестный параметр или лишний аргумент: \(option)", "Unknown option or extra argument: \(option)")
        case .missingValue(let option):
            return t("Для параметра \(option) не указано значение.", "Missing value for \(option).")
        case .invalidNumber(let option, let value):
            return t(
                "Параметр \(option): «\(value)» не является числом.", "Option \(option): “\(value)” is not a number.")
        case .outOfRange(let option, let minimum):
            let minimumText = minimum == minimum.rounded() ? String(Int(minimum)) : String(minimum)
            return t(
                "Параметр \(option): значение должно быть не меньше \(minimumText).",
                "Option \(option): value must be at least \(minimumText)."
            )
        case .exceedsMaximum(let option, let maximum):
            let maximumText = maximum == maximum.rounded() ? String(Int(maximum)) : String(maximum)
            return t(
                "Параметр \(option): значение должно быть не больше \(maximumText).",
                "Option \(option): value must be at most \(maximumText)."
            )
        }
    }
}
