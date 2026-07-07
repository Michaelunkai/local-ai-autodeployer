Set-StrictMode -Version 2.0

function Assert-PortAvailable {
    param([int]$Port = 8080, [switch]$SkipMutation)
    $listeners = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
    if (-not $listeners) { return $true }
    $projectRoot = Get-ProjectRoot
    foreach ($listener in $listeners) {
        $proc = Get-Process -Id $listener.OwningProcess -ErrorAction SilentlyContinue
        if ($proc -and $proc.Path -and $proc.Path.StartsWith($projectRoot, [StringComparison]::OrdinalIgnoreCase)) {
            if (-not $SkipMutation) { Stop-Process -Id $proc.Id -Force }
        } else {
            throw "Port $Port is already used by PID $($listener.OwningProcess). This project will not kill unrelated listeners."
        }
    }
    return $true
}

function Enable-LocalAIFirewallRule {
    param([int]$Port = 8080, [switch]$SkipMutation)
    $name = "LocalAI AutoDeployer TCP $Port"
    if ($SkipMutation) { return [pscustomobject]@{ RuleName = $name; Mutated = $false } }
    $existing = Get-NetFirewallRule -DisplayName $name -ErrorAction SilentlyContinue
    if ($existing) { Remove-NetFirewallRule -DisplayName $name }
    New-NetFirewallRule -DisplayName $name -Direction Inbound -Action Allow -Protocol TCP -LocalPort $Port -Profile Domain,Private,Public | Out-Null
    return [pscustomobject]@{ RuleName = $name; Mutated = $true; Port = $Port }
}

function Test-ExternalListener {
    param([int]$Port = 8080)
    $listeners = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
    return [bool]($listeners | Where-Object { $_.LocalAddress -eq '0.0.0.0' -or $_.LocalAddress -eq '::' })
}

Export-ModuleMember -Function *
