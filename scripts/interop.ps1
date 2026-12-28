$ErrorActionPreference='Stop'
$env:BRIDGE_INTEROP=Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $env:BRIDGE_INTEROP | Out-Null
try{
 $p=Start-Process -FilePath 'go' -ArgumentList 'test','-count=1','-run','TestPairing','./server' -PassThru -WindowStyle Hidden
 Push-Location client
 try{
 flutter test --no-pub test/interop_test.dart
 if($LASTEXITCODE){throw 'Dart interoperability test failed'}
 }finally{Pop-Location}
 $p.WaitForExit()
 if($p.ExitCode){throw 'Go interoperability test failed'}
}finally{
 $q=Join-Path $env:BRIDGE_INTEROP 'pair.json'
 if(Test-Path $q){Remove-Item -LiteralPath $q}
 Remove-Item -LiteralPath $env:BRIDGE_INTEROP
 Remove-Item Env:BRIDGE_INTEROP
}
