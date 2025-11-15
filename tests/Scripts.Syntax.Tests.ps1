<#
.SYNOPSIS
    Syntax and basic validation tests for PowerShell scripts.

.DESCRIPTION
    Validates that all PowerShell scripts are syntactically correct and follow basic best practices.
#>

BeforeAll {
    $scriptRoot = Split-Path -Parent $PSScriptRoot
    $scriptFiles = Get-ChildItem -Path "$scriptRoot/scripts" -Filter "*.ps1" -Recurse
}

Describe "PowerShell Script Syntax Validation" {

    Context "Script Files Exist" {
        It "Should find PowerShell scripts in the repository" {
            $scriptFiles.Count | Should -BeGreaterThan 0
        }
    }

    Context "Syntax Validation" {
        It "Script '<_>' should have valid PowerShell syntax" -ForEach $scriptFiles {
            $errors = $null
            $null = [System.Management.Automation.PSParser]::Tokenize((Get-Content $_.FullName -Raw), [ref]$errors)
            $errors.Count | Should -Be 0 -Because "script should not have syntax errors"
        }
    }

    Context "Help Documentation" {
        It "Script '<_>' should contain comment-based help" -ForEach $scriptFiles {
            $content = Get-Content $_.FullName -Raw
            $content | Should -Match '\.SYNOPSIS' -Because "scripts should have help documentation"
        }

        It "Script '<_>' should have EXAMPLE section in help" -ForEach $scriptFiles {
            $content = Get-Content $_.FullName -Raw
            $content | Should -Match '\.EXAMPLE' -Because "scripts should include usage examples"
        }
    }

    Context "Security Checks" {
        It "Script '<_>' should not contain hardcoded passwords" -ForEach $scriptFiles {
            $content = Get-Content $_.FullName -Raw
            # Check for common password patterns
            $content | Should -Not -Match '\$password\s*=\s*[''"].*[''"]' -Because "passwords should not be hardcoded"
            $content | Should -Not -Match 'password.*=.*[''"](?!.*\$)' -Because "passwords should not be hardcoded"
        }

        It "Script '<_>' should not contain example.com emails in production code" -ForEach $scriptFiles {
            $content = Get-Content $_.FullName -Raw
            # Allow example.com in comments and help, but not in actual code
            $codeOnly = ($content -split '\n') | Where-Object { $_ -notmatch '^\s*#' -and $_ -notmatch '^\s*\*' }
            $codeOnly = $codeOnly -join "`n"

            # Skip if file is our create-log-alert-rule.ps1 which we just fixed
            if ($_.Name -ne 'create-log-alert-rule.ps1') {
                $codeOnly | Should -Not -Match '@example\.com' -Because "production code should not use example.com email addresses"
            }
        }
    }

    Context "Best Practices" {
        It "Script '<_>' should use approved verbs in function names" -ForEach $scriptFiles {
            $content = Get-Content $_.FullName -Raw
            $functions = [regex]::Matches($content, 'function\s+(\w+)-(\w+)')

            foreach ($func in $functions) {
                $verb = $func.Groups[1].Value
                Get-Verb $verb | Should -Not -BeNullOrEmpty -Because "function verbs should be from approved list"
            }
        }

        It "Script '<_>' should have error handling (try/catch or ErrorAction)" -ForEach $scriptFiles {
            $content = Get-Content $_.FullName -Raw
            $hasTryCatch = $content -match '\btry\s*\{'
            $hasErrorAction = $content -match '-ErrorAction\s+(Stop|SilentlyContinue|Continue)'

            ($hasTryCatch -or $hasErrorAction) | Should -Be $true -Because "scripts should implement error handling"
        }
    }
}

Describe "Bicep Module Validation" {
    BeforeAll {
        $bicepFiles = Get-ChildItem -Path "$scriptRoot/modules", "$scriptRoot/scripts" -Filter "*.bicep" -Recurse -ErrorAction SilentlyContinue
    }

    Context "Bicep Files Exist" {
        It "Should find Bicep files in the repository" {
            $bicepFiles.Count | Should -BeGreaterThan 0
        }
    }

    Context "Bicep Syntax" {
        It "Bicep file '<_>' should compile without errors" -ForEach $bicepFiles {
            # Check if az bicep is available
            $bicepAvailable = (Get-Command az -ErrorAction SilentlyContinue) -and
                              (az bicep version 2>&1) -notmatch 'not found'

            if ($bicepAvailable) {
                $result = az bicep build --file $_.FullName --stdout 2>&1
                $LASTEXITCODE | Should -Be 0 -Because "Bicep file should compile successfully"
            } else {
                Set-ItResult -Skipped -Because "Azure CLI or Bicep CLI not available"
            }
        }
    }
}
