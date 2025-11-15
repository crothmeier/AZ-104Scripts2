<#
.SYNOPSIS
    Creates a baseline Conditional Access policy requiring MFA for all users.

.DESCRIPTION
    Deploys a Conditional Access policy that enforces Multi-Factor Authentication (MFA)
    for all users when accessing cloud apps from untrusted locations.

.PARAMETER PolicyName
    Display name for the Conditional Access policy (default: "Baseline - Require MFA").

.PARAMETER State
    Policy state: enabled, disabled, or enabledForReportingButNotEnforced (default: enabledForReportingButNotEnforced for safety).

.PARAMETER ExcludeUsers
    Array of user UPNs or object IDs to exclude from the policy (e.g., break-glass accounts).

.EXAMPLE
    ./conditional-access-policy.ps1 -PolicyName "Require MFA" -State "enabledForReportingButNotEnforced"

.EXAMPLE
    ./conditional-access-policy.ps1 -PolicyName "Require MFA" -State "enabled" -ExcludeUsers @("breakglass@contoso.com")

.NOTES
    EXAM NOTE: Conditional Access policies are the primary method for enforcing access controls.
    Always test in report-only mode first, and exclude break-glass accounts to prevent lockout.
    Requires Microsoft.Graph.Identity.SignIns module.
#>

param(
    [Parameter(Mandatory=$false)]
    [string]$PolicyName = "Baseline - Require MFA",

    [Parameter(Mandatory=$false)]
    [ValidateSet("enabled", "disabled", "enabledForReportingButNotEnforced")]
    [string]$State = "enabledForReportingButNotEnforced",

    [Parameter(Mandatory=$false)]
    [string[]]$ExcludeUsers = @()
)

try {
    Write-Host "Creating Conditional Access Policy…" -ForegroundColor Cyan
    Write-Host "  Policy Name: $PolicyName" -ForegroundColor Gray
    Write-Host "  State: $State" -ForegroundColor Gray

    if ($State -eq "enabled") {
        Write-Warning "Policy will be ENABLED immediately. Ensure you have break-glass accounts excluded!"
    }

    # Check for required module
    if (-not (Get-Module -ListAvailable -Name Microsoft.Graph.Identity.SignIns)) {
        throw "Required module 'Microsoft.Graph.Identity.SignIns' not found. Install with: Install-Module Microsoft.Graph.Identity.SignIns"
    }

    Import-Module Microsoft.Graph.Identity.SignIns -ErrorAction Stop

    # Check if already connected
    $context = Get-MgContext -ErrorAction SilentlyContinue
    if (-not $context -or $context.Scopes -notcontains "Policy.ReadWrite.ConditionalAccess") {
        Write-Host "Connecting to Microsoft Graph…" -ForegroundColor Yellow
        Connect-MgGraph -Scopes "Policy.ReadWrite.ConditionalAccess", "Directory.Read.All" -ErrorAction Stop
    }

    # Check if policy with same name already exists
    $existingPolicy = Get-MgIdentityConditionalAccessPolicy -Filter "displayName eq '$PolicyName'" -ErrorAction SilentlyContinue
    if ($existingPolicy) {
        Write-Warning "A Conditional Access policy named '$PolicyName' already exists (ID: $($existingPolicy.Id))"
        $response = Read-Host "Do you want to continue and create a duplicate? (yes/no)"
        if ($response -ne "yes") {
            Write-Host "Operation cancelled." -ForegroundColor Yellow
            exit 0
        }
    }

    # Build exclude users list
    $excludeUsersList = @()
    if ($ExcludeUsers.Count -gt 0) {
        Write-Host "  Excluded users:" -ForegroundColor Gray
        foreach ($user in $ExcludeUsers) {
            # Try to resolve user to get object ID
            try {
                $userObj = Get-MgUser -Filter "userPrincipalName eq '$user' or id eq '$user'" -ErrorAction Stop
                if ($userObj) {
                    $excludeUsersList += $userObj.Id
                    Write-Host "    - $($userObj.UserPrincipalName) ($($userObj.Id))" -ForegroundColor Gray
                }
            } catch {
                Write-Warning "Could not resolve user: $user"
            }
        }
    }

    # Build policy configuration
    $conditions = @{
        users = @{
            includeUsers = @("All")
            excludeUsers = $excludeUsersList
        }
        applications = @{
            includeApplications = @("All")
        }
    }

    $grantControls = @{
        operator = "OR"
        builtInControls = @("mfa")
    }

    $policy = @{
        displayName = $PolicyName
        state = $State
        conditions = $conditions
        grantControls = $grantControls
    }

    # Create the policy
    Write-Host "Creating Conditional Access policy…"
    $result = New-MgIdentityConditionalAccessPolicy -BodyParameter $policy -ErrorAction Stop

    Write-Host "✓ Conditional Access policy created successfully!" -ForegroundColor Green
    Write-Host "  Policy ID: $($result.Id)" -ForegroundColor Gray
    Write-Host "  Display Name: $($result.DisplayName)" -ForegroundColor Gray
    Write-Host "  State: $($result.State)" -ForegroundColor Gray
    Write-Host ""

    if ($State -eq "enabledForReportingButNotEnforced") {
        Write-Host "ℹ Policy is in report-only mode. Review sign-in logs before enabling enforcement." -ForegroundColor Cyan
        Write-Host "  To enable: Update-MgIdentityConditionalAccessPolicy -ConditionalAccessPolicyId $($result.Id) -State 'enabled'" -ForegroundColor Gray
    }

} catch {
    Write-Error "Failed to create Conditional Access policy: $_"
    exit 1
}
