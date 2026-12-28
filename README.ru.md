<p align="center"><img src="docs/bridge.svg" width="100%" alt="HomeNet Bridge — доступ к домашней сети через WireGuard"></p>

<p align="center">
  <strong><a href="https://github.com/monktelegramov/HomeNet-Bridge/releases/download/v0.1.0-alpha.1/HomeNet-Bridge-windows-x64.zip">Скачать для Windows x64</a></strong> ·
  <a href="https://github.com/monktelegramov/HomeNet-Bridge/releases/download/v0.1.0-alpha.1/SHA256SUMS.txt">Проверить SHA-256</a> ·
  <a href="https://github.com/monktelegramov/HomeNet-Bridge/releases/tag/v0.1.0-alpha.1">Что в релизе</a> ·
  <a href="README.md">English</a>
</p>

**HomeNet Bridge** помогает подключиться к домашней сети в поездке. Оставьте сервер на домашнем ПК и добавьте ноутбук по одноразовому приглашению. Можно направить через дом весь трафик или только запросы к выбранным подсетям. Облачная учётная запись HomeNet не нужна.

> [!IMPORTANT]
> **Альфа-версия для тестовой сети.** Архив содержит клиент, сервер и скрипты установки. Программы без цифровой подписи. Проверены запуск Windows-клиента, сопряжение на локальном адресе и хранение ключей через DPAPI. Полный VPN-сеанс на двух компьютерах, восстановление и отсутствие утечек DNS и IPv6 ещё требуют проверки.

<p align="center">
  <img src="docs/dashboard.png" width="71%" alt="Главная панель до сопряжения">
  <img src="docs/welcome.png" width="24.7%" alt="Приветственный экран в мобильной компоновке">
</p>

## Возможности

- Приглашение действует пять минут и срабатывает один раз. Приватный ключ устройства остаётся на нём.
- Список устройств и отзыв доступа доступны на домашнем ПК. API управления принимает только локальные запросы.
- Клиент показывает последнее рукопожатие, скорость и объём передачи. Внешний IP проверяется по запросу.
- Если оператор использует CGNAT, можно настроить собственный [ретранслятор frp](relay/README.md).

Готовая сборка доступна для Windows x64. В репозитории есть исходники Android и iOS. На физических телефонах приложения пока не проверены.

## Быстрый старт на Windows

Нужны два отдельных компьютера x64, Windows 10/11 с PowerShell, правами администратора, официальным [WireGuard](https://www.wireguard.com/install/) и [Visual C++ Redistributable x64](https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist). На шлюзе нужны модуль NetNat и свободная подсеть 10.71.0.0/24. Учитывайте конфликты с Hyper-V и контейнерами. На тестовой сети используйте профиль Private. Выберите доступное клиенту DNS-имя или IP сервера.

Распакуйте архив Windows или выполните из корня исходников в PowerShell 7 с Go 1.27.5, Flutter 3.50.4, Visual Studio 2022 Desktop development with C++, CMake и Windows SDK.

```powershell
.\scripts\build.ps1
Set-Location dist
```

Команды ниже выполняются из распакованной папки или dist в **64-битном PowerShell администратора**. Сначала прочитайте [инструкцию и откат](docs/INSTALL.md). Замените адрес и имя физического интерфейса своими значениями.

```powershell
.\install.ps1 -Role Server -Endpoint vpn.example.org -Name 'Дом'
Get-NetAdapter
.\routing.ps1 -Uplink 'Ethernet' -WhatIf
.\routing.ps1 -Uplink 'Ethernet'
$server = "$env:ProgramFiles\HomeNetBridgeServer\home-server.exe"
& $server devices
& $server invite
```

На роутере перенаправьте UDP 51820 и TCP 51821 на сервер или используйте [режим ретранслятора](relay/README.md). Порт 51822 всегда оставляйте локальным. Приглашение действительно 5 минут и содержит секрет. На втором компьютере выполните следующие команды.

```powershell
.\install.ps1 -Role Client
Start-Process "$env:ProgramFiles\HomeNetBridgeClient\homenet_bridge.exe" -Verb RunAs
```

Выберите «Добавить сервер», вставьте одну строку JSON из вывода invite, укажите имя и нажмите «Сопрячь устройство». В мобильном клиенте предусмотрено сканирование QR из invite.png. Нажмите Connect, дождитесь рукопожатия и выполните [сетевые проверки](docs/TESTING.md). Для отключения нажмите Disconnect. Выход из приложения Windows сам по себе не останавливает системную службу туннеля.

## Документация

- [Установка, обновление и отзыв](docs/INSTALL.md)
- [Архитектура и ограничения](docs/ARCHITECTURE.md) и [формат сообщений](protocol/README.md)
- [Проверки, известные границы и воспроизведение](docs/TESTING.md)
- [Безопасность](SECURITY.md), [участие](CONTRIBUTING.md), [лицензия MIT](LICENSE) и [зависимости](NOTICE.md)
