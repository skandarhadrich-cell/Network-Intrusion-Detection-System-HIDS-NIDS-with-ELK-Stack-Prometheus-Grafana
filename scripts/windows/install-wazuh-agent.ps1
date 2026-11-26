#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Install the Wazuh agent on the FLARE-VM victim and enrol it into the
    "windows" group of the lab manager.

.DESCRIPTION
    Run inside the FLARE-VM (RDP / VirtualBox console / WinRM), as Administrator.
    The version is pinned to 4.13.0 to match the manager — a newer agent is
    rejected by an older manager ("Agent version must be lower or equal to
    manager's version").

    Nothing else on the VM is changed: no firewall rules are disabled, no
    network adapter is touched.

.PARAMETER Manager
    Wazuh manager address (Kali VMnet8 address).

.EXAMPLE
    .\install-wazuh-agent.ps1
    .\install-wazuh-agent.ps1 -Manager 192.168.29.129 -AgentName FLARE-VM
#>
param(
    [string]$Manager   = "192.168.29.129",
    [string]$AgentName = "FLARE-VM",
    [string]$Group     = "windows",
    [string]$MsiUrl    = "https://packages.wazuh.com/4.x/windows/wazuh-agent-4.13.0-1.msi"
)

$ErrorActionPreference = "Stop"
$msi = Join-Path $env:TEMP "wazuh-agent-4.13.0-1.msi"

Write-Host "==> Downloading Wazuh agent 4.13.0"
Invoke-WebRequest -Uri $MsiUrl -OutFile $msi -UseBasicParsing

Write-Host "==> Installing (manager $Manager, group $Group)"
$args = @(
    "/i", "`"$msi`"", "/qn",
    "WAZUH_MANAGER=$Manager",
    "WAZUH_REGISTRATION_SERVER=$Manager",
    "WAZUH_AGENT_NAME=$AgentName",
    "WAZUH_AGENT_GROUP=$Group"
)
$p = Start-Process msiexec.exe -ArgumentList $args -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "msiexec failed with exit code $($p.ExitCode)" }

Write-Host "==> Starting the agent service"
Start-Service -Name WazuhSvc
Set-Service  -Name WazuhSvc -StartupType Automatic

Start-Sleep -Seconds 10
$svc = Get-Service WazuhSvc
Write-Host "Service: $($svc.Status)"

Write-Host "==> Last agent log lines"
Get-Content "C:\Program Files (x86)\ossec-agent\ossec.log" -Tail 15

Write-Host ""
Write-Host "==> Sysmon check"
$sysmon = Get-Service -Name Sysmon64 -ErrorAction SilentlyContinue
if ($sysmon) {
    Write-Host "Sysmon64: $($sysmon.Status)"
} else {
    Write-Warning "Sysmon64 is not installed. Sysmon events will not exist; the Security/PowerShell channels still work."
}

Write-Host ""
Write-Host "==> Test folder for the FIM scenario"
$lab = "C:\Users\Public\labtest"
if (-not (Test-Path $lab)) { New-Item -ItemType Directory -Path $lab | Out-Null }
Write-Host "Ready: $lab"
Write-Host ""
Write-Host "Verify on Kali:"
Write-Host "  sudo docker exec hids-nids-lab-wazuh.manager-1 /var/ossec/bin/agent_control -l"
