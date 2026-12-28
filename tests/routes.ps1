# Run in a test network with a full tunnel. No traffic is sent.
param([string]$Tunnel='HomeNetClient',[string]$Dns='1.1.1.1')
$ErrorActionPreference='Stop'
foreach($dest in '1.1.1.1','2606:4700:4700::1111',$Dns){
  $routes=@(Find-NetRoute -RemoteIPAddress $dest | Where-Object {$_.PSObject.Properties.Name -contains 'DestinationPrefix'})
  if(!$routes.Count -or ($routes|Where-Object {$_.InterfaceAlias -ne $Tunnel})){throw "Route outside VPN or missing: $dest"}
}
$servers=(Get-DnsClientServerAddress -InterfaceAlias $Tunnel -AddressFamily IPv4).ServerAddresses
if($servers -notcontains $Dns){throw 'Unexpected DNS settings'}
Write-Output 'Selected IPv4, IPv6 and DNS routes point at the tunnel. Verify actual traffic with packet capture.'
