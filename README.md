# AZ-104 Advanced Scripts

**Purpose**
This repository contains production-ready automation artifacts that cover the **AZ-104: Microsoft Azure Administrator** exam objectives.
These scripts are:
- **Idempotent**: Safe to run multiple times
- **Secure**: No hardcoded secrets, proper error handling
- **Production-focused**: Real-world scenarios, not basic demos
- **Well-documented**: Comment-based help and usage examples
- **Tested**: Automated validation via CI/CD

## Recent Improvements (v2.0)

### Security & Quality Fixes
- ✅ Fixed PIM activation to use proper Microsoft Graph API (no longer creates permanent assignments)
- ✅ Fixed command injection vulnerability in custom script extension deployment
- ✅ Removed hardcoded credentials from all scripts
- ✅ Added comprehensive error handling with try/catch blocks
- ✅ Implemented proper authentication context checking (no forced interactive logins)

### Enhanced Scripts
- ✅ All PowerShell scripts now include detailed comment-based help
- ✅ Bash scripts have proper parameter validation and usage documentation
- ✅ Scripts are now idempotent and check for existing resources
- ✅ Added security validations (HTTPS-only, input sanitization)

### Updated Bicep Modules
- ✅ API versions updated to 2023+ across all modules
- ✅ Added missing parameters (admin credentials, OS disks, subnets)
- ✅ Fixed VNet references (now use existing resources correctly)
- ✅ Enhanced with tags, validation decorators, and comprehensive outputs

### Testing & CI/CD
- ✅ Added Pester test framework with syntax and security tests
- ✅ PSScriptAnalyzer configuration for code quality enforcement
- ✅ Enhanced GitHub Actions pipeline with parallel validation jobs
- ✅ Security scanning for hardcoded secrets and credentials

## Prerequisites

### Required
* **Azure CLI** ≥ 2.59 (includes Bicep CLI ≥ 0.26)
* **Az PowerShell** ≥ 11.0
* **Azure permissions**: Owner or (Contributor + User Access Administrator)

### For Identity Scripts
* **Microsoft Graph PowerShell** modules:
  ```powershell
  Install-Module Microsoft.Graph.Authentication -Force
  Install-Module Microsoft.Graph.Identity.Governance -Force
  Install-Module Microsoft.Graph.Identity.SignIns -Force
  ```

### For Testing (Optional)
* **Pester** ≥ 5.0: `Install-Module Pester -Force`
* **shellcheck** (for bash validation): `apt-get install shellcheck`

## Repository Layout

```
.
├── scripts/
│   ├── 01-identity/           # PIM, Conditional Access
│   ├── 02-networking/         # VNet peering, Private Endpoints, App Gateway
│   ├── 03-compute/            # VMSS autoscale, Custom Script Extensions
│   ├── 04-storage/            # Backup, lifecycle policies, private endpoints
│   ├── 05-monitoring/         # Diagnostics, Log Analytics alerts
│   └── generate-gap-report.sh # Coverage analysis tool
├── modules/                   # Reusable Bicep modules
│   ├── vnet.bicep            # Virtual Network with subnets
│   ├── vmss.bicep            # VM Scale Set (production-ready)
│   └── storage-private-endpoint.bicep  # Storage with Private Endpoint
├── tests/                     # Pester and validation tests
├── exam-topics/              # Exam objective mapping and gap analysis
├── pipelines/                # CI/CD workflows
│   └── github-actions-ci.yml
└── .pssa-settings.psd1       # PSScriptAnalyzer configuration
```

## Quick Start Examples

### Identity & Governance

```powershell
# Activate PIM role (proper implementation)
./scripts/01-identity/enable-pim.ps1 `
  -RoleName "User Access Administrator" `
  -SubscriptionId "00000000-0000-0000-0000-000000000000" `
  -Justification "Emergency VM access required"

# Create Conditional Access policy (report-only mode)
./scripts/01-identity/conditional-access-policy.ps1 `
  -PolicyName "Require MFA" `
  -State "enabledForReportingButNotEnforced" `
  -ExcludeUsers @("breakglass@contoso.com")
```

### Networking

```bash
# Create hub-spoke VNet peering (idempotent)
./scripts/02-networking/create-vnet-peering.sh \
  -s hub-vnet -d spoke-vnet -g network-rg -l eastus

# Deploy storage account with private endpoint
./scripts/02-networking/create-storage-private-endpoint.sh \
  -g my-rg -s mystorageacct -v my-vnet -n pe-subnet -l eastus
```

### Compute

```powershell
# Deploy VMSS with autoscale
./scripts/03-compute/vmss-autoscale.ps1 `
  -VmssName "web-vmss" `
  -Rg "compute-rg" `
  -MinInstances 2 `
  -MaxInstances 10
```

### Storage

```powershell
# Enable Azure Files backup for all shares
./scripts/04-storage/enable-azfiles-backup.ps1 `
  -StorageAccountName "mystorageacct" `
  -ResourceGroupName "storage-rg" `
  -VaultName "backup-vault"
```

### Monitoring

```bash
# Enable diagnostics for a VM
./scripts/05-monitoring/enable-diagnostics.sh \
  "/subscriptions/.../virtualMachines/my-vm" \
  "/subscriptions/.../workspaces/my-workspace" \
  "send-to-log-analytics"
```

```powershell
# Create VM deletion alert
./scripts/05-monitoring/create-log-alert-rule.ps1 `
  -Rg "monitoring-rg" `
  -AlertName "vm-deletion-alert" `
  -WorkspaceId "/subscriptions/.../workspaces/my-workspace" `
  -EmailAddresses @("admin@contoso.com", "ops@contoso.com")
```

## Bicep Module Usage

```bash
# Deploy VNet with multiple subnets
az deployment group create \
  --resource-group network-rg \
  --template-file modules/vnet.bicep \
  --parameters name=my-vnet \
               subnets='[{"name":"web","addressPrefix":"10.0.1.0/24"},{"name":"data","addressPrefix":"10.0.2.0/24"}]'

# Deploy VMSS
az deployment group create \
  --resource-group compute-rg \
  --template-file modules/vmss.bicep \
  --parameters name=web-vmss \
               subnetId="/subscriptions/.../subnets/web" \
               adminUsername=azureuser \
               adminPasswordOrKey='ssh-rsa AAAAB3...' \
               authenticationType=sshPublicKey
```

## Testing

### Run All Tests
```powershell
# Install Pester
Install-Module -Name Pester -Force -SkipPublisherCheck

# Run tests
Invoke-Pester -Path ./tests
```

### Validate Bicep
```bash
# Validate all modules
find modules -name '*.bicep' -exec az bicep build --file {} --stdout \;

# Lint specific file
az bicep lint --file modules/vnet.bicep
```

### Check Shell Scripts
```bash
shellcheck scripts/**/*.sh
```

## Coverage Map

| Exam Domain | Weight | Status | Scripts | Notes |
|------------|--------|--------|---------|-------|
| Identity & Governance | 20-25% | ✅ Complete | 2 | PIM, Conditional Access |
| Networking | 25-30% | ✅ Complete | 4 | VNets, Peering, Private Endpoints, App Gateway |
| Compute | 20-25% | ✅ Complete | 3 | VMSS, Autoscale, Extensions |
| Storage | 15-20% | ✅ Nearly Complete | 7 | Backup, Lifecycle, Firewall, SAS, Versioning, Private Endpoints |
| Monitoring | 10-15% | ✅ Nearly Complete | 8 | Diagnostics, Metrics/Log Alerts, Action Groups, Budgets, NSG Flows, Workspaces |

**Total Scripts:** 24 production-ready automation scripts + 4 Bicep modules

See `exam-topics/*/gaps.md` for detailed coverage analysis and remaining items.

## Contributing

1. All scripts must pass CI validation (PSScriptAnalyzer, Pester, shellcheck)
2. Follow existing patterns: error handling, parameter validation, help documentation
3. Update tests when adding new scripts
4. Run `./scripts/generate-gap-report.sh` to check coverage

## Security Notes

- **Never commit secrets**: Use Azure Key Vault or environment variables
- **Test in non-production**: All scripts modify Azure resources
- **Review before running**: Scripts use provided credentials and permissions
- **PIM best practices**: Always use justification and minimal time windows
- **Conditional Access**: Test policies in report-only mode first

## License

MIT

## Support

For issues or questions:
- Check script help: `Get-Help ./script.ps1 -Full`
- Review exam topic gaps: `./scripts/generate-gap-report.sh`
- File an issue with the repository maintainer
