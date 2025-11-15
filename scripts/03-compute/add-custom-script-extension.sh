#!/usr/bin/env bash
# Adds a Custom Script Extension to an existing VM
set -euo pipefail

# Usage information
usage() {
  cat <<EOF
Usage: $0 <resource-group> <vm-name> <script-url>

Deploys a Custom Script Extension to an Azure VM to execute a bash script.

Arguments:
  resource-group    Azure resource group containing the VM
  vm-name          Name of the virtual machine
  script-url       HTTPS URL to the bash script to execute

Example:
  $0 my-rg my-vm https://raw.githubusercontent.com/user/repo/main/setup.sh
EOF
  exit 1
}

# Validate argument count
if [ $# -lt 3 ]; then
  usage
fi

RG="$1"
VM_NAME="$2"
SCRIPT_URL="$3"

# Validate URL format (must be HTTPS for security)
if [[ ! "$SCRIPT_URL" =~ ^https:// ]]; then
  echo "Error: Script URL must use HTTPS protocol for security" >&2
  echo "Provided URL: $SCRIPT_URL" >&2
  exit 1
fi

# Extract script filename (safely)
SCRIPT_FILE=$(basename "$SCRIPT_URL" | sed 's/[^a-zA-Z0-9._-]/_/g')

# Validate extracted filename
if [[ -z "$SCRIPT_FILE" ]]; then
  echo "Error: Could not extract valid filename from URL" >&2
  exit 1
fi

echo "Deploying Custom Script Extension to VM '$VM_NAME' in resource group '$RG'..."
echo "  Script URL: $SCRIPT_URL"
echo "  Script file: $SCRIPT_FILE"

# Use --settings parameter with proper JSON file to avoid injection
# Create temporary JSON settings file for safe parameter passing
SETTINGS_FILE=$(mktemp)
trap 'rm -f "$SETTINGS_FILE"' EXIT

cat > "$SETTINGS_FILE" <<EOF
{
  "fileUris": ["$SCRIPT_URL"],
  "commandToExecute": "bash $SCRIPT_FILE"
}
EOF

# Deploy the extension
az vm extension set \
  --publisher Microsoft.Azure.Extensions \
  --name CustomScript \
  --version 2.1 \
  --resource-group "$RG" \
  --vm-name "$VM_NAME" \
  --settings "@$SETTINGS_FILE"

echo "✓ Custom Script Extension deployed successfully."
