<#
.SYNOPSIS
    Creates a VM Scale Set with CPU-based autoscale rules.

.DESCRIPTION
    Deploys an Azure Virtual Machine Scale Set with automatic scaling based on CPU utilization.
    Scale-out occurs when CPU > 70%, scale-in when CPU < 30%.

.PARAMETER VmssName
    Name for the VM Scale Set.

.PARAMETER Rg
    Resource group name (will be created if it doesn't exist).

.PARAMETER Location
    Azure region for deployment (default: eastus).

.PARAMETER SkuName
    VM size (default: Standard_B2ms).

.PARAMETER MinInstances
    Minimum number of VM instances (default: 2).

.PARAMETER MaxInstances
    Maximum number of VM instances (default: 6).

.EXAMPLE
    ./vmss-autoscale.ps1 -VmssName "web-vmss" -Rg "compute-rg" -Location "eastus"

.NOTES
    EXAM NOTE: Autoscale rules use aggregated metrics over a time window.
    Always configure both scale-out and scale-in rules to prevent unbounded growth.
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$VmssName,

    [Parameter(Mandatory=$true)]
    [string]$Rg,

    [Parameter(Mandatory=$false)]
    [string]$Location = "eastus",

    [Parameter(Mandatory=$false)]
    [string]$SkuName = "Standard_B2ms",

    [Parameter(Mandatory=$false)]
    [ValidateRange(1,100)]
    [int]$MinInstances = 2,

    [Parameter(Mandatory=$false)]
    [ValidateRange(1,1000)]
    [int]$MaxInstances = 6
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    # Validate min < max
    if ($MinInstances -ge $MaxInstances) {
        throw "MinInstances ($MinInstances) must be less than MaxInstances ($MaxInstances)"
    }

    Write-Host "Creating VM Scale Set with autoscale configuration…" -ForegroundColor Cyan
    Write-Host "  Name: $VmssName" -ForegroundColor Gray
    Write-Host "  Resource Group: $Rg" -ForegroundColor Gray
    Write-Host "  Location: $Location" -ForegroundColor Gray
    Write-Host "  SKU: $SkuName" -ForegroundColor Gray
    Write-Host "  Scale range: $MinInstances-$MaxInstances instances" -ForegroundColor Gray
    Write-Host ""

    # Create resource group (idempotent)
    Write-Host "Ensuring resource group exists…"
    $null = New-AzResourceGroup -Name $Rg -Location $Location -Force -ErrorAction Stop

    # Check if VMSS already exists
    $existingVmss = Get-AzVmss -ResourceGroupName $Rg -VMScaleSetName $VmssName -ErrorAction SilentlyContinue
    if ($existingVmss) {
        Write-Host "✓ VMSS '$VmssName' already exists, skipping creation" -ForegroundColor Yellow
        $vmss = $existingVmss
    } else {
        # Create VMSS
        Write-Host "Creating VM Scale Set…"
        $vmss = New-AzVmss `
            -ResourceGroupName $Rg `
            -Name $VmssName `
            -Location $Location `
            -VirtualNetworkName "${VmssName}-vnet" `
            -SubnetName "default" `
            -PublicIpAddressName "${VmssName}-pip" `
            -LoadBalancerName "${VmssName}-lb" `
            -UpgradePolicyMode Automatic `
            -InstanceCount $MinInstances `
            -SkuCapacity $MinInstances `
            -SkuName $SkuName `
            -ErrorAction Stop

        Write-Host "✓ VMSS created successfully" -ForegroundColor Green
    }

    # Configure autoscale rules
    Write-Host "Configuring autoscale rules…"

    # Scale-out rule (CPU > 70%)
    $scaleOutRule = New-AzAutoscaleRule `
        -MetricName "Percentage CPU" `
        -MetricResourceId $vmss.Id `
        -Operator GreaterThan `
        -MetricStatistic Average `
        -MetricThreshold 70 `
        -TimeGrain 00:01:00 `
        -TimeWindow 00:05:00 `
        -TimeAggregation Average `
        -ScaleActionDirection Increase `
        -ScaleActionScaleType ChangeCount `
        -ScaleActionValue 1 `
        -ScaleActionCooldown 00:05:00 `
        -ErrorAction Stop

    # Scale-in rule (CPU < 30%)
    $scaleInRule = New-AzAutoscaleRule `
        -MetricName "Percentage CPU" `
        -MetricResourceId $vmss.Id `
        -Operator LessThan `
        -MetricStatistic Average `
        -MetricThreshold 30 `
        -TimeGrain 00:01:00 `
        -TimeWindow 00:05:00 `
        -TimeAggregation Average `
        -ScaleActionDirection Decrease `
        -ScaleActionScaleType ChangeCount `
        -ScaleActionValue 1 `
        -ScaleActionCooldown 00:05:00 `
        -ErrorAction Stop

    # Create autoscale profile
    $profile = New-AzAutoscaleProfile `
        -Name "cpu-autoscale-profile" `
        -DefaultCapacity $MinInstances `
        -MaximumCapacity $MaxInstances `
        -MinimumCapacity $MinInstances `
        -Rule $scaleOutRule, $scaleInRule `
        -ErrorAction Stop

    # Check if autoscale setting already exists
    $autoscaleName = "${VmssName}-autoscale"
    $existingAutoscale = Get-AzAutoscaleSetting -ResourceGroupName $Rg -Name $autoscaleName -ErrorAction SilentlyContinue

    if ($existingAutoscale) {
        Write-Host "Updating existing autoscale setting…"
        $null = Remove-AzAutoscaleSetting -ResourceGroupName $Rg -Name $autoscaleName -ErrorAction Stop
    }

    # Create autoscale setting
    $null = New-AzAutoscaleSetting `
        -ResourceGroupName $Rg `
        -Name $autoscaleName `
        -Location $Location `
        -TargetResourceId $vmss.Id `
        -AutoscaleProfile $profile `
        -Enabled $true `
        -ErrorAction Stop

    Write-Host "✓ Autoscale rules configured successfully" -ForegroundColor Green
    Write-Host ""
    Write-Host "Autoscale Configuration:" -ForegroundColor Cyan
    Write-Host "  Scale-out: When CPU > 70% for 5 minutes, add 1 instance" -ForegroundColor Gray
    Write-Host "  Scale-in:  When CPU < 30% for 5 minutes, remove 1 instance" -ForegroundColor Gray
    Write-Host "  Cooldown:  5 minutes between scale actions" -ForegroundColor Gray
    Write-Host "  Capacity:  Min=$MinInstances, Max=$MaxInstances instances" -ForegroundColor Gray
    Write-Host ""
    Write-Host "✓ Deployment complete!" -ForegroundColor Green

} catch {
    Write-Error "Failed to create VMSS with autoscale: $_"
    exit 1
}
