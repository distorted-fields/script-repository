# NinjaOne Script Variable: $requireEncryption ("Enable" or "Disable")
# or create your own variable for requireEncryption
# =============================================================
Write-Output "requireEncryption: $env:requireEncryption"

# Map parameter value to DWORD (1 = Enable restriction, 0 = Allow write access)
# =============================================================
if ($env:requireEncryption -eq "Enable") {
    $value = 1
    $statusText = "ENABLED (BitLocker encryption required for write access)"
} elseif ($env:requireEncryption -eq "Disable") {
    $value = 0
    $statusText = "DISABLED (Unencrypted USB write access allowed)"
} else {
    Write-Error "Invalid value received for requireEncryption: '$env:requireEncryption'. Expected 'Enable' or 'Disable'."
    exit 1
}

# Define the target registry paths
# =============================================================
$Paths = @(
    "HKLM:\SOFTWARE\Policies\Microsoft\FVE",
    "HKLM:\SYSTEM\CurrentControlSet\Policies\Microsoft\FVE"
)

# Apply settings to both registry keys
# =============================================================
foreach ($path in $Paths) {
    If (-not (Test-Path $path)) { 
        New-Item -Path $path -Force | Out-Null 
    }
    Set-ItemProperty -Path $path -Name "RDVDenyWriteAccess" -Value $value -Type DWord -Force
}
Write-Output "Successfully updated BitLocker USB policy to: $statusText"

# Force Group Policy refresh so changes take effect
# =============================================================
Invoke-Expression -Command "gpupdate /force"
Write-Output "Group Policy refresh executed."