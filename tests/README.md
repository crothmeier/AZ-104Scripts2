# AZ-104 Scripts Tests

This directory contains automated tests for the Azure administration scripts.

## Test Framework

- **PowerShell**: Pester v5.x
- **Bash**: bats-core (planned)
- **Bicep**: Built-in bicep build validation

## Running Tests

### PowerShell Tests

```powershell
# Install Pester if not already installed
Install-Module -Name Pester -Force -SkipPublisherCheck

# Run all tests
Invoke-Pester -Path ./tests

# Run specific test file
Invoke-Pester -Path ./tests/Identity.Tests.ps1
```

### Bicep Validation

```bash
# Validate all Bicep modules
find modules -name '*.bicep' -exec az bicep build --file {} --stdout \;
```

## Test Categories

1. **Syntax Tests**: Verify scripts are syntactically correct
2. **Parameter Tests**: Validate required parameters are defined
3. **Security Tests**: Check for hardcoded credentials, insecure patterns
4. **Integration Tests**: Test actual Azure resource deployment (requires Azure subscription)

## Adding New Tests

When adding new scripts, create corresponding test files:
- PowerShell scripts: `tests/<domain>.Tests.ps1`
- Bash scripts: `tests/<domain>.Tests.sh` (using bats)
- Bicep modules: Validated automatically by CI pipeline
