[CmdletBinding()]
param(
    [string]$SystemPrompt = 'You are a concise local AI assistant running on this Windows machine.',
    [string]$Once,
    [int]$MaxTokens = 512,
    [double]$Temperature = 0.2
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path $root 'src\Common.psm1') -Force
Import-Module (Join-Path $root 'src\Network.psm1') -Force
Import-Module (Join-Path $root 'src\Validation.psm1') -Force

$config = Read-Json -Path (Join-Path $root 'state\best-runtime-config.json')
if (-not $config) {
    throw "No installed local AI runtime was found. Run: powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$root\Install-Or-Update-LocalAI.ps1`" -Auto"
}

$port = [int]$config.Port
$serverStartedHere = $false
$proc = $null
try {
    try {
        Wait-LocalAIHealth -Port $port -TimeoutSec 3 | Out-Null
    } catch {
        Assert-PortAvailable -Port $port | Out-Null
        $proc = Start-LocalAIServerProcess -RuntimeConfig $config
        $serverStartedHere = $true
        Wait-LocalAIHealth -Port $port -TimeoutSec 180 -Process $proc | Out-Null
    }

    if ($Once) {
        $payload = @{
            model = 'local'
            messages = @(
                @{ role = 'system'; content = $SystemPrompt },
                @{ role = 'user'; content = $Once }
            )
            max_tokens = $MaxTokens
            temperature = $Temperature
            stream = $false
        } | ConvertTo-Json -Depth 12
        $response = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/v1/chat/completions" -f $port) -Method Post -Body $payload -ContentType 'application/json' -UseBasicParsing -TimeoutSec 300
        $text = [string]$response.choices[0].message.content
        if ([string]::IsNullOrWhiteSpace($text)) { throw 'Interactive one-shot test returned empty content.' }
        Write-Host $text
        return
    }

    Clear-Host
    Write-Host ("Local AI interactive mode ready: http://127.0.0.1:{0}/v1" -f $port)
    Write-Host 'Type /exit to quit.'
    $messages = New-Object System.Collections.ArrayList
    [void]$messages.Add(@{ role = 'system'; content = $SystemPrompt })

    while ($true) {
        $prompt = Read-Host 'you'
        if ($prompt -match '^\s*/(exit|quit)\s*$') { break }
        if ([string]::IsNullOrWhiteSpace($prompt)) { continue }
        [void]$messages.Add(@{ role = 'user'; content = $prompt })
        $payload = @{
            model = 'local'
            messages = @($messages)
            max_tokens = $MaxTokens
            temperature = $Temperature
            stream = $false
        } | ConvertTo-Json -Depth 12
        $response = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/v1/chat/completions" -f $port) -Method Post -Body $payload -ContentType 'application/json' -UseBasicParsing -TimeoutSec 300
        $text = [string]$response.choices[0].message.content
        if ([string]::IsNullOrWhiteSpace($text)) { $text = '[empty response]' }
        Write-Host ''
        Write-Host 'assistant'
        Write-Host $text
        Write-Host ''
        [void]$messages.Add(@{ role = 'assistant'; content = $text })
    }
} finally {
    if ($serverStartedHere -and $proc -and -not $proc.HasExited) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    }
}
