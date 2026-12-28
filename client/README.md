# Клиент HomeNet Bridge

Интерфейс и платформенная интеграция для Windows, Android и iOS. Параметры сборки и подключения описаны в [инструкции](../docs/INSTALL.md). Запускайте flutter pub get, flutter analyze и flutter test из этой папки. Для Windows используйте скрипт сборки из корня репозитория, чтобы рядом с Flutter-приложением был собран bridge-native.exe.

- lib/main.dart отвечает за представления и управление состоянием сеанса.
- lib/design.dart содержит тему, индикатор и графики.
- lib/bridge.dart проверяет профиль, выполняет сопряжение и связывает Flutter с платформой.
- native/windows, android/app/src/main/java и ios содержат реализации платформенных операций.
- test/interop_test.dart запускается в связке с тестовым сервером командой scripts/interop.ps1 из корня.
