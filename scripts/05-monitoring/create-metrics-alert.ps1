<#
.SYNOPSIS
    Creates an Azure Monitor metric alert rule.

.DESCRIPTION
    Configures metric-based alerts for Azure resources (VMs, databases, storage, etc.).
    Triggers notifications when metrics exceed thresholds.

.PARAMETER AlertName
    Name for the metric alert rule.

.PARAMETER ResourceGroupName
    Resource group for the alert rule.

.PARAMETER TargetResourceId
    Resource ID of the target resource to monitor.

.PARAMETER MetricName
    Metric to monitor (e.g., "Percentage CPU", "Available Memory Bytes").

.PARAMETER Operator
    Comparison operator: GreaterThan, LessThan, GreaterThanOrEqual, LessThanOrEqual.

.PARAMETER Threshold
    Threshold value to trigger the alert.

.PARAMETER AggregationType
    How to aggregate metric values: Average, Minimum, Maximum, Total, Count.

.PARAMETER WindowSize
    Time window for evaluation (e.g., "PT5M" for 5 minutes, "PT1H" for 1 hour).

.PARAMETER EvaluationFrequency
    How often to evaluate the alert (e.g., "PT1M" for 1 minute, "PT5M" for 5 minutes).

.PARAMETER Severity
    Alert severity: 0 (Critical), 1 (Error), 2 (Warning), 3 (Informational), 4 (Verbose).

.PARAMETER ActionGroupId
    Resource ID of the action group to notify.

.PARAMETER Description
    Description of the alert rule.

.EXAMPLE
    # Create CPU alert for a VM
    ./create-metrics-alert.ps1 `
      -AlertName "vm-high-cpu" `
      -ResourceGroupName "monitoring-rg" `
      -TargetResourceId "/subscriptions/.../virtualMachines/my-vm" `
      -MetricName "Percentage CPU" `
      -Operator "GreaterThan" `
      -Threshold 80 `
      -AggregationType "Average" `
      -Severity 2 `
      -ActionGroupId "/subscriptions/.../actionGroups/my-ag"

.EXAMPLE
    # Create memory alert
    ./create-metrics-alert.ps1 `
      -AlertName "low-memory-alert" `
      -ResourceGroupName "monitoring-rg" `
      -TargetResourceId "/subscriptions/.../virtualMachines/my-vm" `
      -MetricName "Available Memory Bytes" `
      -Operator "LessThan" `
      -Threshold 1073741824 `
      -AggregationType "Average" `
      -WindowSize "PT15M" `
      -EvaluationFrequency "PT5M" `
      -Severity 1

.NOTES
    EXAM NOTE: Metric alerts use real-time metrics from Azure Monitor.
    - Near real-time alerts (evaluated every 1-5 minutes)
    - Support for multi-dimensional metrics
    - Can monitor multiple resources with one rule
    - Common metrics: CPU, Memory, Disk, Network, DTU percentage
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$AlertName,

    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory=$true)]
    [string]$TargetResourceId,

    [Parameter(Mandatory=$true)]
    [string]$MetricName,

    [Parameter(Mandatory=$true)]
    [ValidateSet("GreaterThan", "LessThan", "GreaterThanOrEqual", "LessThanOrEqual", "Equals", "NotEquals")]
    [string]$Operator,

    [Parameter(Mandatory=$true)]
    [double]$Threshold,

    [Parameter(Mandatory=$false)]
    [ValidateSet("Average", "Minimum", "Maximum", "Total", "Count")]
    [string]$AggregationType = "Average",

    [Parameter(Mandatory=$false)]
    [string]$WindowSize = "PT5M",

    [Parameter(Mandatory=$false)]
    [string]$EvaluationFrequency = "PT1M",

    [Parameter(Mandatory=$false)]
    [ValidateRange(0, 4)]
    [int]$Severity = 2,

    [Parameter(Mandatory=$false)]
    [string]$ActionGroupId,

    [Parameter(Mandatory=$false)]
    [string]$Description = "Metric alert for $MetricName"
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    Write-Host "Creating metric alert rule…" -ForegroundColor Cyan
    Write-Host "  Alert Name: $AlertName" -ForegroundColor Gray
    Write-Host "  Target Resource: $TargetResourceId" -ForegroundColor Gray
    Write-Host "  Metric: $MetricName" -ForegroundColor Gray
    Write-Host "  Condition: $AggregationType $Operator $Threshold" -ForegroundColor Gray
    Write-Host "  Window: $WindowSize" -ForegroundColor Gray
    Write-Host "  Frequency: $EvaluationFrequency" -ForegroundColor Gray
    Write-Host "  Severity: $Severity" -ForegroundColor Gray
    Write-Host ""

    # Verify target resource exists
    Write-Host "Verifying target resource exists…"
    $targetResource = Get-AzResource -ResourceId $TargetResourceId -ErrorAction Stop
    if (-not $targetResource) {
        throw "Target resource not found: $TargetResourceId"
    }
    Write-Host "✓ Target resource verified: $($targetResource.Name)" -ForegroundColor Green

    # Extract location from target resource
    $location = $targetResource.Location

    # Ensure resource group exists
    $rg = Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue
    if (-not $rg) {
        Write-Host "Creating resource group '$ResourceGroupName'…"
        $null = New-AzResourceGroup -Name $ResourceGroupName -Location $location -ErrorAction Stop
    }

    # Create metric criteria
    $criteria = New-AzMetricAlertRuleV2Criteria `
        -MetricName $MetricName `
        -TimeAggregation $AggregationType `
        -Operator $Operator `
        -Threshold $Threshold `
        -ErrorAction Stop

    # Build parameters for alert rule
    $alertParams = @{
        Name = $AlertName
        ResourceGroupName = $ResourceGroupName
        WindowSize = $WindowSize
        Frequency = $EvaluationFrequency
        TargetResourceId = $TargetResourceId
        Condition = $criteria
        Severity = $Severity
        Description = $Description
    }

    # Add action group if provided
    if ($ActionGroupId) {
        Write-Host "Adding action group notification…"
        $actionGroup = New-AzActionGroup -ActionGroupId $ActionGroupId
        $alertParams['ActionGroup'] = $actionGroup
    }

    # Check if alert already exists
    $existingAlert = Get-AzMetricAlertRuleV2 -ResourceGroupName $ResourceGroupName -Name $AlertName -ErrorAction SilentlyContinue

    if ($existingAlert) {
        Write-Host "⚠ Alert rule '$AlertName' already exists, removing and recreating…" -ForegroundColor Yellow
        Remove-AzMetricAlertRuleV2 -ResourceGroupName $ResourceGroupName -Name $AlertName -ErrorAction Stop
    }

    # Create the alert rule
    Write-Host "Creating metric alert rule…"
    $alert = Add-AzMetricAlertRuleV2 @alertParams -ErrorAction Stop

    Write-Host "✓ Metric alert rule created successfully!" -ForegroundColor Green
    Write-Host ""

    # Display alert information
    Write-Host "Alert Rule Details:" -ForegroundColor Cyan
    Write-Host "  Name: $($alert.Name)" -ForegroundColor Gray
    Write-Host "  Resource ID: $($alert.Id)" -ForegroundColor Gray
    Write-Host "  Enabled: $($alert.Enabled)" -ForegroundColor Gray
    Write-Host "  Severity: $($alert.Severity)" -ForegroundColor Gray
    Write-Host "  Window Size: $($alert.WindowSize)" -ForegroundColor Gray
    Write-Host "  Evaluation Frequency: $($alert.EvaluationFrequency)" -ForegroundColor Gray
    Write-Host ""

    Write-Host "Condition:" -ForegroundColor Cyan
    Write-Host "  Metric: $MetricName" -ForegroundColor Gray
    Write-Host "  Aggregation: $AggregationType" -ForegroundColor Gray
    Write-Host "  Operator: $Operator" -ForegroundColor Gray
    Write-Host "  Threshold: $Threshold" -ForegroundColor Gray
    Write-Host ""

    if ($ActionGroupId) {
        Write-Host "Notifications configured via action group" -ForegroundColor Green
    } else {
        Write-Host "⚠ No action group configured - no notifications will be sent" -ForegroundColor Yellow
        Write-Host "  To add notifications later, update the alert rule with an action group" -ForegroundColor Gray
    }

    Write-Host ""
    Write-Host "Portal URL:" -ForegroundColor Cyan
    Write-Host "  https://portal.azure.com/#blade/Microsoft_Azure_Monitoring/AzureMonitoringBrowseBlade/alertsV2" -ForegroundColor White

    return $alert

} catch {
    Write-Error "Failed to create metric alert: $_"
    exit 1
}
