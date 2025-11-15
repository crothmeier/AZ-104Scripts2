<#
.SYNOPSIS
    Creates an Azure Monitor action group with multiple notification types.

.DESCRIPTION
    Configures action groups for alert notifications supporting:
    - Email notifications
    - SMS messages
    - Voice calls
    - Azure mobile app push notifications
    - Webhooks
    - Logic Apps
    - Azure Functions
    - Automation runbooks

.PARAMETER ActionGroupName
    Name for the action group.

.PARAMETER ResourceGroupName
    Resource group for the action group.

.PARAMETER ShortName
    Short name for SMS notifications (max 12 characters).

.PARAMETER EmailReceivers
    Array of email addresses to notify (e.g., @("admin@contoso.com", "ops@contoso.com")).

.PARAMETER SmsReceivers
    Hashtable of SMS receivers: @{Name="Admin"; CountryCode="1"; PhoneNumber="5551234567"}.

.PARAMETER WebhookUrl
    Webhook URL to call when alert fires.

.PARAMETER Location
    Azure region (default: global).

.PARAMETER Tags
    Resource tags as hashtable.

.EXAMPLE
    # Create action group with email notifications
    ./create-action-group.ps1 `
      -ActionGroupName "production-alerts" `
      -ResourceGroupName "monitoring-rg" `
      -ShortName "ProdAlert" `
      -EmailReceivers @("admin@contoso.com", "ops@contoso.com")

.EXAMPLE
    # Create with email, SMS, and webhook
    ./create-action-group.ps1 `
      -ActionGroupName "critical-alerts" `
      -ResourceGroupName "monitoring-rg" `
      -ShortName "Critical" `
      -EmailReceivers @("oncall@contoso.com") `
      -SmsReceivers @{Name="OnCall"; CountryCode="1"; PhoneNumber="5551234567"} `
      -WebhookUrl "https://myapp.azurewebsites.net/api/alerts"

.NOTES
    EXAM NOTE: Action groups define what actions to take when an alert fires.
    - Can be reused across multiple alert rules
    - Support multiple notification channels
    - Can trigger automation (runbooks, functions, logic apps)
    - Rate limiting applies to prevent notification flooding
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$ActionGroupName,

    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory=$true)]
    [ValidateLength(1,12)]
    [string]$ShortName,

    [Parameter(Mandatory=$false)]
    [string[]]$EmailReceivers = @(),

    [Parameter(Mandatory=$false)]
    [hashtable[]]$SmsReceivers = @(),

    [Parameter(Mandatory=$false)]
    [string]$WebhookUrl,

    [Parameter(Mandatory=$false)]
    [string]$Location = "global",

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

    # Validate at least one receiver is specified
    if ($EmailReceivers.Count -eq 0 -and $SmsReceivers.Count -eq 0 -and [string]::IsNullOrEmpty($WebhookUrl)) {
        throw "At least one receiver type must be specified (Email, SMS, or Webhook)"
    }

    Write-Host "Creating action group…" -ForegroundColor Cyan
    Write-Host "  Name: $ActionGroupName" -ForegroundColor Gray
    Write-Host "  Short Name: $ShortName" -ForegroundColor Gray
    Write-Host "  Resource Group: $ResourceGroupName" -ForegroundColor Gray
    Write-Host ""

    # Ensure resource group exists
    $rg = Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue
    if (-not $rg) {
        Write-Host "Creating resource group '$ResourceGroupName'…"
        $null = New-AzResourceGroup -Name $ResourceGroupName -Location "eastus" -ErrorAction Stop
    }

    # Build receivers array
    $receivers = @()

    # Add email receivers
    if ($EmailReceivers.Count -gt 0) {
        Write-Host "Adding email receivers: $($EmailReceivers.Count)" -ForegroundColor Gray
        for ($i = 0; $i -lt $EmailReceivers.Count; $i++) {
            $email = $EmailReceivers[$i]
            $receiverName = "email$i"

            $receivers += New-AzActionGroupReceiver `
                -Name $receiverName `
                -EmailReceiver `
                -EmailAddress $email `
                -ErrorAction Stop

            Write-Host "  ✓ Added email: $email" -ForegroundColor Green
        }
    }

    # Add SMS receivers
    if ($SmsReceivers.Count -gt 0) {
        Write-Host "Adding SMS receivers: $($SmsReceivers.Count)" -ForegroundColor Gray
        foreach ($sms in $SmsReceivers) {
            if (-not $sms.ContainsKey('Name') -or -not $sms.ContainsKey('CountryCode') -or -not $sms.ContainsKey('PhoneNumber')) {
                Write-Warning "Skipping invalid SMS receiver (missing Name, CountryCode, or PhoneNumber)"
                continue
            }

            $receivers += New-AzActionGroupReceiver `
                -Name $sms.Name `
                -SmsReceiver `
                -CountryCode $sms.CountryCode `
                -PhoneNumber $sms.PhoneNumber `
                -ErrorAction Stop

            Write-Host "  ✓ Added SMS: +$($sms.CountryCode) $($sms.PhoneNumber)" -ForegroundColor Green
        }
    }

    # Add webhook receiver
    if (-not [string]::IsNullOrEmpty($WebhookUrl)) {
        Write-Host "Adding webhook receiver" -ForegroundColor Gray

        # Validate URL format
        if ($WebhookUrl -notmatch '^https?://') {
            throw "Webhook URL must start with http:// or https://"
        }

        $receivers += New-AzActionGroupReceiver `
            -Name "webhook" `
            -WebhookReceiver `
            -ServiceUri $WebhookUrl `
            -ErrorAction Stop

        Write-Host "  ✓ Added webhook: $WebhookUrl" -ForegroundColor Green
    }

    # Check if action group already exists
    $existingActionGroup = Get-AzActionGroup -ResourceGroupName $ResourceGroupName -Name $ActionGroupName -ErrorAction SilentlyContinue

    if ($existingActionGroup) {
        Write-Host "⚠ Action group '$ActionGroupName' already exists, updating…" -ForegroundColor Yellow

        Set-AzActionGroup `
            -ResourceGroupName $ResourceGroupName `
            -Name $ActionGroupName `
            -ShortName $ShortName `
            -Receiver $receivers `
            -Tag $Tags `
            -ErrorAction Stop | Out-Null

        Write-Host "✓ Action group updated" -ForegroundColor Green
    } else {
        # Create new action group
        Write-Host "Creating action group…"

        Set-AzActionGroup `
            -ResourceGroupName $ResourceGroupName `
            -Name $ActionGroupName `
            -ShortName $ShortName `
            -Receiver $receivers `
            -Tag $Tags `
            -ErrorAction Stop | Out-Null

        Write-Host "✓ Action group created" -ForegroundColor Green
    }

    # Retrieve the created/updated action group
    $actionGroup = Get-AzActionGroup -ResourceGroupName $ResourceGroupName -Name $ActionGroupName

    # Display action group information
    Write-Host ""
    Write-Host "Action Group Details:" -ForegroundColor Cyan
    Write-Host "  Name: $($actionGroup.Name)" -ForegroundColor Gray
    Write-Host "  Resource ID: $($actionGroup.Id)" -ForegroundColor Gray
    Write-Host "  Short Name: $($actionGroup.GroupShortName)" -ForegroundColor Gray
    Write-Host "  Enabled: $($actionGroup.Enabled)" -ForegroundColor Gray
    Write-Host ""

    Write-Host "Configured Receivers:" -ForegroundColor Cyan

    # Count receivers by type
    $emailCount = ($actionGroup.EmailReceivers | Measure-Object).Count
    $smsCount = ($actionGroup.SmsReceivers | Measure-Object).Count
    $webhookCount = ($actionGroup.WebhookReceivers | Measure-Object).Count

    Write-Host "  Email: $emailCount" -ForegroundColor Gray
    if ($emailCount -gt 0) {
        foreach ($receiver in $actionGroup.EmailReceivers) {
            Write-Host "    - $($receiver.EmailAddress)" -ForegroundColor Gray
        }
    }

    Write-Host "  SMS: $smsCount" -ForegroundColor Gray
    if ($smsCount -gt 0) {
        foreach ($receiver in $actionGroup.SmsReceivers) {
            Write-Host "    - +$($receiver.CountryCode) $($receiver.PhoneNumber)" -ForegroundColor Gray
        }
    }

    Write-Host "  Webhook: $webhookCount" -ForegroundColor Gray
    if ($webhookCount -gt 0) {
        foreach ($receiver in $actionGroup.WebhookReceivers) {
            Write-Host "    - $($receiver.ServiceUri)" -ForegroundColor Gray
        }
    }

    Write-Host ""
    Write-Host "Usage:" -ForegroundColor Yellow
    Write-Host "  Use this action group ID in alert rules to trigger notifications:" -ForegroundColor Gray
    Write-Host "  $($actionGroup.Id)" -ForegroundColor White
    Write-Host ""

    Write-Host "Portal URL:" -ForegroundColor Cyan
    Write-Host "  https://portal.azure.com/#blade/Microsoft_Azure_Monitoring/AzureMonitoringBrowseBlade/actionGroups" -ForegroundColor White
    Write-Host ""

    Write-Host "✓ Action group ready!" -ForegroundColor Green

    return $actionGroup

} catch {
    Write-Error "Failed to create action group: $_"
    exit 1
}
