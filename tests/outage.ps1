# Run only against your own dual-stack IPs in a controlled test.
[CmdletBinding()]
param(
 [Parameter(Mandatory)][ipaddress]$IPv4,
 [Parameter(Mandatory)][ipaddress]$IPv6,
 [ValidateRange(1,65535)][int]$Port=443,
 [ValidateRange(1,180)][int]$Samples=10
)
$ErrorActionPreference='Stop'
function Test-Probe([ipaddress]$Address){
  $client=[Net.Sockets.TcpClient]::new($Address.AddressFamily)
  try {
    $job=$client.ConnectAsync($Address,$Port)
    return ($job.Wait(1800) -and $client.Connected)
  } catch [System.AggregateException] {
    if($_.Exception.GetBaseException() -is [Net.Sockets.SocketException]){return $false}
    throw
  }finally{$client.Dispose()}
}
if($IPv4.AddressFamily -ne 'InterNetwork' -or $IPv6.AddressFamily -ne 'InterNetworkV6'){throw 'Provide one IPv4 and one IPv6 address'}
if(!(Test-Probe $IPv4) -or !(Test-Probe $IPv6)){throw 'Baseline failed. Use reachable endpoints with a working dual-stack tunnel.'}
$null=Read-Host 'Block WireGuard UDP on the test gateway, leave VPN enabled, wait for the outage, then press Enter'
$hits=0
for($i=0;$i -lt $Samples;$i++){
 foreach($addr in $IPv4,$IPv6){
   if(Test-Probe $addr){
     $hits++
     Write-Warning "TCP still reachable at $addr. Verify outage and inspect the physical interface capture."
   }
 }
 Start-Sleep -Seconds 1
}
if($hits){throw "Unexpected successful connections: $hits"}
Write-Output 'No TCP connection succeeded during this sample. Verify DNS and packet captures separately.'
