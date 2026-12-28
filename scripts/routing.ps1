#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][string]$Uplink,[switch]$RoutedIPv6)
$ErrorActionPreference='Stop'
if($Uplink -eq 'HomeNet'){throw 'Choose the physical uplink'}
$home=Get-NetIPInterface -InterfaceAlias HomeNet -AddressFamily IPv4
$wan=Get-NetIPInterface -InterfaceAlias $Uplink -AddressFamily IPv4
$existing=@(Get-NetNat)
if($existing | Where-Object {$_.Name -ne 'HomeNetBridge' -or $_.InternalIPInterfaceAddressPrefix -ne '10.71.0.0/24'}){
 throw 'Existing NAT detected. Review WinNAT, Hyper-V and container networks before continuing.'
}
if($PSCmdlet.ShouldProcess("HomeNet and $Uplink",'Enable IPv4 forwarding and WinNAT')){
 foreach($nic in $home,$wan){Set-NetIPInterface -InterfaceIndex $nic.InterfaceIndex -AddressFamily IPv4 -Forwarding Enabled}
 if(!$existing.Count){New-NetNat -Name HomeNetBridge -InternalIPInterfaceAddressPrefix '10.71.0.0/24'}
}
if($RoutedIPv6 -and $PSCmdlet.ShouldProcess("HomeNet and $Uplink",'Enable forwarding of a delegated IPv6 prefix')){
 foreach($nic in $home,$wan){Set-NetIPInterface -InterfaceIndex $nic.InterfaceIndex -AddressFamily IPv6 -Forwarding Enabled}
}
