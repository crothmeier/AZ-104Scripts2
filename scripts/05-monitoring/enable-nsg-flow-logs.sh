#!/usr/bin/env bash
# Enables NSG Flow Logs for network traffic analysis
#
# EXAM NOTE: NSG Flow Logs capture information about IP traffic flowing through NSGs.
# - Version 1: Basic flow information
# - Version 2: Adds flow state and throughput information
# - Required for Network Watcher traffic analytics
# - Data stored in Azure Storage Account

set -euo pipefail

usage() {
  cat <<EOF
Usage: $0 -n NSG_NAME -g NSG_RESOURCE_GROUP -s STORAGE_ACCOUNT_ID -l LOCATION [-w WORKSPACE_ID] [-v VERSION]

Enables NSG Flow Logs for network security group monitoring.

Arguments:
  -n NSG_NAME              Name of the Network Security Group
  -g NSG_RESOURCE_GROUP    Resource group containing the NSG
  -s STORAGE_ACCOUNT_ID    Full resource ID of storage account for flow logs
  -l LOCATION              Azure region (must match NSG location)
  -w WORKSPACE_ID          (Optional) Log Analytics workspace ID for traffic analytics
  -v VERSION               (Optional) Flow log version: 1 or 2 (default: 2)
  -r RETENTION_DAYS        (Optional) Retention period in days (default: 7)

Example:
  $0 -n my-nsg -g network-rg \\
     -s "/subscriptions/.../storageAccounts/mystorageacct" \\
     -l eastus \\
     -w "/subscriptions/.../workspaces/my-workspace" \\
     -v 2 -r 30

Features:
  - Captures allowed and denied traffic flows
  - Supports traffic analytics with Log Analytics
  - Configurable retention period
  - Version 2 includes flow state and byte/packet counts
EOF
  exit 1
}

# Parse arguments
VERSION=2
RETENTION_DAYS=7
WORKSPACE_ID=""

while getopts n:g:s:l:w:v:r:h flag; do
  case "${flag}" in
    n) NSG_NAME=${OPTARG};;
    g) NSG_RG=${OPTARG};;
    s) STORAGE_ID=${OPTARG};;
    l) LOCATION=${OPTARG};;
    w) WORKSPACE_ID=${OPTARG};;
    v) VERSION=${OPTARG};;
    r) RETENTION_DAYS=${OPTARG};;
    h) usage;;
    *) usage;;
  esac
done

# Validate required parameters
if [[ -z "${NSG_NAME:-}" || -z "${NSG_RG:-}" || -z "${STORAGE_ID:-}" || -z "${LOCATION:-}" ]]; then
    echo "Error: Missing required parameters" >&2
    echo "" >&2
    usage
fi

# Validate version
if [[ "$VERSION" != "1" && "$VERSION" != "2" ]]; then
    echo "Error: Version must be 1 or 2" >&2
    exit 1
fi

# Validate retention
if [[ $RETENTION_DAYS -lt 0 || $RETENTION_DAYS -gt 365 ]]; then
    echo "Error: Retention days must be between 0 and 365" >&2
    exit 1
fi

echo "Enabling NSG Flow Logs…"
echo "  NSG: $NSG_NAME"
echo "  Resource Group: $NSG_RG"
echo "  Location: $LOCATION"
echo "  Version: $VERSION"
echo "  Retention: $RETENTION_DAYS days"
echo ""

# Get NSG resource ID
echo "Retrieving NSG information…"
NSG_ID=$(az network nsg show \
  --name "$NSG_NAME" \
  --resource-group "$NSG_RG" \
  --query id \
  --output tsv)

if [[ -z "$NSG_ID" ]]; then
  echo "Error: NSG '$NSG_NAME' not found in resource group '$NSG_RG'" >&2
  exit 1
fi

echo "✓ NSG found: $NSG_ID"

# Ensure Network Watcher is enabled for the region
echo "Checking Network Watcher for region '$LOCATION'…"
NW_NAME="NetworkWatcher_${LOCATION}"
NW_RG="NetworkWatcherRG"

# Check if Network Watcher exists
if ! az network watcher show --name "$NW_NAME" --resource-group "$NW_RG" &>/dev/null; then
  echo "Network Watcher not found for region '$LOCATION', creating…"

  # Create Network Watcher resource group if it doesn't exist
  if ! az group show --name "$NW_RG" &>/dev/null; then
    az group create --name "$NW_RG" --location "$LOCATION" --output none
  fi

  # Create Network Watcher
  az network watcher configure \
    --resource-group "$NW_RG" \
    --locations "$LOCATION" \
    --enabled true \
    --output none

  echo "✓ Network Watcher created"
else
  echo "✓ Network Watcher already exists"
fi

# Verify storage account exists
echo "Verifying storage account…"
if ! az resource show --ids "$STORAGE_ID" &>/dev/null; then
  echo "Error: Storage account not found: $STORAGE_ID" >&2
  exit 1
fi
echo "✓ Storage account verified"

# Build flow log configuration name
FLOW_LOG_NAME="${NSG_NAME}-flowlog"

# Check if flow log already exists
EXISTING_FLOW_LOG=$(az network watcher flow-log show \
  --location "$LOCATION" \
  --name "$FLOW_LOG_NAME" \
  --output tsv 2>/dev/null || echo "")

if [[ -n "$EXISTING_FLOW_LOG" ]]; then
  echo "⚠ Flow log '$FLOW_LOG_NAME' already exists, updating configuration…"
  DELETE_CMD="az network watcher flow-log delete --location \"$LOCATION\" --name \"$FLOW_LOG_NAME\" --output none"
  eval "$DELETE_CMD"
fi

# Create flow log configuration
echo "Creating NSG flow log configuration…"

# Build base command
FLOW_LOG_CMD="az network watcher flow-log create \
  --location \"$LOCATION\" \
  --name \"$FLOW_LOG_NAME\" \
  --nsg \"$NSG_ID\" \
  --storage-account \"$STORAGE_ID\" \
  --enabled true \
  --retention \"$RETENTION_DAYS\" \
  --format JSON \
  --log-version $VERSION"

# Add traffic analytics if workspace is provided
if [[ -n "$WORKSPACE_ID" ]]; then
  echo "Enabling traffic analytics with Log Analytics workspace…"
  FLOW_LOG_CMD="$FLOW_LOG_CMD \
    --workspace \"$WORKSPACE_ID\" \
    --traffic-analytics true \
    --interval 10"
fi

# Execute command
FLOW_LOG_CMD="$FLOW_LOG_CMD --output none"
eval "$FLOW_LOG_CMD"

echo ""
echo "✓ NSG Flow Logs enabled successfully!"
echo ""
echo "Flow Log Configuration:"
echo "  Name: $FLOW_LOG_NAME"
echo "  NSG: $NSG_NAME"
echo "  Version: $VERSION"
echo "  Retention: $RETENTION_DAYS days"
echo "  Storage: $STORAGE_ID"

if [[ -n "$WORKSPACE_ID" ]]; then
  echo "  Traffic Analytics: Enabled"
  echo "  Workspace: $WORKSPACE_ID"
  echo "  Analysis Interval: 10 minutes"
fi

echo ""
echo "Next Steps:"
echo "  1. Wait 10-15 minutes for initial data collection"
echo "  2. View flow logs in storage account container 'insights-logs-networksecuritygroupflowevent'"
if [[ -n "$WORKSPACE_ID" ]]; then
  echo "  3. View traffic analytics in Azure Portal > Network Watcher > Traffic Analytics"
fi
echo "  4. Query flow data using Log Analytics (if enabled)"
echo ""
echo "Portal URL:"
echo "  https://portal.azure.com/#blade/Microsoft_Azure_Network/NetworkWatcherMenuBlade/flowLogs"
