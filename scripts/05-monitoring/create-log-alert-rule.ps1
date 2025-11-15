<#
.SYNOPSIS
    Creates a Log Analytics alert rule for VM deletion events.

.DESCRIPTION
    Configures a scheduled query rule that triggers when virtual machines are deleted.
    Sends notifications via email to specified recipients.

.PARAMETER Rg
    Resource group for the alert rule.

.PARAMETER AlertName
    Name for the alert rule.

.PARAMETER WorkspaceId
    Resource ID of the Log Analytics workspace to query.

.PARAMETER EmailAddresses
    Array of email addresses to notify when alert triggers.

.PARAMETER Location
    Azure region for the alert rule (default: eastus).

.PARAMETER FrequencyMinutes
    How often to evaluate the query (default: 5 minutes).

.PARAMETER WindowMinutes
    Time window for the query (default: 5 minutes).

.EXAMPLE
    ./create-log-alert-rule.ps1 -Rg "monitoring-rg" -AlertName "vm-deletion-alert" `
        -WorkspaceId "/subscriptions/.../resourceGroups/.../providers/Microsoft.OperationalInsights/workspaces/my-workspace" `
        -EmailAddresses @("admin@contoso.com", "ops@contoso.com")

.NOTES
    EXAM NOTE: Log Analytics alerts use KQL queries to monitor Azure Activity logs.
    Alerts are evaluated on a schedule and can trigger action groups for notifications.
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$Rg,

    [Parameter(Mandatory=$true)]
    [string]$AlertName,

    [Parameter(Mandatory=$true)]
    [string]$WorkspaceId,

    [Parameter(Mandatory=$true)]
    [string[]]$EmailAddresses,

    [Parameter(Mandatory=$false)]
    [string]$Location = "eastus",

    [Parameter(Mandatory=$false)]
    [ValidateRange(1,1440)]
    [int]$FrequencyMinutes = 5,

    [Parameter(Mandatory=$false)]
    [ValidateRange(1,2880)]
    [int]$WindowMinutes = 5
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    Write-Host "Creating Log Analytics alert rule…" -ForegroundColor Cyan
    Write-Host "  Alert Name: $AlertName" -ForegroundColor Gray
    Write-Host "  Resource Group: $Rg" -ForegroundColor Gray
    Write-Host "  Location: $Location" -ForegroundColor Gray
    Write-Host "  Email Recipients: $($EmailAddresses -join ', ')" -ForegroundColor Gray
    Write-Host ""

    # Ensure resource group exists
    $rgExists = Get-AzResourceGroup -Name $Rg -ErrorAction SilentlyContinue
    if (-not $rgExists) {
        Write-Host "Creating resource group '$Rg'…"
        $null = New-AzResourceGroup -Name $Rg -Location $Location -ErrorAction Stop
    }

    # Check if action group already exists
    $actionGroupName = "${AlertName}-ag"
    $existingActionGroup = Get-AzActionGroup -ResourceGroupName $Rg -Name $actionGroupName -ErrorAction SilentlyContinue

    if ($existingActionGroup) {
        Write-Host "Action group '$actionGroupName' already exists, using existing" -ForegroundColor Yellow
        $actionGroup = $existingActionGroup
    } else {
        # Create email receivers
        Write-Host "Creating action group with email receivers…"
        $emailReceivers = @()
        for ($i = 0; $i -lt $EmailAddresses.Count; $i++) {
            $emailReceivers += New-AzActionGroupReceiver `
                -Name "email$i" `
                -EmailReceiver `
                -EmailAddress $EmailAddresses[$i] `
                -ErrorAction Stop
        }

        # Create action group
        $actionGroup = Set-AzActionGroup `
            -ResourceGroupName $Rg `
            -Name $actionGroupName `
            -ShortName "VMDelAlert" `
            -Receiver $emailReceivers `
            -ErrorAction Stop

        Write-Host "✓ Action group created: $actionGroupName" -ForegroundColor Green
    }

    # Define KQL query
    $query = @"
AzureActivity
| where OperationNameValue == 'MICROSOFT.COMPUTE/VIRTUALMACHINES/DELETE'
| where ActivityStatusValue == 'Success'
| project TimeGenerated, Caller, ResourceGroup, ResourceId, OperationNameValue
"@

    Write-Host "Creating scheduled query rule…"

    # Check if alert rule already exists
    $existingAlert = Get-AzScheduledQueryRule -ResourceGroupName $Rg -Name $AlertName -ErrorAction SilentlyContinue
    if ($existingAlert) {
        Write-Host "Alert rule '$AlertName' already exists. Removing and recreating…" -ForegroundColor Yellow
        Remove-AzScheduledQueryRule -ResourceGroupName $Rg -Name $AlertName -ErrorAction Stop
    }

    # Create the scheduled query rule
    $condition = New-AzScheduledQueryRuleCondition `
        -Query $query `
        -TimeAggregation "Count" `
        -Operator "GreaterThan" `
        -Threshold 0 `
        -ErrorAction Stop

    $actionGroupId = New-AzScheduledQueryRuleAznsActionGroup `
        -ActionGroup $actionGroup.Id `
        -EmailSubject "Alert: Virtual Machine Deleted" `
        -ErrorAction Stop

    $null = New-AzScheduledQueryRule `
        -ResourceGroupName $Rg `
        -Location $Location `
        -Name $AlertName `
        -DisplayName $AlertName `
        -Description "Triggers when a virtual machine is deleted in Azure" `
        -Severity 2 `
        -Enabled `
        -EvaluationFrequency ([TimeSpan]::FromMinutes($FrequencyMinutes)) `
        -WindowSize ([TimeSpan]::FromMinutes($WindowMinutes)) `
        -Scope $WorkspaceId `
        -TargetResourceType "Microsoft.OperationalInsights/workspaces" `
        -Condition $condition `
        -Action $actionGroupId `
        -ErrorAction Stop

    Write-Host "✓ Log Analytics alert rule created successfully!" -ForegroundColor Green
    Write-Host ""
    Write-Host "Alert Configuration:" -ForegroundColor Cyan
    Write-Host "  Trigger: Virtual machine deletion (successful)" -ForegroundColor Gray
    Write-Host "  Evaluation: Every $FrequencyMinutes minute(s)" -ForegroundColor Gray
    Write-Host "  Time Window: Last $WindowMinutes minute(s)" -ForegroundColor Gray
    Write-Host "  Severity: Warning (2)" -ForegroundColor Gray
    Write-Host "  Recipients: $($EmailAddresses.Count) email address(es)" -ForegroundColor Gray

} catch {
    Write-Error "Failed to create log alert rule: $_"
    exit 1
}
