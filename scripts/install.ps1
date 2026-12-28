#Requires -RunAsAdministrator
[CmdletBinding()]
param(
 [Parameter(Mandatory)][ValidateSet('Server','Client')][string]$Role,
 [string]$Endpoint,
 [string]$Name='HomeNet',
 [string]$Dns='1.1.1.1',
 [ValidateRange(1,253)][int]$Limit=10,
 [string]$IPv6='fd71:71:71::/64',
 [ValidatePattern('^[\p{L}\d][\p{L}\d _().-]{0,100}$')][string]$PhoneAdapter,
 [switch]$Relay,
 [switch]$Update
)
$ErrorActionPreference='Stop'
if(-not [Environment]::Is64BitProcess){throw 'Use 64-bit PowerShell'}
if($PhoneAdapter){
 if($Role -ne 'Server' -or $Relay -or $Update){throw 'PhoneAdapter is for a new direct server only'}
 $adapter=Get-NetAdapter -Name $PhoneAdapter -ErrorAction Stop
 if(!$adapter.HardwareInterface -or $adapter.Status -ne 'Up'){throw 'Choose the active physical Ethernet or Wi-Fi adapter'}
}
$wg=Join-Path $env:ProgramFiles 'WireGuard\wireguard.exe'
if(!(Test-Path -LiteralPath $wg)){throw 'Install official WireGuard for Windows first'}
if((Get-AuthenticodeSignature $wg).Status -ne 'Valid'){throw 'Invalid WireGuard signature'}
function Set-PrivateDirectory([string]$Folder){
  $item=Get-Item -LiteralPath $Folder
  if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Unexpected link'}
  $acl=New-Object System.Security.AccessControl.DirectorySecurity
  $acl.SetAccessRuleProtection($true,$false)
  foreach($sid in 'S-1-5-18','S-1-5-32-544'){
    $identity=New-Object System.Security.Principal.SecurityIdentifier($sid)
    $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
  }
  Set-Acl -LiteralPath $Folder -AclObject $acl
}
$dir=Join-Path $env:ProgramFiles "HomeNetBridge$Role"
if($Update -and !(Test-Path $dir)){throw 'Existing installation required'}
if(!$Update){
 if(Test-Path $dir){throw 'Folder already exists. Review it before using -Update.'}
 $tunnel=if($Role -eq 'Server'){'HomeNet'}else{'HomeNetClient'}
 if(Get-Service -Name ('WireGuardTunnel$'+$tunnel) -ErrorAction SilentlyContinue){throw 'WireGuard tunnel name in use'}
 if($Role -eq 'Server' -and (!$Endpoint -or $Endpoint -notmatch '^[a-zA-Z0-9.:-]{1,253}$')){throw 'Specify -Endpoint as a hostname or IP'}
 $null=New-Item -ItemType Directory -Path $dir
}
if((Get-Item $dir).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Unexpected installation link'}
if($Role -eq 'Client'){
  if(!$Update){$null=New-Item -ItemType Directory -Path "$dir\vault"}
  Set-PrivateDirectory "$dir\vault"
  Copy-Item "$PSScriptRoot\client\*" -Destination $dir -Recurse -Force
  Write-Output "Run as administrator: $dir\homenet_bridge.exe"
  return
}
Set-PrivateDirectory $dir
$bin="$dir\home-server.exe"
if($Update){Stop-Service HomeNetBridge}
Copy-Item "$PSScriptRoot\home-server.exe" -Destination $bin -Force
if(!$Update){
 $bind=if($Relay -or $PhoneAdapter){'127.0.0.1'}else{'0.0.0.0'}
 $config=@{Host=$Endpoint;Name=$Name;DNS=$Dns;IPv6=$IPv6;Bind=$bind;Port=51821;UDP=51820;Limit=$Limit}|ConvertTo-Json
 [IO.File]::WriteAllText("$dir\config.json",$config,[Text.UTF8Encoding]::new($false))
 $null=New-Service -Name HomeNetBridge -BinaryPathName ('"'+$bin+'" service') -DisplayName 'HomeNet Bridge' -StartupType Automatic
 sc.exe failure HomeNetBridge reset= 86400 actions= restart/10000/restart/30000/restart/60000
 sc.exe failureflag HomeNetBridge 0
 if($PhoneAdapter){
   $null=New-NetFirewallRule -DisplayName 'HomeNet Bridge 51820' -Group 'HomeNet Bridge' -Direction Inbound -Action Allow -Protocol UDP -LocalPort 51820 -RemoteAddress LocalSubnet -Profile Any -InterfaceAlias $PhoneAdapter
 }elseif(!$Relay){
   foreach($entry in @(@('UDP',51820),@('TCP',51821))){
     $null=New-NetFirewallRule -DisplayName "HomeNet Bridge $($entry[1])" -Group 'HomeNet Bridge' -Direction Inbound -Action Allow -Protocol $entry[0] -LocalPort $entry[1] -Profile Private
   }
 }
}
Start-Service HomeNetBridge
for($i=0;$i -lt 35;$i++){
 Start-Sleep -Seconds 1
 if((Get-Service HomeNetBridge).Status -ne 'Running'){break}
 if(Test-Path "$dir\admin.token"){
   & $bin devices 2>$null
   if($LASTEXITCODE -eq 0){return}
 }
}
throw "Server not ready. Inspect $dir\failure.log and WireGuard logs."
