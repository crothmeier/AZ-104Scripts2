<#
.SYNOPSIS
    Activates an eligible Azure role assignment using Privileged Identity Management (PIM).

.DESCRIPTION
    This script requests activation of an eligible role assignment through PIM.
    The user must already have an eligible assignment for the role.

.PARAMETER RoleName
    The role (e.g. 'User Access Administrator') to activate.

.PARAMETER SubscriptionId
    Subscription scope for activation.

.PARAMETER Justification
    Business justification for the activation (required by PIM).

.PARAMETER DurationInHours
    Duration for the activation (default: 4 hours, max: 8 hours).

.EXAMPLE
    ./enable-pim.ps1 -RoleName 'User Access Administrator' -SubscriptionId '00000000-0000-0000-0000-000000000000' -Justification 'Emergency access for incident response'

.NOTES
    Requires Microsoft.Graph.Identity.Governance module.
    User must have an eligible role assignment configured in PIM.
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$RoleName,

    [Parameter(Mandatory=$true)]
    [string]$SubscriptionId,

    [Parameter(Mandatory=$true)]
    [string]$Justification,

    [Parameter(Mandatory=$false)]
    [ValidateRange(1,8)]
    [int]$DurationInHours = 4
)

try {
    # Check if already connected to Azure
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context) {
        Write-Host "Connecting to Azure…" -ForegroundColor Yellow
        Connect-AzAccount -ErrorAction Stop | Out-Null
    }

    Select-AzSubscription -SubscriptionId $SubscriptionId -ErrorAction Stop | Out-Null

    # Get role definition
    $role = Get-AzRoleDefinition -Name $RoleName -ErrorAction Stop
    if (-not $role) {
        throw "Role '$RoleName' not found."
    }

    # Connect to Microsoft Graph (required for PIM operations)
    Write-Host "Connecting to Microsoft Graph for PIM operations…" -ForegroundColor Yellow
    $mgModules = @('Microsoft.Graph.Authentication', 'Microsoft.Graph.Identity.Governance')
    foreach ($module in $mgModules) {
        if (-not (Get-Module -ListAvailable -Name $module)) {
            throw "Required module '$module' not found. Install with: Install-Module $module"
        }
    }

    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
    Import-Module Microsoft.Graph.Identity.Governance -ErrorAction Stop

    Connect-MgGraph -Scopes "RoleAssignmentSchedule.ReadWrite.Directory" -ErrorAction Stop

    # Get current user
    $currentUser = Get-AzADUser -SignedIn -ErrorAction Stop

    # Build resource scope
    $resourceScope = "/subscriptions/$SubscriptionId"

    # Calculate expiration
    $startTime = Get-Date
    $expirationTime = $startTime.AddHours($DurationInHours)

    Write-Host "Requesting PIM activation for role '$RoleName'…" -ForegroundColor Cyan
    Write-Host "  Principal: $($currentUser.UserPrincipalName)" -ForegroundColor Gray
    Write-Host "  Scope: $resourceScope" -ForegroundColor Gray
    Write-Host "  Duration: $DurationInHours hours" -ForegroundColor Gray
    Write-Host "  Justification: $Justification" -ForegroundColor Gray

    # Create PIM activation request
    $params = @{
        Action = "selfActivate"
        PrincipalId = $currentUser.Id
        RoleDefinitionId = $role.Id
        DirectoryScopeId = $resourceScope
        Justification = $Justification
        ScheduleInfo = @{
            StartDateTime = $startTime
            Expiration = @{
                Type = "AfterDuration"
                Duration = "PT$($DurationInHours)H"
            }
        }
    }

    $request = New-MgRoleManagementDirectoryRoleAssignmentScheduleRequest -BodyParameter $params -ErrorAction Stop

    Write-Host "✓ PIM activation request submitted successfully." -ForegroundColor Green
    Write-Host "  Request ID: $($request.Id)" -ForegroundColor Gray
    Write-Host "  Status: $($request.Status)" -ForegroundColor Gray
    Write-Host "  Expires: $expirationTime" -ForegroundColor Gray

} catch {
    Write-Error "Failed to activate PIM role: $_"
    exit 1
}
