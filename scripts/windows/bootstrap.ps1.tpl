#Requires -RunAsAdministrator
<#
  bootstrap.ps1 — one-shot setup for the FLARE-VM victim (Phase 3).

  Rendered from bootstrap.ps1.tpl by scripts/windows/serve-bootstrap.sh:
  the __WIN_ADMIN_PASSWORD__ placeholder is replaced with the value from .env.
  Never commit the rendered file.

  What it does (and nothing else):
    1. creates/refreshes a dedicated local admin "labadmin" for WinRM,
    2. allows full admin tokens over the network (LocalAccountTokenFilterPolicy),
    3. ensures WinRM is running,
    4. installs the Wazuh agent 4.13.0 pinned to the manager, group "windows",
    5. creates C:\Users\Public\labtest for the FIM scenario,
    6. reports Sysmon status.

  It does NOT touch adapters, routes, DNS, the firewall profile or existing users.
#>
$ErrorActionPreference = "Stop"

$Manager   = "192.168.29.129"
$AgentName = "FLARE-VM"
$Group     = "windows"
$AdminUser = "labadmin"
$AdminPass = "__WIN_ADMIN_PASSWORD__"
$MsiUrl    = "https://packages.wazuh.com/4.x/windows/wazuh-agent-4.13.0-1.msi"

function Say($m) { Write-Host "[bootstrap] $m" }

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "This must run in an elevated PowerShell (Run as Administrator)."
}

Say "host: $env:COMPUTERNAME  user: $env:USERNAME"

# 1. dedicated management account (existing accounts untouched)
$secure = ConvertTo-SecureString $AdminPass -AsPlainText -Force
if (Get-LocalUser -Name $AdminUser -ErrorAction SilentlyContinue) {
    Set-LocalUser -Name $AdminUser -Password $secure
    Say "password refreshed for existing account $AdminUser"
} else {
    New-LocalUser -Name $AdminUser -Password $secure -PasswordNeverExpires -AccountNeverExpires -Description "Wazuh lab management" | Out-Null
    Say "created local account $AdminUser"
}
Enable-LocalUser -Name $AdminUser -ErrorAction SilentlyContinue
$admins = Get-LocalGroupMember -Group "Administrators" | Select-Object -ExpandProperty Name
if (-not ($admins -match "\\$AdminUser$")) {
    Add-LocalGroupMember -Group "Administrators" -Member $AdminUser
    Say "added $AdminUser to Administrators"
}

# 2. full token over the network for local admins (needed by WinRM tooling)
New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" `
    -Name LocalAccountTokenFilterPolicy -Value 1 -PropertyType DWord -Force | Out-Null
Say "LocalAccountTokenFilterPolicy=1"

# 3. WinRM
Enable-PSRemoting -Force -SkipNetworkProfileCheck | Out-Null
Set-Service WinRM -StartupType Automatic
Start-Service WinRM
Say "WinRM: $((Get-Service WinRM).Status)"

# 4. Wazuh agent, pinned to the manager's version
$msi = Join-Path $env:TEMP "wazuh-agent-4.13.0-1.msi"
if (-not (Test-Path $msi)) {
    Say "downloading Wazuh agent 4.13.0"
    Invoke-WebRequest -Uri $MsiUrl -OutFile $msi -UseBasicParsing
}
Say "installing agent (manager $Manager, group $Group)"
$msiArgs = @(
    "/i", "`"$msi`"", "/qn",
    "WAZUH_MANAGER=$Manager",
    "WAZUH_REGISTRATION_SERVER=$Manager",
    "WAZUH_AGENT_NAME=$AgentName",
    "WAZUH_AGENT_GROUP=$Group"
)
$p = Start-Process msiexec.exe -ArgumentList $msiArgs -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "msiexec exit code $($p.ExitCode)" }

Set-Service -Name WazuhSvc -StartupType Automatic
Start-Service -Name WazuhSvc
Start-Sleep -Seconds 8
Say "WazuhSvc: $((Get-Service WazuhSvc).Status)"

# 5. FIM test folder
$lab = "C:\Users\Public\labtest"
if (-not (Test-Path $lab)) { New-Item -ItemType Directory -Path $lab | Out-Null }
Say "ready: $lab"

# 6. Sysmon
$sysmon = Get-Service -Name Sysmon64 -ErrorAction SilentlyContinue
if ($sysmon) { Say "Sysmon64: $($sysmon.Status)" }
else { Say "WARNING: Sysmon64 not installed — Sysmon rules will stay idle" }

Say "done"
