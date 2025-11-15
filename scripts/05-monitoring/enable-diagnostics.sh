#!/usr/bin/env bash
# Enables Diagnostic Settings to send metrics & logs to Log Analytics
#
# EXAM NOTE: Diagnostic Settings route platform logs and metrics to destinations
# like Log Analytics, Storage Accounts, or Event Hubs. This is essential for
# monitoring and compliance requirements.
set -euo pipefail

usage() {
  cat <<EOF
Usage: $0 <resource-id> <workspace-id> <setting-name>

Enables diagnostic settings on an Azure resource to send logs and metrics
to a Log Analytics workspace.

Arguments:
  resource-id     Full Azure resource ID to monitor
  workspace-id    Full Log Analytics workspace resource ID
  setting-name    Name for the diagnostic setting

Example:
  $0 "/subscriptions/xxx/resourceGroups/my-rg/providers/Microsoft.Compute/virtualMachines/my-vm" \\
     "/subscriptions/xxx/resourceGroups/my-rg/providers/Microsoft.OperationalInsights/workspaces/my-workspace" \\
     "send-to-log-analytics"

Notes:
  - Enables all available log categories and metrics
  - Idempotent: safe to run multiple times
  - Validates resource and workspace exist before configuration
EOF
  exit 1
}

# Validate argument count
if [ $# -lt 3 ]; then
  usage
fi

RESOURCE_ID="$1"
WORKSPACE_ID="$2"
SETTING_NAME="$3"

# Validate resource ID format
if [[ ! "$RESOURCE_ID" =~ ^/subscriptions/ ]]; then
  echo "Error: Invalid resource ID format. Must start with /subscriptions/" >&2
  echo "Provided: $RESOURCE_ID" >&2
  exit 1
fi

# Validate workspace ID format
if [[ ! "$WORKSPACE_ID" =~ ^/subscriptions/ ]]; then
  echo "Error: Invalid workspace ID format. Must start with /subscriptions/" >&2
  echo "Provided: $WORKSPACE_ID" >&2
  exit 1
fi

echo "Enabling diagnostic settings for Azure resource…"
echo "  Resource: $RESOURCE_ID"
echo "  Workspace: $WORKSPACE_ID"
echo "  Setting Name: $SETTING_NAME"
echo ""

# Check if resource exists
echo "Validating resource exists…"
if ! az resource show --ids "$RESOURCE_ID" &>/dev/null; then
  echo "Error: Resource not found or inaccessible: $RESOURCE_ID" >&2
  exit 1
fi
echo "✓ Resource validated"

# Check if workspace exists
echo "Validating Log Analytics workspace exists…"
if ! az resource show --ids "$WORKSPACE_ID" &>/dev/null; then
  echo "Error: Log Analytics workspace not found or inaccessible: $WORKSPACE_ID" >&2
  exit 1
fi
echo "✓ Workspace validated"

# Check if diagnostic setting already exists
echo "Checking for existing diagnostic settings…"
EXISTING=$(az monitor diagnostic-settings show \
  --resource "$RESOURCE_ID" \
  --name "$SETTING_NAME" 2>/dev/null || echo "")

if [[ -n "$EXISTING" ]]; then
  echo "⚠ Diagnostic setting '$SETTING_NAME' already exists for this resource" >&2
  echo "Deleting existing setting to recreate with current configuration…"
  az monitor diagnostic-settings delete \
    --resource "$RESOURCE_ID" \
    --name "$SETTING_NAME" \
    --output none
fi

# Create diagnostic settings with proper JSON formatting
echo "Creating diagnostic settings…"
az monitor diagnostic-settings create \
  --resource "$RESOURCE_ID" \
  --workspace "$WORKSPACE_ID" \
  --name "$SETTING_NAME" \
  --logs '[
    {
      "category": "AllLogs",
      "enabled": true
    }
  ]' \
  --metrics '[
    {
      "category": "AllMetrics",
      "enabled": true,
      "retentionPolicy": {
        "days": 0,
        "enabled": false
      }
    }
  ]' \
  --output none

echo ""
echo "✓ Diagnostic settings enabled successfully!"
echo ""
echo "Configuration:"
echo "  Logs: All available log categories enabled"
echo "  Metrics: All metrics enabled"
echo "  Retention: Disabled (logs retained per workspace settings)"
echo "  Destination: Log Analytics workspace"
