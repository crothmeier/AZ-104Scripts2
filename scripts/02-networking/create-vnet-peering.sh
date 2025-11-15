#!/usr/bin/env bash
# Creates bidirectional VNet peering between two VNets
#
# EXAM NOTE: VNet peering enables low-latency, high-bandwidth connectivity
# between VNets in the same or different regions. Traffic stays on the
# Microsoft backbone network and never traverses the public internet.
set -euo pipefail

usage() {
  cat <<EOF
Usage: $0 -s SRC_VNET -d DEST_VNET -g RESOURCE_GROUP -l LOCATION

Creates two VNets with bidirectional peering in a hub-spoke topology.

Arguments:
  -s SRC_VNET         Name of the source (hub) VNet
  -d DEST_VNET        Name of the destination (spoke) VNet
  -g RESOURCE_GROUP   Resource group for the VNets
  -l LOCATION         Azure region (e.g., eastus, westus2)

Example:
  $0 -s hub-vnet -d spoke-vnet -g network-rg -l eastus

Features:
  - Idempotent: Safe to run multiple times
  - Creates VNets if they don't exist
  - Configures bidirectional peering with VNet access
  - Non-overlapping address spaces (10.0.0.0/16 and 10.1.0.0/16)
EOF
  exit 1
}

# Parse arguments
while getopts s:d:g:l:h flag; do
  case "${flag}" in
    s) SRC=${OPTARG};;
    d) DEST=${OPTARG};;
    g) RG=${OPTARG};;
    l) LOC=${OPTARG};;
    h) usage;;
    *) usage;;
  esac
done

# Validate all required parameters
if [[ -z "${SRC:-}" || -z "${DEST:-}" || -z "${RG:-}" || -z "${LOC:-}" ]]; then
    echo "Error: Missing required parameters" >&2
    echo "" >&2
    usage
fi

# Validate VNet names are different
if [[ "$SRC" == "$DEST" ]]; then
    echo "Error: Source and destination VNet names must be different" >&2
    exit 1
fi

echo "Creating VNet peering configuration..."
echo "  Source VNet: $SRC"
echo "  Destination VNet: $DEST"
echo "  Resource Group: $RG"
echo "  Location: $LOC"
echo ""

# Create resource group (idempotent)
echo "Ensuring resource group exists..."
az group create -n "$RG" -l "$LOC" --output none

# Create source VNet (idempotent)
echo "Creating source VNet '$SRC'..."
if az network vnet show -g "$RG" -n "$SRC" &>/dev/null; then
  echo "  VNet '$SRC' already exists, skipping creation"
else
  az network vnet create \
    -n "$SRC" \
    -g "$RG" \
    -l "$LOC" \
    --address-prefix "10.0.0.0/16" \
    --subnet-name "default" \
    --subnet-prefix "10.0.0.0/24" \
    --output none
  echo "  ✓ Created VNet '$SRC'"
fi

# Create destination VNet (idempotent)
echo "Creating destination VNet '$DEST'..."
if az network vnet show -g "$RG" -n "$DEST" &>/dev/null; then
  echo "  VNet '$DEST' already exists, skipping creation"
else
  az network vnet create \
    -n "$DEST" \
    -g "$RG" \
    -l "$LOC" \
    --address-prefix "10.1.0.0/16" \
    --subnet-name "default" \
    --subnet-prefix "10.1.0.0/24" \
    --output none
  echo "  ✓ Created VNet '$DEST'"
fi

# Create peering: Source -> Destination
echo "Creating peering '$SRC' -> '$DEST'..."
PEERING_NAME_1="${SRC}-to-${DEST}"
if az network vnet peering show -g "$RG" --vnet-name "$SRC" -n "$PEERING_NAME_1" &>/dev/null; then
  echo "  Peering '$PEERING_NAME_1' already exists, skipping"
else
  az network vnet peering create \
    -g "$RG" \
    --name "$PEERING_NAME_1" \
    --vnet-name "$SRC" \
    --remote-vnet "$DEST" \
    --allow-vnet-access \
    --output none
  echo "  ✓ Created peering '$PEERING_NAME_1'"
fi

# Create peering: Destination -> Source
echo "Creating peering '$DEST' -> '$SRC'..."
PEERING_NAME_2="${DEST}-to-${SRC}"
if az network vnet peering show -g "$RG" --vnet-name "$DEST" -n "$PEERING_NAME_2" &>/dev/null; then
  echo "  Peering '$PEERING_NAME_2' already exists, skipping"
else
  az network vnet peering create \
    -g "$RG" \
    --name "$PEERING_NAME_2" \
    --vnet-name "$DEST" \
    --remote-vnet "$SRC" \
    --allow-vnet-access \
    --output none
  echo "  ✓ Created peering '$PEERING_NAME_2'"
fi

# Verify peering status
echo ""
echo "Verifying peering status..."
SRC_STATUS=$(az network vnet peering show -g "$RG" --vnet-name "$SRC" -n "$PEERING_NAME_1" --query "peeringState" -o tsv)
DEST_STATUS=$(az network vnet peering show -g "$RG" --vnet-name "$DEST" -n "$PEERING_NAME_2" --query "peeringState" -o tsv)

echo "  $SRC -> $DEST: $SRC_STATUS"
echo "  $DEST -> $SRC: $DEST_STATUS"

if [[ "$SRC_STATUS" == "Connected" && "$DEST_STATUS" == "Connected" ]]; then
  echo ""
  echo "✓ VNet peering successfully configured and connected!"
else
  echo ""
  echo "⚠ Warning: Peering created but not in 'Connected' state. Check Azure Portal for details."
  exit 1
fi
