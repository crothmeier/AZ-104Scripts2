<#
.SYNOPSIS
    Enables blob versioning and soft delete protection for Azure Storage Account.

.DESCRIPTION
    Configures data protection features for blobs:
    - Blob versioning: Automatically maintains previous versions of blobs
    - Blob soft delete: Allows recovery of deleted blobs within retention period
    - Container soft delete: Allows recovery of deleted containers
    - Point-in-time restore: Restore containers to a previous state

.PARAMETER StorageAccountName
    Name of the storage account.

.PARAMETER ResourceGroupName
    Resource group containing the storage account.

.PARAMETER EnableVersioning
    Enable blob versioning (maintains all versions of blobs).

.PARAMETER EnableBlobSoftDelete
    Enable soft delete for blobs.

.PARAMETER BlobSoftDeleteRetentionDays
    Number of days to retain soft-deleted blobs (1-365 days, default: 7).

.PARAMETER EnableContainerSoftDelete
    Enable soft delete for containers.

.PARAMETER ContainerSoftDeleteRetentionDays
    Number of days to retain soft-deleted containers (1-365 days, default: 7).

.PARAMETER EnablePointInTimeRestore
    Enable point-in-time restore for containers.

.PARAMETER PointInTimeRestoreRetentionDays
    Number of days to retain data for point-in-time restore (1-365 days, default: 7).

.EXAMPLE
    # Enable all protection features with default settings
    ./enable-blob-protection.ps1 `
      -StorageAccountName "mystorageacct" `
      -ResourceGroupName "storage-rg" `
      -EnableVersioning `
      -EnableBlobSoftDelete `
      -EnableContainerSoftDelete

.EXAMPLE
    # Enable with custom retention periods
    ./enable-blob-protection.ps1 `
      -StorageAccountName "mystorageacct" `
      -ResourceGroupName "storage-rg" `
      -EnableVersioning `
      -EnableBlobSoftDelete `
      -BlobSoftDeleteRetentionDays 30 `
      -EnableContainerSoftDelete `
      -ContainerSoftDeleteRetentionDays 30

.NOTES
    EXAM NOTE: Data protection features help protect against accidental deletion.
    - Versioning: Previous versions of blobs are automatically preserved
    - Soft Delete: Deleted data is retained and can be recovered
    - Point-in-Time Restore: Restore containers to a specific point in time
    - Recommended to enable all features for production workloads
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$StorageAccountName,

    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory=$false)]
    [switch]$EnableVersioning,

    [Parameter(Mandatory=$false)]
    [switch]$EnableBlobSoftDelete,

    [Parameter(Mandatory=$false)]
    [ValidateRange(1, 365)]
    [int]$BlobSoftDeleteRetentionDays = 7,

    [Parameter(Mandatory=$false)]
    [switch]$EnableContainerSoftDelete,

    [Parameter(Mandatory=$false)]
    [ValidateRange(1, 365)]
    [int]$ContainerSoftDeleteRetentionDays = 7,

    [Parameter(Mandatory=$false)]
    [switch]$EnablePointInTimeRestore,

    [Parameter(Mandatory=$false)]
    [ValidateRange(1, 365)]
    [int]$PointInTimeRestoreRetentionDays = 7
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    Write-Host "Configuring blob protection features…" -ForegroundColor Cyan
    Write-Host "  Storage Account: $StorageAccountName" -ForegroundColor Gray
    Write-Host "  Resource Group: $ResourceGroupName" -ForegroundColor Gray
    Write-Host ""

    # Get storage account
    $storageAccount = Get-AzStorageAccount -ResourceGroupName $ResourceGroupName -Name $StorageAccountName -ErrorAction Stop
    if (-not $storageAccount) {
        throw "Storage account '$StorageAccountName' not found in resource group '$ResourceGroupName'."
    }

    # Verify account kind supports these features
    if ($storageAccount.Kind -notin @('StorageV2', 'BlobStorage')) {
        Write-Warning "Storage account kind '$($storageAccount.Kind)' may not support all protection features. StorageV2 recommended."
    }

    $changesApplied = $false

    # Enable blob versioning
    if ($EnableVersioning) {
        Write-Host "Enabling blob versioning…"
        Enable-AzStorageBlobVersioning `
            -ResourceGroupName $ResourceGroupName `
            -StorageAccountName $StorageAccountName `
            -ErrorAction Stop

        Write-Host "✓ Blob versioning enabled" -ForegroundColor Green
        $changesApplied = $true
    }

    # Enable blob soft delete
    if ($EnableBlobSoftDelete) {
        Write-Host "Enabling blob soft delete (retention: $BlobSoftDeleteRetentionDays days)…"
        Enable-AzStorageBlobDeleteRetentionPolicy `
            -ResourceGroupName $ResourceGroupName `
            -StorageAccountName $StorageAccountName `
            -RetentionDays $BlobSoftDeleteRetentionDays `
            -ErrorAction Stop

        Write-Host "✓ Blob soft delete enabled with $BlobSoftDeleteRetentionDays day retention" -ForegroundColor Green
        $changesApplied = $true
    }

    # Enable container soft delete
    if ($EnableContainerSoftDelete) {
        Write-Host "Enabling container soft delete (retention: $ContainerSoftDeleteRetentionDays days)…"
        Enable-AzStorageContainerDeleteRetentionPolicy `
            -ResourceGroupName $ResourceGroupName `
            -StorageAccountName $StorageAccountName `
            -RetentionDays $ContainerSoftDeleteRetentionDays `
            -ErrorAction Stop

        Write-Host "✓ Container soft delete enabled with $ContainerSoftDeleteRetentionDays day retention" -ForegroundColor Green
        $changesApplied = $true
    }

    # Enable point-in-time restore (requires versioning and blob soft delete)
    if ($EnablePointInTimeRestore) {
        if (-not $EnableVersioning -or -not $EnableBlobSoftDelete) {
            Write-Warning "Point-in-time restore requires both versioning and blob soft delete to be enabled."
            Write-Warning "Skipping point-in-time restore configuration."
        } else {
            Write-Host "Enabling point-in-time restore (retention: $PointInTimeRestoreRetentionDays days)…"

            # Ensure retention period doesn't exceed blob soft delete retention
            if ($PointInTimeRestoreRetentionDays -ge $BlobSoftDeleteRetentionDays) {
                $PointInTimeRestoreRetentionDays = $BlobSoftDeleteRetentionDays - 1
                Write-Warning "Adjusted point-in-time restore retention to $PointInTimeRestoreRetentionDays days (must be less than blob soft delete retention)"
            }

            Enable-AzStorageBlobRestorePolicy `
                -ResourceGroupName $ResourceGroupName `
                -StorageAccountName $StorageAccountName `
                -RestoreDays $PointInTimeRestoreRetentionDays `
                -ErrorAction Stop

            Write-Host "✓ Point-in-time restore enabled with $PointInTimeRestoreRetentionDays day retention" -ForegroundColor Green
            $changesApplied = $true
        }
    }

    if (-not $changesApplied) {
        Write-Warning "No protection features were enabled. Use switches like -EnableVersioning to enable features."
        Write-Host ""
        Write-Host "Available options:"
        Write-Host "  -EnableVersioning                Enable blob versioning"
        Write-Host "  -EnableBlobSoftDelete           Enable blob soft delete"
        Write-Host "  -EnableContainerSoftDelete      Enable container soft delete"
        Write-Host "  -EnablePointInTimeRestore       Enable point-in-time restore"
        exit 0
    }

    # Display current configuration
    Write-Host ""
    Write-Host "Current Data Protection Configuration:" -ForegroundColor Cyan

    $updatedAccount = Get-AzStorageAccount -ResourceGroupName $ResourceGroupName -Name $StorageAccountName

    # Blob versioning
    $versioningStatus = if ($updatedAccount.EnableBlobVersioning) { "Enabled" } else { "Disabled" }
    Write-Host "  Blob Versioning: $versioningStatus" -ForegroundColor $(if ($updatedAccount.EnableBlobVersioning) { "Green" } else { "Gray" })

    # Blob soft delete
    if ($updatedAccount.BlobRestorePolicy -and $updatedAccount.BlobRestorePolicy.Enabled) {
        Write-Host "  Blob Soft Delete: Enabled ($($updatedAccount.BlobRestorePolicy.Days) days)" -ForegroundColor Green
    } else {
        Write-Host "  Blob Soft Delete: Disabled" -ForegroundColor Gray
    }

    # Container soft delete
    if ($updatedAccount.EnableContainerDeleteRetentionPolicy) {
        Write-Host "  Container Soft Delete: Enabled ($($updatedAccount.ContainerDeleteRetentionPolicyDays) days)" -ForegroundColor Green
    } else {
        Write-Host "  Container Soft Delete: Disabled" -ForegroundColor Gray
    }

    # Point-in-time restore
    if ($updatedAccount.RestorePolicy -and $updatedAccount.RestorePolicy.Enabled) {
        Write-Host "  Point-in-Time Restore: Enabled ($($updatedAccount.RestorePolicy.Days) days)" -ForegroundColor Green
    } else {
        Write-Host "  Point-in-Time Restore: Disabled" -ForegroundColor Gray
    }

    Write-Host ""
    Write-Host "✓ Blob protection features configured successfully!" -ForegroundColor Green

} catch {
    Write-Error "Failed to configure blob protection: $_"
    exit 1
}
