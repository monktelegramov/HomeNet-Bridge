# План разработки HomeNet Bridge

Исходная среда — Windows x64, Visual Studio 2022, Git. В пустой рабочей папке SDK Go и Flutter устанавливаются отдельно от исходного дерева. Для Android нужны SDK и JDK 17+, для iOS нужен Mac. Для системных испытаний нужны изолированный Windows-хост с правами администратора, второй узел и мобильные устройства.

| Этап | Результат и зависимости | Проверка |
|---|---|---|
| 1 | Инвентаризация, Go, Flutter stable, Git | версии, SHA256 Go, чистое дерево |
| 2 | go.mod, protocol/, docs/, client/ с тремя платформами | разрешение модулей и пакетов |
| 3 | client/lib, Material 3, mobile_scanner, SQLite | flutter analyze, widget, узкий и широкий экран, PNG |
| 4 | server/, SQLite, локальный HTTP и CLI, Windows SCM | Go tests, проверка авторизации |
| 5 | server/ и Windows WireGuard tunnel service, DPAPI, wgctrl | сборка и тест правил маршрутизации, отдельный стенд NAT |
| 6 | coordinator/, QR, HTTPS с привязкой к сертификату, атомарные приглашения | replay, TTL, лимит, отзыв, параллельность |
| 7 | client/android, GoBackend и VpnService | сборка Android и согласие VPN на устройстве |
| 8 | client/windows, утилита Go для DPAPI и WireGuard | сборка, ручное испытание на втором Windows |
| 9 | client/ios, WireGuardKit, Packet Tunnel | Xcode, provisioning и физическое устройство |
| 10 | relay/, frp TCP и UDP через исходящее соединение | проверка TOML и стенд за CGNAT |
| 11 | tests/, тесты протокола и сценарии сети | сборки, негативные тесты, замеры, DNS, IPv6 и смена сети |
| 12 | README, SECURITY, LICENSE, CONTRIBUTING, .github/workflows | чистота репозитория, артефакты и проверка доступа GitHub |

Автоматические проверки выполняются по мере реализации. Недоступные системные испытания фиксируются отдельно и блокируют стабильный релиз. Не устанавливать службу и не менять сетевые настройки на машине разработки в ходе тестов.
