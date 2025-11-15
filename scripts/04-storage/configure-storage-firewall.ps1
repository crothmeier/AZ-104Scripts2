<#
.SYNOPSIS
    Configures network rules (firewall) for an Azure Storage Account.

.DESCRIPTION
    Sets up storage account network access control including:
    - Default deny/allow action
    - IP address and CIDR range allowlist
    - Virtual network subnet access
    - Azure service bypass exceptions

.PARAMETER StorageAccountName
    Name of the storage account to configure.

.PARAMETER ResourceGroupName
    Resource group containing the storage account.

.PARAMETER DefaultAction
    Default action for network access (Allow or Deny).

.PARAMETER IpRules
    Array of IP addresses or CIDR ranges to allow (e.g., "203.0.113.0/24").

.PARAMETER VirtualNetworkRules
    Array of subnet resource IDs to allow access from.

.PARAMETER Bypass
    Azure services to bypass firewall (AzureServices, Logging, Metrics, None).

.EXAMPLE
    ./configure-storage-firewall.ps1 `
      -StorageAccountName "mystorageacct" `
      -ResourceGroupName "storage-rg" `
      -DefaultAction "Deny" `
      -IpRules @("203.0.113.0/24", "198.51.100.42") `
      -Bypass "AzureServices,Logging,Metrics"

.EXAMPLE
    ./configure-storage-firewall.ps1 `
      -StorageAccountName "mystorageacct" `
      -ResourceGroupName "storage-rg" `
      -DefaultAction "Deny" `
      -VirtualNetworkRules @("/subscriptions/.../subnets/app-subnet")

.NOTES
    EXAM NOTE: Storage account firewalls use network ACLs to restrict access.
    Default action should be "Deny" for production workloads, then explicitly allow
    trusted sources. Azure services can bypass using the Bypass parameter.
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$StorageAccountName,

    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory=$false)]
    [ValidateSet("Allow", "Deny")]
    [string]$DefaultAction = "Deny",

    [Parameter(Mandatory=$false)]
    [string[]]$IpRules = @(),

    [Parameter(Mandatory=$false)]
    [string[]]$VirtualNetworkRules = @(),

    [Parameter(Mandatory=$false)]
    [ValidateSet("None", "AzureServices", "Logging", "Metrics", "AzureServices,Logging,Metrics")]
    [string]$Bypass = "AzureServices"
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    Write-Host "Configuring storage account network rules…" -ForegroundColor Cyan
    Write-Host "  Storage Account: $StorageAccountName" -ForegroundColor Gray
    Write-Host "  Resource Group: $ResourceGroupName" -ForegroundColor Gray
    Write-Host "  Default Action: $DefaultAction" -ForegroundColor Gray
    Write-Host ""

    # Get storage account
    $storageAccount = Get-AzStorageAccount -ResourceGroupName $ResourceGroupName -Name $StorageAccountName -ErrorAction Stop
    if (-not $storageAccount) {
        throw "Storage account '$StorageAccountName' not found in resource group '$ResourceGroupName'."
    }

    # Validate IP rules format
    foreach ($ip in $IpRules) {
        if ($ip -notmatch '^(\d{1,3}\.){3}\d{1,3}(/\d{1,2})?$') {
            throw "Invalid IP address or CIDR format: $ip. Use format like '203.0.113.42' or '203.0.113.0/24'"
        }
    }

    # Build network rule set
    Write-Host "Building network access control rules…"

    # Set default action
    Update-AzStorageAccountNetworkRuleSet `
        -ResourceGroupName $ResourceGroupName `
        -Name $StorageAccountName `
        -DefaultAction $DefaultAction `
        -Bypass $Bypass `
        -ErrorAction Stop | Out-Null

    Write-Host "✓ Set default action to '$DefaultAction'" -ForegroundColor Green
    Write-Host "✓ Set bypass to '$Bypass'" -ForegroundColor Green

    # Add IP rules
    if ($IpRules.Count -gt 0) {
        Write-Host "Adding IP address rules…"

        # Remove existing IP rules first for idempotency
        $existingRules = (Get-AzStorageAccountNetworkRuleSet -ResourceGroupName $ResourceGroupName -Name $StorageAccountName).IpRules
        if ($existingRules) {
            foreach ($rule in $existingRules) {
                Remove-AzStorageAccountNetworkRule `
                    -ResourceGroupName $ResourceGroupName `
                    -AccountName $StorageAccountName `
                    -IPAddressOrRange $rule.IPAddressOrRange `
                    -ErrorAction SilentlyContinue | Out-Null
            }
        }

        # Add new IP rules
        foreach ($ip in $IpRules) {
            Add-AzStorageAccountNetworkRule `
                -ResourceGroupName $ResourceGroupName `
                -AccountName $StorageAccountName `
                -IPAddressOrRange $ip `
                -ErrorAction Stop | Out-Null
            Write-Host "  ✓ Added IP rule: $ip" -ForegroundColor Green
        }
    }

    # Add virtual network rules
    if ($VirtualNetworkRules.Count -gt 0) {
        Write-Host "Adding virtual network rules…"

        foreach ($subnetId in $VirtualNetworkRules) {
            # Check if rule already exists
            $existingVnetRules = (Get-AzStorageAccountNetworkRuleSet -ResourceGroupName $ResourceGroupName -Name $StorageAccountName).VirtualNetworkRules
            $ruleExists = $existingVnetRules | Where-Object { $_.VirtualNetworkResourceId -eq $subnetId }

            if ($ruleExists) {
                Write-Host "  ⚠ VNet rule already exists: $subnetId" -ForegroundColor Yellow
            } else {
                Add-AzStorageAccountNetworkRule `
                    -ResourceGroupName $ResourceGroupName `
                    -AccountName $StorageAccountName `
                    -VirtualNetworkResourceId $subnetId `
                    -ErrorAction Stop | Out-Null
                Write-Host "  ✓ Added VNet rule: $subnetId" -ForegroundColor Green
            }
        }
    }

    # Display final configuration
    Write-Host ""
    Write-Host "Storage Account Firewall Configuration:" -ForegroundColor Cyan
    $networkRules = Get-AzStorageAccountNetworkRuleSet -ResourceGroupName $ResourceGroupName -Name $StorageAccountName

    Write-Host "  Default Action: $($networkRules.DefaultAction)" -ForegroundColor Gray
    Write-Host "  Bypass: $($networkRules.Bypass)" -ForegroundColor Gray
    Write-Host "  IP Rules: $($networkRules.IpRules.Count)" -ForegroundColor Gray
    foreach ($rule in $networkRules.IpRules) {
        Write-Host "    - $($rule.IPAddressOrRange)" -ForegroundColor Gray
    }
    Write-Host "  VNet Rules: $($networkRules.VirtualNetworkRules.Count)" -ForegroundColor Gray
    foreach ($rule in $networkRules.VirtualNetworkRules) {
        Write-Host "    - $($rule.VirtualNetworkResourceId)" -ForegroundColor Gray
    }

    Write-Host ""
    Write-Host "✓ Storage account network rules configured successfully!" -ForegroundColor Green

} catch {
    Write-Error "Failed to configure storage account network rules: $_"
    exit 1
}
