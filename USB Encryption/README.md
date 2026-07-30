# USB Encryption Enforcement

This package contains NinjaOne scripts for enforcing encrypted removable USB storage on Windows and macOS devices. 


## Included Scripts

| Platform | Script | Purpose |
| --- | --- | --- |
| Windows | `windows-usb-encryption.ps1` | Enables or disables the BitLocker removable drive write restriction. |
| macOS | `macos-usb-encryption.sh` | Enables or disables a local USB encryption enforcement workflow using `launchctl`, `diskutil`, and swiftDialog. |

Both scripts expect a NinjaOne script variable named `requireEncryption`.

Accepted values:

```text
Enable
Disable
```

## User Experience

### Windows

When `requireEncryption` is set to `Enable`, the script updates the local BitLocker policy for removable drives and runs a Group Policy refresh.

After the policy is applied:

1. The user can insert a removable USB drive as usual.
2. If the drive is not BitLocker encrypted, Windows blocks write access.
3. The user must encrypt the removable drive with BitLocker before it can be used for write operations.
4. Already encrypted removable drives should continue to allow normal write access.

When `requireEncryption` is set to `Disable`, the script changes the policy so unencrypted removable USB drives are allowed write access again.


### macOS

When `requireEncryption` is set to `Enable`, the script installs:

- `/usr/local/weylandcorp/check_usb_for_encryption.sh`
- `/Library/LaunchDaemons/com.weylandcorp.forceUsbEncryption.plist`

The LaunchDaemon watches `/Volumes` and runs when external volumes are mounted.

When a user inserts an unencrypted external drive:

1. The drive mounts under `/Volumes`.
2. The local check script inspects the volume encryption status with `diskutil`.
3. If the drive is not encrypted, the user sees a swiftDialog prompt titled `Data Security | Unencrypted USB`.
4. The dialog warns that the drive must be erased and encrypted to be used.
5. The user can choose:
   - `Encrypt & Erase`: enter a required encryption password, erase the drive, format it as APFS, encrypt it, and eject it.
   - `Eject Drive`: eject the unencrypted drive without formatting it.
6. If the user closes the dialog or does not complete the encryption flow, the drive is ejected.

Important user-facing note:

> On macOS, choosing `Encrypt & Erase` reformats the drive and erases all existing data on that drive.

When `requireEncryption` is set to `Disable`, the LaunchDaemon is unloaded and the installed enforcement files are removed.


### Disable Enforcement

1. Run the same platform-specific script.
2. Set the script variable:
   - Name: `requireEncryption`
   - Value: `Disable`
3. Run the script as an elevated/root context.
4. Confirm the output shows the policy or local enforcement was removed.

### Windows Manual Removal

Run PowerShell as Administrator.

To disable enforcement by setting the policy value to `0`:

```powershell
$paths = @(
    "HKLM:\SOFTWARE\Policies\Microsoft\FVE",
    "HKLM:\SYSTEM\CurrentControlSet\Policies\Microsoft\FVE"
)

foreach ($path in $paths) {
    if (Test-Path $path) {
        Set-ItemProperty -Path $path -Name "RDVDenyWriteAccess" -Value 0 -Type DWord -Force
    }
}

gpupdate /force
```

To fully remove the policy value instead:

```powershell
$paths = @(
    "HKLM:\SOFTWARE\Policies\Microsoft\FVE",
    "HKLM:\SYSTEM\CurrentControlSet\Policies\Microsoft\FVE"
)

foreach ($path in $paths) {
    if (Test-Path $path) {
        Remove-ItemProperty -Path $path -Name "RDVDenyWriteAccess" -ErrorAction SilentlyContinue
    }
}

gpupdate /force
```

### macOS Manual Removal

Run Terminal with an administrator account.

```bash
sudo launchctl bootout system /Library/LaunchDaemons/com.weylandcorp.forceUsbEncryption.plist 2>/dev/null
sudo rm -f /Library/LaunchDaemons/com.weylandcorp.forceUsbEncryption.plist
sudo rm -f /usr/local/weylandcorp/check_usb_for_encryption.sh
sudo rmdir /usr/local/weylandcorp 2>/dev/null
```

After removal, insert a test USB drive and confirm the encryption prompt no longer appears.

## Rollout Checklist

- Confirm the target devices have been backed up or users have been warned before macOS enforcement is enabled.
- Confirm swiftDialog is installed at `/usr/local/bin/dialog` on macOS devices.
- Pilot with a small device group before broad deployment.
- Test both encrypted and unencrypted USB drives.
- Save Windows and macOS screen recordings in the placeholders above.
- Document the NinjaOne policy, group, or automation that deploys the scripts.
