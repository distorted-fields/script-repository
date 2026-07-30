$computerNameValue = Ninja-Property-Get machineNamingConvention

if ($computerNameValue) {
 
    # Check for domain
    if (-not (Get-CimInstance -Class Win32_ComputerSystem).PartOfDomain) {
 
    # Username Check
    if (($computerNameValue -like "*`$First*") -or ($computerNameValue -like "*`$Last*")) {
        $FullNameValue = Ninja-Property-Get assignedUserFullName
        Write-Host "Full Name: $FullNameValue"
        if ($FullNameValue) {
          $NameParts = $FullNameValue -split ' '
          $FullName = $FullNameValue -replace ' ', '' -replace "'", ''
          $FirstName = $NameParts[0] -replace "'", ''
          $LastName = $NameParts[1] -replace "'", ''
        } else {
          Write-Host "Name not set in Ninja"
          return
        }

    } else {
      Write-Host "'$computerNameValue' does not contain a username."
    }
    
    # Last Logged in User
    $lastLoggedUser = Get-CimInstance -ClassName Win32_ComputerSystem | Select-Object -ExpandProperty UserName
    Write-Host $lastLoggedUser
    if ($lastLoggedUser) {
        # Remove domain prefix (e.g., "AzureAD\Jake" becomes "Jake")
        $lastLoggedUserClean = $lastLoggedUser -replace '.*\\', ''
        $lastLoggedUserClean = $lastLoggedUserClean -replace ' ', ''
        Write-Host "Last logged-in user: $lastLoggedUser -> $lastLoggedUserClean"
    } else {
        $lastLoggedUserClean = ""
    }

    # Computer Info
    $oldName = (Get-ComputerInfo).CsDNSHostName
    $Serial = (Get-CimInstance -Class Win32_BIOS).SerialNumber
    $Model = (Get-CimInstance -Class Win32_ComputerSystem).Model

    Write-Host "Old Name: $oldName"
  
    # Replace values with variables
    $newName = $computerNameValue -replace '\$Serial', $Serial `
                                  -replace '\$Model', $Model `
                                  -replace '\$FullName', $FullName `
                                  -replace '\$First', $FirstName `
                                  -replace '\$Last', $LastName `
                                  -replace '\$USERNAME', $lastLoggedUserClean `
                                  -replace '\$PLATFORM', 'W'
  
    # Replace periods with hyphens (periods are not valid in Windows computer names)
    $newName = $newName -replace '\.', '-'
  
    # Remove any remaining invalid characters (only alphanumeric and hyphens are allowed)
    $newName = $newName -replace "[^a-zA-Z0-9-]", ''
  
    # Validate computer name is not empty
    if ([string]::IsNullOrWhiteSpace($newName)) {
        Write-Host "ERROR: Computed computer name is empty after processing."
        Write-Host "Original value: $computerNameValue"
        return
    }
  
    # Ensure name doesn't start or end with a hyphen
    $newName = $newName.Trim('-')
  
    # Validate computer name length (Windows NetBIOS limit is 15 characters)
    if ($newName.Length -gt 15) {
        Write-Host "WARNING: Computer name '$newName' is too long ($($newName.Length) characters). Windows limit is 15 characters."
        $newName = $newName.Substring(0, 15)
        # Re-trim in case truncation created trailing hyphen
        $newName = $newName.TrimEnd('-')
        Write-Host "Truncated to: $newName"
    }
  
    # Additional validation
    if ($newName.Length -eq 0) {
        Write-Host "ERROR: Computer name is empty after validation."
        return
    }
  
    # Windows computer names cannot be all numeric
    if ($newName -match '^[0-9-]+$') {
        Write-Host "ERROR: Computer name '$newName' cannot be all numeric."
        return
    }
  
    Write-Host "Old Name: $oldName"
    Write-Host "New Name: $newName (Length: $($newName.Length))"
    
    if ($newName -ne $oldName) {
      # Check for pending computer rename
      $pendingRename = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName" -Name "ComputerName" -ErrorAction SilentlyContinue
      $activeRename = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName" -Name "ComputerName" -ErrorAction SilentlyContinue
      
      if ($pendingRename.ComputerName -ne $activeRename.ComputerName) {
        Write-Host "WARNING: There is already a pending computer rename. Current: $($activeRename.ComputerName), Pending: $($pendingRename.ComputerName)"
        Write-Host "Please restart the computer to complete the pending rename before attempting a new rename."
        return
      }
      
      # Rename Computer
      try {
        Rename-Computer -NewName $newName -Force -ErrorAction Stop
        Write-Host "Successfully renamed computer to '$newName'. A restart is required for changes to take effect."
      } catch {
        Write-Host "ERROR: Failed to rename computer."
        Write-Host "Error Message: $($_.Exception.Message)"
        Write-Host "Old Name: $oldName"
        Write-Host "Attempted New Name: $newName"
        Write-Host "Name Length: $($newName.Length)"
        return
      }
    } else {
      Write-Host "Machine already named correctly. New: '$newName' | Old: '$oldName'"
      return
    }
  
  } else {
    Write-Host "Machine joined to domain, skipping"
    return
  } 
  
} else {
  Write-Host "No name set"
  return
}
