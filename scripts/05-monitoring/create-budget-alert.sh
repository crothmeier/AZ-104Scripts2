#!/usr/bin/env bash
# Creates Azure Cost Management budget with alerts
#
# EXAM NOTE: Budgets help control Azure spending by setting cost limits and alerts.
# - Can be scoped to subscription, resource group, or management group
# - Alert at percentage thresholds (e.g., 50%, 75%, 100%, 110%)
# - Notifications via email or action groups
# - Historical cost data helps set realistic budgets

set -euo pipefail

usage() {
  cat <<EOF
Usage: $0 -b BUDGET_NAME -s SUBSCRIPTION_ID -a AMOUNT [-p PERIOD] [-e EMAILS] [-t THRESHOLDS]

Creates a cost management budget with email alerts.

Arguments:
  -b BUDGET_NAME       Name for the budget
  -s SUBSCRIPTION_ID   Azure subscription ID (or use resource group ID with -g)
  -a AMOUNT            Budget amount in USD
  -p PERIOD            Budget period: Monthly, Quarterly, or Annually (default: Monthly)
  -e EMAILS            Comma-separated email addresses for alerts
  -t THRESHOLDS        Comma-separated percentage thresholds (default: 50,75,90,100)
  -g RESOURCE_GROUP    (Optional) Scope to resource group instead of subscription
  -d START_DATE        (Optional) Start date in YYYY-MM-DD format (default: first of next month)

Examples:
  # Create monthly subscription budget with email alerts
  $0 -b "monthly-budget-2024" -s "00000000-0000-0000-0000-000000000000" \\
     -a 1000 -e "admin@contoso.com,finance@contoso.com"

  # Create quarterly budget with custom thresholds
  $0 -b "q1-budget" -s "00000000-0000-0000-0000-000000000000" \\
     -a 5000 -p Quarterly -t "60,80,95,100,110"

  # Create budget scoped to resource group
  $0 -b "dev-env-budget" -s "00000000-0000-0000-0000-000000000000" \\
     -g "dev-resources" -a 500 -e "devteam@contoso.com"

Features:
  - Alerts at multiple percentage thresholds
  - Email notifications to multiple recipients
  - Monthly, quarterly, or annual periods
  - Can scope to subscription or resource group
EOF
  exit 1
}

# Defaults
PERIOD="Monthly"
THRESHOLDS="50,75,90,100"
RESOURCE_GROUP=""
START_DATE=""

# Parse arguments
while getopts b:s:a:p:e:t:g:d:h flag; do
  case "${flag}" in
    b) BUDGET_NAME=${OPTARG};;
    s) SUBSCRIPTION_ID=${OPTARG};;
    a) AMOUNT=${OPTARG};;
    p) PERIOD=${OPTARG};;
    e) EMAILS=${OPTARG};;
    t) THRESHOLDS=${OPTARG};;
    g) RESOURCE_GROUP=${OPTARG};;
    d) START_DATE=${OPTARG};;
    h) usage;;
    *) usage;;
  esac
done

# Validate required parameters
if [[ -z "${BUDGET_NAME:-}" || -z "${SUBSCRIPTION_ID:-}" || -z "${AMOUNT:-}" ]]; then
    echo "Error: Missing required parameters" >&2
    echo "" >&2
    usage
fi

# Validate period
if [[ "$PERIOD" != "Monthly" && "$PERIOD" != "Quarterly" && "$PERIOD" != "Annually" ]]; then
    echo "Error: Period must be Monthly, Quarterly, or Annually" >&2
    exit 1
fi

# Validate amount is a number
if ! [[ "$AMOUNT" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    echo "Error: Amount must be a number" >&2
    exit 1
fi

echo "Creating Azure budget…"
echo "  Budget Name: $BUDGET_NAME"
echo "  Amount: \$$AMOUNT USD"
echo "  Period: $PERIOD"
if [[ -n "$RESOURCE_GROUP" ]]; then
    echo "  Scope: Resource Group '$RESOURCE_GROUP'"
else
    echo "  Scope: Subscription"
fi
echo ""

# Determine scope
if [[ -n "$RESOURCE_GROUP" ]]; then
    # Resource group scope
    SCOPE="/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$RESOURCE_GROUP"

    # Verify resource group exists
    if ! az group show --name "$RESOURCE_GROUP" --subscription "$SUBSCRIPTION_ID" &>/dev/null; then
        echo "Error: Resource group '$RESOURCE_GROUP' not found in subscription" >&2
        exit 1
    fi
else
    # Subscription scope
    SCOPE="/subscriptions/$SUBSCRIPTION_ID"
fi

echo "✓ Scope validated: $SCOPE"

# Calculate start and end dates
if [[ -z "$START_DATE" ]]; then
    # Default to first day of next month
    if [[ "$OSTYPE" == "darwin"* ]]; then
        # macOS
        START_DATE=$(date -v+1m -v1d "+%Y-%m-01")
    else
        # Linux
        START_DATE=$(date -d "$(date +%Y-%m-01) +1 month" "+%Y-%m-%d")
    fi
fi

# End date is 10 years in the future (effectively unlimited)
END_DATE=$(date -d "$START_DATE +10 years" "+%Y-%m-%d" 2>/dev/null || date -v+10y -j -f "%Y-%m-%d" "$START_DATE" "+%Y-%m-%d")

echo "  Time period: $START_DATE to $END_DATE"

# Build notifications JSON
NOTIFICATIONS_JSON="{"

IFS=',' read -ra THRESHOLD_ARRAY <<< "$THRESHOLDS"
for i in "${!THRESHOLD_ARRAY[@]}"; do
    THRESHOLD="${THRESHOLD_ARRAY[$i]}"

    # Add comma if not first item
    if [[ $i -gt 0 ]]; then
        NOTIFICATIONS_JSON="$NOTIFICATIONS_JSON,"
    fi

    NOTIFICATIONS_JSON="$NOTIFICATIONS_JSON
    \"Alert${THRESHOLD}Percent\": {
      \"enabled\": true,
      \"operator\": \"GreaterThan\",
      \"threshold\": $THRESHOLD,
      \"contactEmails\": ["

    # Add email addresses if provided
    if [[ -n "${EMAILS:-}" ]]; then
        IFS=',' read -ra EMAIL_ARRAY <<< "$EMAILS"
        for j in "${!EMAIL_ARRAY[@]}"; do
            if [[ $j -gt 0 ]]; then
                NOTIFICATIONS_JSON="$NOTIFICATIONS_JSON,"
            fi
            NOTIFICATIONS_JSON="$NOTIFICATIONS_JSON
        \"${EMAIL_ARRAY[$j]}\""
        done
    fi

    NOTIFICATIONS_JSON="$NOTIFICATIONS_JSON
      ]
    }"
done

NOTIFICATIONS_JSON="$NOTIFICATIONS_JSON
}"

# Create budget JSON
BUDGET_JSON=$(cat <<EOF
{
  "properties": {
    "category": "Cost",
    "amount": $AMOUNT,
    "timeGrain": "$PERIOD",
    "timePeriod": {
      "startDate": "${START_DATE}T00:00:00Z",
      "endDate": "${END_DATE}T00:00:00Z"
    },
    "notifications": $NOTIFICATIONS_JSON
  }
}
EOF
)

# Create or update budget
echo "Creating budget via Azure REST API…"

# Check if budget exists
EXISTING_BUDGET=$(az rest \
  --method GET \
  --url "https://management.azure.com${SCOPE}/providers/Microsoft.Consumption/budgets/${BUDGET_NAME}?api-version=2023-05-01" \
  2>/dev/null || echo "")

if [[ -n "$EXISTING_BUDGET" ]] && [[ "$EXISTING_BUDGET" != *"NotFound"* ]]; then
    echo "⚠ Budget '$BUDGET_NAME' already exists, updating…"
fi

# Create/update budget
az rest \
  --method PUT \
  --url "https://management.azure.com${SCOPE}/providers/Microsoft.Consumption/budgets/${BUDGET_NAME}?api-version=2023-05-01" \
  --body "$BUDGET_JSON" \
  --output none

echo ""
echo "✓ Budget created successfully!"
echo ""
echo "Budget Configuration:"
echo "  Name: $BUDGET_NAME"
echo "  Amount: \$$AMOUNT USD"
echo "  Period: $PERIOD"
echo "  Start Date: $START_DATE"
echo ""

echo "Alert Thresholds:"
for THRESHOLD in "${THRESHOLD_ARRAY[@]}"; do
    echo "  - Alert at $THRESHOLD% of budget"
done

if [[ -n "${EMAILS:-}" ]]; then
    echo ""
    echo "Email Recipients:"
    IFS=',' read -ra EMAIL_ARRAY <<< "$EMAILS"
    for EMAIL in "${EMAIL_ARRAY[@]}"; do
        echo "  - $EMAIL"
    done
fi

echo ""
echo "Portal URL:"
echo "  https://portal.azure.com/#view/Microsoft_Azure_CostManagement/Menu/~/costanalysis"
echo ""
echo "Next Steps:"
echo "  1. Monitor actual spending vs. budget in Cost Management"
echo "  2. Adjust budget amount if needed based on usage patterns"
echo "  3. Review alert emails when thresholds are reached"
echo "  4. Consider creating additional budgets for specific resource groups"
