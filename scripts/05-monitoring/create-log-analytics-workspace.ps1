<#
.SYNOPSIS
    Creates and configures an Azure Log Analytics workspace.

.DESCRIPTION
    Deploys a Log Analytics workspace for centralized log collection and analysis.
    Configures retention period, daily cap, and optional linked services.

.PARAMETER WorkspaceName
    Name for the Log Analytics workspace (must be globally unique).

.PARAMETER ResourceGroupName
    Resource group for the workspace.

.PARAMETER Location
    Azure region for deployment (default: eastus).

.PARAMETER Sku
    Pricing tier: Free, PerGB2018, PerNode, Premium, Standalone, Standard (default: PerGB2018).

.PARAMETER RetentionDays
    Data retention period in days (30-730 days for PerGB2018, default: 30).

.PARAMETER DailyQuotaGb
    Daily ingestion cap in GB (optional, helps control costs).

.PARAMETER Tags
    Resource tags as hashtable.

.EXAMPLE
    ./create-log-analytics-workspace.ps1 `
      -WorkspaceName "myworkspace" `
      -ResourceGroupName "monitoring-rg" `
      -Location "eastus"

.EXAMPLE
    # Create with custom retention and daily cap
    ./create-log-analytics-workspace.ps1 `
      -WorkspaceName "prod-logs" `
      -ResourceGroupName "monitoring-rg" `
      -RetentionDays 90 `
      -DailyQuotaGb 5 `
      -Tags @{Environment="Production"; CostCenter="IT"}

.NOTES
    EXAM NOTE: Log Analytics is the central platform for Azure Monitor logs.
    - Collects telemetry and log data from resources
    - Retention: Free tier=7 days, PerGB2018=30-730 days
    - Use daily cap to control ingestion costs
    - Required for many Azure services (App Insights, VM Insights, etc.)
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$WorkspaceName,

    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory=$false)]
    [string]$Location = "eastus",

    [Parameter(Mandatory=$false)]
    [ValidateSet("Free", "PerGB2018", "PerNode", "Premium", "Standalone", "Standard")]
    [string]$Sku = "PerGB2018",

    [Parameter(Mandatory=$false)]
    [ValidateRange(30, 730)]
    [int]$RetentionDays = 30,

    [Parameter(Mandatory=$false)]
    [ValidateRange(0.1, 1000)]
    [decimal]$DailyQuotaGb,

    [Parameter(Mandatory=$false)]
    [hashtable]$Tags = @{}
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    Write-Host "Creating Log Analytics workspace…" -ForegroundColor Cyan
    Write-Host "  Workspace Name: $WorkspaceName" -ForegroundColor Gray
    Write-Host "  Resource Group: $ResourceGroupName" -ForegroundColor Gray
    Write-Host "  Location: $Location" -ForegroundColor Gray
    Write-Host "  SKU: $Sku" -ForegroundColor Gray
    Write-Host "  Retention: $RetentionDays days" -ForegroundColor Gray
    if ($DailyQuotaGb) {
        Write-Host "  Daily Cap: $DailyQuotaGb GB" -ForegroundColor Gray
    }
    Write-Host ""

    # Ensure resource group exists
    $rg = Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue
    if (-not $rg) {
        Write-Host "Creating resource group '$ResourceGroupName'…"
        $null = New-AzResourceGroup -Name $ResourceGroupName -Location $Location -ErrorAction Stop
        Write-Host "✓ Resource group created" -ForegroundColor Green
    }

    # Check if workspace already exists
    $existingWorkspace = Get-AzOperationalInsightsWorkspace -ResourceGroupName $ResourceGroupName -Name $WorkspaceName -ErrorAction SilentlyContinue

    if ($existingWorkspace) {
        Write-Host "⚠ Workspace '$WorkspaceName' already exists" -ForegroundColor Yellow
        Write-Host "Updating configuration…"

        # Update retention
        Set-AzOperationalInsightsWorkspace `
            -ResourceGroupName $ResourceGroupName `
            -Name $WorkspaceName `
            -RetentionInDays $RetentionDays `
            -ErrorAction Stop | Out-Null

        Write-Host "✓ Updated retention to $RetentionDays days" -ForegroundColor Green

        # Update daily cap if specified
        if ($DailyQuotaGb) {
            Set-AzOperationalInsightsWorkspaceCapping `
                -ResourceGroupName $ResourceGroupName `
                -WorkspaceName $WorkspaceName `
                -DailyQuotaGb $DailyQuotaGb `
                -ErrorAction Stop

            Write-Host "✓ Updated daily cap to $DailyQuotaGb GB" -ForegroundColor Green
        }

        $workspace = $existingWorkspace
    } else {
        # Create new workspace
        Write-Host "Creating new workspace…"

        $workspace = New-AzOperationalInsightsWorkspace `
            -ResourceGroupName $ResourceGroupName `
            -Name $WorkspaceName `
            -Location $Location `
            -Sku $Sku `
            -RetentionInDays $RetentionDays `
            -Tag $Tags `
            -ErrorAction Stop

        Write-Host "✓ Workspace created successfully" -ForegroundColor Green

        # Set daily cap if specified
        if ($DailyQuotaGb) {
            Start-Sleep -Seconds 5  # Allow workspace to fully provision
            Set-AzOperationalInsightsWorkspaceCapping `
                -ResourceGroupName $ResourceGroupName `
                -WorkspaceName $WorkspaceName `
                -DailyQuotaGb $DailyQuotaGb `
                -ErrorAction Stop

            Write-Host "✓ Daily cap configured: $DailyQuotaGb GB" -ForegroundColor Green
        }
    }

    # Retrieve workspace keys
    $workspaceKeys = Get-AzOperationalInsightsWorkspaceSharedKey `
        -ResourceGroupName $ResourceGroupName `
        -Name $WorkspaceName `
        -ErrorAction Stop

    # Display workspace information
    Write-Host ""
    Write-Host "Log Analytics Workspace Information:" -ForegroundColor Cyan
    Write-Host "  Resource ID: $($workspace.ResourceId)" -ForegroundColor Gray
    Write-Host "  Workspace ID: $($workspace.CustomerId)" -ForegroundColor Gray
    Write-Host "  Location: $($workspace.Location)" -ForegroundColor Gray
    Write-Host "  SKU: $($workspace.Sku)" -ForegroundColor Gray
    Write-Host "  Retention: $($workspace.RetentionInDays) days" -ForegroundColor Gray

    # Get current daily cap
    $capping = Get-AzOperationalInsightsWorkspaceCapping `
        -ResourceGroupName $ResourceGroupName `
        -WorkspaceName $WorkspaceName `
        -ErrorAction SilentlyContinue

    if ($capping -and $capping.DailyQuotaGb -gt 0) {
        Write-Host "  Daily Cap: $($capping.DailyQuotaGb) GB" -ForegroundColor Gray
    } else {
        Write-Host "  Daily Cap: Unlimited" -ForegroundColor Gray
    }

    Write-Host ""
    Write-Host "Connection Information (for agents):" -ForegroundColor Cyan
    Write-Host "  Primary Key: $($workspaceKeys.PrimarySharedKey)" -ForegroundColor Gray
    Write-Host ""

    Write-Host "Portal URL:" -ForegroundColor Cyan
    Write-Host "  https://portal.azure.com/#@/resource$($workspace.ResourceId)" -ForegroundColor White
    Write-Host ""

    Write-Host "Next Steps:" -ForegroundColor Yellow
    Write-Host "  1. Configure data sources (VMs, containers, applications)" -ForegroundColor Gray
    Write-Host "  2. Set up diagnostic settings to send resource logs" -ForegroundColor Gray
    Write-Host "  3. Create log queries and alerts" -ForegroundColor Gray
    Write-Host "  4. Build workbooks for visualization" -ForegroundColor Gray
    Write-Host ""

    Write-Host "✓ Log Analytics workspace ready!" -ForegroundColor Green

    # Return workspace object
    return $workspace

} catch {
    Write-Error "Failed to create Log Analytics workspace: $_"
    exit 1
}
