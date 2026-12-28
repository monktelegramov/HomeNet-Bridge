param([string]$Destination = (Join-Path $PSScriptRoot '..\dist'))
$ErrorActionPreference='Stop'
Push-Location (Join-Path $PSScriptRoot '..')
try {
  $null=New-Item -ItemType Directory -Force -Path $Destination
  $dest=(Resolve-Path $Destination).Path
  & "$PSScriptRoot\launcher.ps1" -Destination $dest
  go test ./...
  if($LASTEXITCODE){throw 'Go tests failed'}
  go build -trimpath -o "$dest\home-server.exe" ./server
  if($LASTEXITCODE){throw 'Server build failed'}
  Push-Location client
  try {
    flutter pub get
    if($LASTEXITCODE){throw 'Package resolution failed'}
    flutter analyze --no-pub
    if($LASTEXITCODE){throw 'Flutter analysis failed'}
    flutter test --no-pub
    if($LASTEXITCODE){throw 'Flutter tests failed'}
    flutter build windows --release --no-pub
    if($LASTEXITCODE){throw 'Flutter build failed'}
    $null=New-Item -ItemType Directory -Force -Path "$dest\client"
    Copy-Item build\windows\x64\runner\Release\* "$dest\client" -Exclude native_assets.json -Recurse -Force
  }finally{Pop-Location}
  go build -trimpath -o "$dest\client\bridge-native.exe" ./client/native/windows
  if($LASTEXITCODE){throw 'Adapter build failed'}
  Copy-Item scripts\install.ps1,scripts\routing.ps1,LICENSE,README.md,README.ru.md,SECURITY.md,NOTICE.md -Destination $dest -Force
  Copy-Item CONTRIBUTING.md -Destination $dest -Force
  Copy-Item docs,protocol,relay,tests -Destination $dest -Recurse -Force
}finally{Pop-Location}
