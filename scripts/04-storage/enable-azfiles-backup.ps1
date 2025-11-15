<#
.SYNOPSIS
    Enables Azure Backup for all Azure File shares in a storage account.

.DESCRIPTION
    Configures backup protection for all file shares in a specified storage account
    using an existing Recovery Services Vault.

.PARAMETER StorageAccountName
    Name of the storage account containing Azure File shares.

.PARAMETER ResourceGroupName
    Resource group containing the storage account.

.PARAMETER VaultName
    Name of the Recovery Services Vault to use for backup.

.PARAMETER PolicyName
    (Optional) Name of the backup policy to use. Uses default policy if not specified.

.EXAMPLE
    ./enable-azfiles-backup.ps1 -StorageAccountName "mystorageacct" -ResourceGroupName "my-rg" -VaultName "my-vault"

.NOTES
    Requires Az.RecoveryServices and Az.Storage modules.
    The Recovery Services Vault must already exist and be in the same location as the storage account.
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$StorageAccountName,

    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory=$true)]
    [string]$VaultName,

    [Parameter(Mandatory=$false)]
    [string]$PolicyName
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    Write-Host "Retrieving storage account '$StorageAccountName'…" -ForegroundColor Cyan

    # Get storage account
    $sa = Get-AzStorageAccount -Name $StorageAccountName -ResourceGroupName $ResourceGroupName -ErrorAction Stop
    if (-not $sa) {
        throw "Storage account '$StorageAccountName' not found in resource group '$ResourceGroupName'."
    }

    # Get Recovery Services Vault
    Write-Host "Retrieving Recovery Services Vault '$VaultName'…" -ForegroundColor Cyan
    $vault = Get-AzRecoveryServicesVault -Name $VaultName -ErrorAction Stop
    if (-not $vault) {
        throw "Recovery Services Vault '$VaultName' not found."
    }

    # Set vault context
    Set-AzRecoveryServicesVaultContext -Vault $vault -ErrorAction Stop

    # Get or select backup policy
    if ($PolicyName) {
        $policy = Get-AzRecoveryServicesBackupProtectionPolicy -Name $PolicyName -WorkloadType AzureFiles -ErrorAction Stop
        if (-not $policy) {
            throw "Backup policy '$PolicyName' not found."
        }
    } else {
        $policy = Get-AzRecoveryServicesBackupProtectionPolicy -WorkloadType AzureFiles -ErrorAction Stop | Select-Object -First 1
        if (-not $policy) {
            throw "No backup policies found for Azure Files workload."
        }
        Write-Host "Using backup policy: $($policy.Name)" -ForegroundColor Gray
    }

    # Get all file shares
    $shares = Get-AzStorageShare -Context $sa.Context -ErrorAction Stop
    if (-not $shares -or $shares.Count -eq 0) {
        Write-Warning "No file shares found in storage account '$StorageAccountName'."
        exit 0
    }

    Write-Host "Found $($shares.Count) file share(s). Enabling backup…" -ForegroundColor Cyan

    # Enable backup for each share
    $successCount = 0
    $failCount = 0

    foreach ($share in $shares) {
        try {
            Write-Host "  Enabling backup for share '$($share.Name)'…" -NoNewline

            # Check if already protected
            $container = Get-AzRecoveryServicesBackupContainer `
                -ContainerType AzureStorage `
                -FriendlyName $sa.StorageAccountName `
                -ErrorAction SilentlyContinue

            if ($container) {
                $item = Get-AzRecoveryServicesBackupItem `
                    -Container $container `
                    -WorkloadType AzureFiles `
                    -Name $share.Name `
                    -ErrorAction SilentlyContinue

                if ($item) {
                    Write-Host " Already protected" -ForegroundColor Yellow
                    $successCount++
                    continue
                }
            }

            # Enable protection
            Enable-AzRecoveryServicesBackupProtection `
                -StorageAccountName $sa.StorageAccountName `
                -Name $share.Name `
                -Policy $policy `
                -ErrorAction Stop | Out-Null

            Write-Host " ✓" -ForegroundColor Green
            $successCount++

        } catch {
            Write-Host " ✗ Failed: $_" -ForegroundColor Red
            $failCount++
        }
    }

    Write-Host "`nBackup configuration complete:" -ForegroundColor Cyan
    Write-Host "  Success: $successCount" -ForegroundColor Green
    Write-Host "  Failed: $failCount" -ForegroundColor $(if ($failCount -gt 0) { "Red" } else { "Gray" })

    if ($failCount -gt 0) {
        exit 1
    }

} catch {
    Write-Error "Failed to enable Azure Files backup: $_"
    exit 1
}
