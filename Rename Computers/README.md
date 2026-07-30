# Rename Computers

This folder contains NinjaOne scripts for renaming devices based on a org level custom field called `machineNamingConvention`

Accepts the following variables in the naming convention

- `$SERIAL` - pulls from the device
- `$MODEL` - pulls from the device
- `$USERNAME` - pulls from the device
- `$PLATFORM` - pulls from the device as `M` or `W` depending on platform
- `$FULLNAME` - pulls from NinjaOne device custom field called assignedUserFullName
- `$FIRST` - pulls from NinjaOne device custom field called assignedUserFullName
- `$LAST` - pulls from NinjaOne device custom field called assignedUserFullName

### Example

```$PLATFORM-HoustonOffice-$USERNAME```

macOS = `M-HoustonOffice-jdoe`

Windows = `W-HoustonOffice-jdoe`