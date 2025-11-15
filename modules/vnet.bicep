@description('Name of the virtual network')
param name string

@description('Address prefix for the VNet (CIDR notation)')
param addressPrefix string = '10.0.0.0/16'

@description('Azure region for deployment')
param location string = resourceGroup().location

@description('Array of subnet configurations')
param subnets array = [
  {
    name: 'default'
    addressPrefix: '10.0.0.0/24'
  }
]

@description('Resource tags for organization and cost tracking')
param tags object = {}

@description('Enable DDoS protection (requires DDoS protection plan)')
param enableDdosProtection bool = false

@description('Resource ID of DDoS protection plan (required if enableDdosProtection is true)')
param ddosProtectionPlanId string = ''

// Virtual Network resource
resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        addressPrefix
      ]
    }
    subnets: [for subnet in subnets: {
      name: subnet.name
      properties: {
        addressPrefix: subnet.addressPrefix
        privateEndpointNetworkPolicies: contains(subnet, 'privateEndpointNetworkPolicies') ? subnet.privateEndpointNetworkPolicies : 'Disabled'
        privateLinkServiceNetworkPolicies: contains(subnet, 'privateLinkServiceNetworkPolicies') ? subnet.privateLinkServiceNetworkPolicies : 'Enabled'
        networkSecurityGroup: contains(subnet, 'nsgId') ? {
          id: subnet.nsgId
        } : null
        routeTable: contains(subnet, 'routeTableId') ? {
          id: subnet.routeTableId
        } : null
        serviceEndpoints: contains(subnet, 'serviceEndpoints') ? subnet.serviceEndpoints : []
        delegations: contains(subnet, 'delegations') ? subnet.delegations : []
      }
    }]
    enableDdosProtection: enableDdosProtection
    ddosProtectionPlan: enableDdosProtection ? {
      id: ddosProtectionPlanId
    } : null
  }
}

// Outputs
@description('Resource ID of the virtual network')
output id string = vnet.id

@description('Name of the virtual network')
output name string = vnet.name

@description('Array of subnet resource IDs')
output subnetIds array = [for (subnet, i) in subnets: vnet.properties.subnets[i].id]

@description('Address space of the virtual network')
output addressSpace array = vnet.properties.addressSpace.addressPrefixes
