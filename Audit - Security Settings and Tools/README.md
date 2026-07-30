# Audit - Security Settings and Tools

This folder contains NinjaOne scripts for auditing various security settings, information and installed security software. I used these reported data fields to build audit dashboards for compliance reporting metrics. Similar to https://github.com/distorted-fields/ninjaone-reporting


## Included Scripts

Both scripts were written to run from NinjaOne without any parameters. There are numerous places where NinjaOne custom fields are referenced so this data can be stored on the device record. Either create the following custom fields in NinjaOne, comment the lines out, or replace with your own variables. 


In no particular order you'll find the following variables:

### Both Scripts
- firewallStatus - Line 38 (macOS) - Line 130 (Windows)
- uacStatus - Line 47 (macOS) - Line 133 (Windows)
- idleLockoutStatus - Line 106 (macOS) - Line 131 (Windows)
- idleLockoutTime - Line 107 (macOS) - Line 132 (Windows)
- cyberCNSInstalled - Line 216 (macOS) - Line 177/179 (Windows)
- crowdstrikeFalconInstalled - Line 255 (macOS) - Line 145/150 (Windows)
- falconSensorStatus - Line 257 (macOS) - Line 179 (Windows)
- dnsFilterInstalled - Line 269 (macOS) - Line 227/229 (Windows)
- malwarebytesInstalled - Line 281 (macOS) - Line 207/209 (Windows)
- sentineloneInstalled - Line 293 (macOS) - Line 217/219 (Windows)
- sophosInstalled - Line 305 (macOS) - Line 237/239 (Windows)
- todylStatus - Line 317 (macOS) - Line 197/199 (Windows)
- todylArchSupport - Line 327 (macOS) - Line 187/189 (Windows)
- todylInstalled - Line 333 (macOS) - Line ## (Windows)
- uptime - Line 443 (macOS) - Line 271 (Windows)
- lastAuditDatetime - Line 468 (macOS) - Line 280 (Windows)

### macOS Only
- encryptionStatus - Line 116 (macOS)
- sipStatus - Line 125 (macOS) 
- findMyMacStatus - Line 147 (macOS)
- icloudAccount - Line 166 (macOS)
- localUsers - Line 184 (macOS)
- passwordAge - Line 194 (macOS)
- newPasswordRequiredDate - Line 198 (macOS)
- falconAgentVersion - Line 256 (macOS)
- installedMdmProfiles - Line 351 (macOS)
- mdmServer - Line 376 (macOS)
- mdmAdeStatus - Line 377 (macOS)
- mdmUrl - Line 378 (macOS)
- reportedDdmTargetVersion - Line 399 (macOS)
- sumacLastErrorTimestamp - Line 422 (macOS)
- sumacLastErrorCode - Line 432 (macOS)
- wakeOnNetworkStatus - Line 461 (macOS)
- lastContact - Line 470 (macOS)

### Windows Only
- passwordComplexity - Line 129
- usbStatus - Line 134
- crowdstrikeWindowsSensorVersion - Line 148
- assignedUserFullName - Line 258
- assignedUserEmail - Line 259