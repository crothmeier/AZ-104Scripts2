<#
.SYNOPSIS
    Generates a Shared Access Signature (SAS) token for Azure Storage.

.DESCRIPTION
    Creates SAS tokens for controlled, time-limited access to storage resources
    without sharing account keys. Supports container, blob, and account-level SAS.

.PARAMETER StorageAccountName
    Name of the storage account.

.PARAMETER ResourceGroupName
    Resource group containing the storage account.

.PARAMETER ResourceType
    Type of resource: Container, Blob, or Account.

.PARAMETER ContainerName
    Container name (required for Container and Blob SAS).

.PARAMETER BlobName
    Blob name (required for Blob SAS).

.PARAMETER Permission
    Permissions to grant (Read, Write, Delete, List, Add, Create, Update, Process).
    For containers: "r" (read), "w" (write), "d" (delete), "l" (list)
    For blobs: "r" (read), "w" (write), "d" (delete), "a" (add), "c" (create)

.PARAMETER ExpiryHours
    Number of hours until the SAS token expires (default: 24 hours).

.PARAMETER StartTime
    Optional start time for the SAS token (defaults to now).

.PARAMETER Protocol
    Protocol allowed: HttpsOnly or HttpsOrHttp (default: HttpsOnly).

.EXAMPLE
    # Generate read-only container SAS for 8 hours
    ./generate-sas-token.ps1 `
      -StorageAccountName "mystorageacct" `
      -ResourceGroupName "storage-rg" `
      -ResourceType "Container" `
      -ContainerName "documents" `
      -Permission "rl" `
      -ExpiryHours 8

.EXAMPLE
    # Generate blob-level SAS with read/write for 1 hour
    ./generate-sas-token.ps1 `
      -StorageAccountName "mystorageacct" `
      -ResourceGroupName "storage-rg" `
      -ResourceType "Blob" `
      -ContainerName "uploads" `
      -BlobName "file.pdf" `
      -Permission "rw" `
      -ExpiryHours 1

.EXAMPLE
    # Generate account-level SAS for services
    ./generate-sas-token.ps1 `
      -StorageAccountName "mystorageacct" `
      -ResourceGroupName "storage-rg" `
      -ResourceType "Account" `
      -Permission "rl" `
      -ExpiryHours 24

.NOTES
    EXAM NOTE: SAS tokens provide delegated access to storage resources.
    - Use HTTPS-only for security
    - Set minimal required permissions (principle of least privilege)
    - Use short expiration times
    - Consider using User Delegation SAS with Azure AD for better security
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$StorageAccountName,

    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory=$true)]
    [ValidateSet("Container", "Blob", "Account")]
    [string]$ResourceType,

    [Parameter(Mandatory=$false)]
    [string]$ContainerName,

    [Parameter(Mandatory=$false)]
    [string]$BlobName,

    [Parameter(Mandatory=$true)]
    [string]$Permission,

    [Parameter(Mandatory=$false)]
    [ValidateRange(1, 8760)]
    [int]$ExpiryHours = 24,

    [Parameter(Mandatory=$false)]
    [datetime]$StartTime = (Get-Date),

    [Parameter(Mandatory=$false)]
    [ValidateSet("HttpsOnly", "HttpsOrHttp")]
    [string]$Protocol = "HttpsOnly"
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    # Validate parameters based on resource type
    if ($ResourceType -eq "Container" -and [string]::IsNullOrEmpty($ContainerName)) {
        throw "ContainerName is required for Container SAS tokens."
    }

    if ($ResourceType -eq "Blob") {
        if ([string]::IsNullOrEmpty($ContainerName) -or [string]::IsNullOrEmpty($BlobName)) {
            throw "Both ContainerName and BlobName are required for Blob SAS tokens."
        }
    }

    Write-Host "Generating SAS token…" -ForegroundColor Cyan
    Write-Host "  Storage Account: $StorageAccountName" -ForegroundColor Gray
    Write-Host "  Resource Type: $ResourceType" -ForegroundColor Gray
    Write-Host "  Permission: $Permission" -ForegroundColor Gray
    Write-Host "  Expiry: $ExpiryHours hour(s)" -ForegroundColor Gray
    Write-Host ""

    # Get storage account
    $storageAccount = Get-AzStorageAccount -ResourceGroupName $ResourceGroupName -Name $StorageAccountName -ErrorAction Stop
    if (-not $storageAccount) {
        throw "Storage account '$StorageAccountName' not found."
    }

    # Get storage context
    $ctx = $storageAccount.Context

    # Calculate expiry time
    $expiryTime = $StartTime.AddHours($ExpiryHours)

    # Generate SAS token based on resource type
    $sasToken = $null
    $fullUrl = $null

    switch ($ResourceType) {
        "Container" {
            Write-Host "Generating container-level SAS token…"

            # Check if container exists
            $container = Get-AzStorageContainer -Name $ContainerName -Context $ctx -ErrorAction SilentlyContinue
            if (-not $container) {
                Write-Warning "Container '$ContainerName' does not exist. Creating it…"
                New-AzStorageContainer -Name $ContainerName -Context $ctx -ErrorAction Stop | Out-Null
            }

            $sasToken = New-AzStorageContainerSASToken `
                -Name $ContainerName `
                -Context $ctx `
                -Permission $Permission `
                -StartTime $StartTime `
                -ExpiryTime $expiryTime `
                -Protocol $Protocol `
                -ErrorAction Stop

            $fullUrl = "$($ctx.BlobEndPoint)$ContainerName$sasToken"
        }

        "Blob" {
            Write-Host "Generating blob-level SAS token…"

            # Check if blob exists
            $blob = Get-AzStorageBlob -Container $ContainerName -Blob $BlobName -Context $ctx -ErrorAction SilentlyContinue
            if (-not $blob) {
                Write-Warning "Blob '$BlobName' does not exist in container '$ContainerName'."
            }

            $sasToken = New-AzStorageBlobSASToken `
                -Container $ContainerName `
                -Blob $BlobName `
                -Context $ctx `
                -Permission $Permission `
                -StartTime $StartTime `
                -ExpiryTime $expiryTime `
                -Protocol $Protocol `
                -ErrorAction Stop

            $fullUrl = "$($ctx.BlobEndPoint)$ContainerName/$BlobName$sasToken"
        }

        "Account" {
            Write-Host "Generating account-level SAS token…"

            $sasToken = New-AzStorageAccountSASToken `
                -Context $ctx `
                -Service Blob, File, Table, Queue `
                -ResourceType Service, Container, Object `
                -Permission $Permission `
                -StartTime $StartTime `
                -ExpiryTime $expiryTime `
                -Protocol $Protocol `
                -ErrorAction Stop

            $fullUrl = "$($ctx.BlobEndPoint.TrimEnd('/'))$sasToken"
        }
    }

    # Display results
    Write-Host ""
    Write-Host "✓ SAS token generated successfully!" -ForegroundColor Green
    Write-Host ""
    Write-Host "SAS Token Details:" -ForegroundColor Cyan
    Write-Host "  Valid From: $($StartTime.ToString('yyyy-MM-dd HH:mm:ss UTC'))" -ForegroundColor Gray
    Write-Host "  Valid Until: $($expiryTime.ToString('yyyy-MM-dd HH:mm:ss UTC'))" -ForegroundColor Gray
    Write-Host "  Protocol: $Protocol" -ForegroundColor Gray
    Write-Host "  Permissions: $Permission" -ForegroundColor Gray
    Write-Host ""
    Write-Host "SAS Token (copy this):" -ForegroundColor Yellow
    Write-Host $sasToken -ForegroundColor White
    Write-Host ""
    Write-Host "Full URL with SAS:" -ForegroundColor Yellow
    Write-Host $fullUrl -ForegroundColor White
    Write-Host ""

    # Security reminder
    Write-Host "⚠ Security Reminder:" -ForegroundColor Yellow
    Write-Host "  - Store this token securely" -ForegroundColor Gray
    Write-Host "  - Do not commit to version control" -ForegroundColor Gray
    Write-Host "  - Token expires: $expiryTime" -ForegroundColor Gray
    Write-Host "  - Revoke storage account keys to invalidate all SAS tokens if compromised" -ForegroundColor Gray

    # Return as object for programmatic use
    return [PSCustomObject]@{
        SasToken = $sasToken
        FullUrl = $fullUrl
        StartTime = $StartTime
        ExpiryTime = $expiryTime
        Permission = $Permission
        Protocol = $Protocol
    }

} catch {
    Write-Error "Failed to generate SAS token: $_"
    exit 1
}
