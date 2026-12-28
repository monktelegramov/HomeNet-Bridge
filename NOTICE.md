# Third-party notices

The MIT license covers the original HomeNet Bridge code. Dependencies retain their own licenses. WireGuard is a registered trademark of Jason A. Donenfeld. This is an independent project. The official WireGuard Windows client and frp are installed separately.

- Windows Go programs include the code listed in [Go licenses](docs/GO-LICENSES.txt). See go.mod and go.sum for module revisions and hashes.
- Flutter and Dart notices are available under About → Licenses and in the packaged Flutter NOTICES.Z file. Dart package versions are in client/pubspec.lock.
- Android links the [WireGuard tunnel library](https://github.com/WireGuard/wireguard-android/tree/master/tunnel). iOS links [WireGuardKit](https://github.com/WireGuard/wireguard-apple). See [native notices](docs/NATIVE-LICENSES.txt).
- The Windows executable needs Microsoft Visual C++ runtime libraries, installed separately.

Review the final linked dependency list and redistributable notices again before shipping a signed release.
