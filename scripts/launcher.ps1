param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference='Stop'
$compiler=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$source=Join-Path $PSScriptRoot '..\launcher\HomeNet.cs'
$setup=Join-Path $PSScriptRoot '..\launcher\Setup.cs'
& $compiler /reference:System.ServiceProcess.dll /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001 /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /out:"$Destination\HomeNet.exe" $source $setup
if($LASTEXITCODE){throw 'Unable to compile launcher'}
