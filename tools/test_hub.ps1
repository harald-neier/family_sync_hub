param([Parameter(Mandatory=$true)][string]$HubIp)
$ErrorActionPreference = 'Stop'
foreach ($endpoint in @('health','status')) {
    Invoke-RestMethod "http://${HubIp}:8765/api/v1/$endpoint" -TimeoutSec 5 | ConvertTo-Json
}
