// EXAM NOTE: Deploys Storage Account with Private Endpoint
// Private Endpoints provide secure connectivity to Azure PaaS services over a private IP
// in your VNet, eliminating exposure to the public internet.

@description('Name of the storage account (must be globally unique, 3-24 lowercase alphanumeric characters)')
@minLength(3)
@maxLength(24)
param storageAccountName string

@description('Resource group name containing the existing VNet')
param vnetResourceGroupName string = resourceGroup().name

@description('Name of the existing virtual network')
param vnetName string

@description('Name of the existing subnet for the private endpoint')
param subnetName string

@description('Azure region for deployment')
param location string = resourceGroup().location

@description('Storage account SKU')
@allowed([
  'Standard_LRS'
  'Standard_GRS'
  'Standard_RAGRS'
  'Standard_ZRS'
  'Premium_LRS'
  'Premium_ZRS'
])
param storageSku string = 'Standard_LRS'

@description('Storage account kind')
@allowed([
  'Storage'
  'StorageV2'
  'BlobStorage'
])
param storageKind string = 'StorageV2'

@description('Private endpoint group ID (blob, file, table, queue, web, dfs)')
@allowed([
  'blob'
  'file'
  'table'
  'queue'
  'web'
  'dfs'
])
param privateEndpointGroupId string = 'blob'

@description('Resource tags')
param tags object = {}

@description('Minimum TLS version')
@allowed([
  'TLS1_0'
  'TLS1_1'
  'TLS1_2'
])
param minimumTlsVersion string = 'TLS1_2'

@description('Resource group name for the Private DNS Zone (defaults to current resource group)')
param dnsZoneResourceGroupName string = resourceGroup().name

// Reference existing VNet
resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' existing = {
  scope: resourceGroup(vnetResourceGroupName)
  name: vnetName
}

// Reference existing subnet
resource subnet 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' existing = {
  parent: vnet
  name: subnetName
}

// Storage Account
resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  tags: tags
  sku: {
    name: storageSku
  }
  kind: storageKind
  properties: {
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: minimumTlsVersion
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
    }
    encryption: {
      services: {
        blob: {
          enabled: true
          keyType: 'Account'
        }
        file: {
          enabled: true
          keyType: 'Account'
        }
      }
      keySource: 'Microsoft.Storage'
    }
  }
}

// DNS Zone name mapping for different storage services
var dnsZoneNames = {
  blob: 'privatelink.blob.${environment().suffixes.storage}'
  file: 'privatelink.file.${environment().suffixes.storage}'
  table: 'privatelink.table.${environment().suffixes.storage}'
  queue: 'privatelink.queue.${environment().suffixes.storage}'
  web: 'privatelink.web.${environment().suffixes.storage}'
  dfs: 'privatelink.dfs.${environment().suffixes.storage}'
}

// Private DNS Zone
resource dnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: dnsZoneNames[privateEndpointGroupId]
  location: 'global'
  tags: tags
}

// VNet link for Private DNS Zone
resource dnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: dnsZone
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: vnet.id
    }
  }
}

// Private Endpoint
resource privateEndpoint 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: '${storageAccountName}-${privateEndpointGroupId}-pe'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnet.id
    }
    privateLinkServiceConnections: [
      {
        name: '${storageAccountName}-${privateEndpointGroupId}-conn'
        properties: {
          privateLinkServiceId: storage.id
          groupIds: [
            privateEndpointGroupId
          ]
        }
      }
    ]
  }
}

// DNS Zone Group for automatic DNS registration
resource dnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: privateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: dnsZoneNames[privateEndpointGroupId]
        properties: {
          privateDnsZoneId: dnsZone.id
        }
      }
    ]
  }
}

// Outputs
@description('Resource ID of the private endpoint')
output privateEndpointId string = privateEndpoint.id

@description('Resource ID of the storage account')
output storageAccountId string = storage.id

@description('Name of the storage account')
output storageAccountName string = storage.name

@description('Primary endpoints for the storage account')
output primaryEndpoints object = storage.properties.primaryEndpoints

@description('Private DNS zone ID')
output privateDnsZoneId string = dnsZone.id

@description('Private IP address of the private endpoint')
output privateEndpointIp string = privateEndpoint.properties.customDnsConfigs[0].ipAddresses[0]
