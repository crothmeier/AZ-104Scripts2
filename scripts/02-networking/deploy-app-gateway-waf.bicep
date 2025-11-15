// EXAM NOTE: Application Gateway with WAF protects web applications from common exploits
// WAF uses OWASP Core Rule Set to detect and block attacks like SQL injection, XSS, etc.

@description('Name of the Application Gateway')
param appGatewayName string = 'agw-waf'

@description('Azure region for deployment')
param location string = resourceGroup().location

@description('Name of the existing virtual network')
param vnetName string

@description('Name of the subnet for Application Gateway (must be dedicated subnet)')
param subnetName string = 'AppGatewaySubnet'

@description('Backend pool FQDN or IP addresses')
param backendAddresses array = []

@description('WAF mode: Detection or Prevention')
@allowed([
  'Detection'
  'Prevention'
])
param wafMode string = 'Prevention'

@description('OWASP rule set version')
@allowed([
  '3.0'
  '3.1'
  '3.2'
])
param ruleSetVersion string = '3.2'

@description('Minimum capacity for autoscale')
@minValue(1)
@maxValue(125)
param minCapacity int = 2

@description('Maximum capacity for autoscale')
@minValue(2)
@maxValue(125)
param maxCapacity int = 10

@description('Resource tags')
param tags object = {}

// Reference existing VNet
resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' existing = {
  name: vnetName
}

// Public IP for Application Gateway
resource publicIp 'Microsoft.Network/publicIPAddresses@2023-11-01' = {
  name: '${appGatewayName}-pip'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

// Application Gateway with WAF
resource appGw 'Microsoft.Network/applicationGateways@2023-11-01' = {
  name: appGatewayName
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'WAF_v2'
      tier: 'WAF_v2'
    }
    autoscaleConfiguration: {
      minCapacity: minCapacity
      maxCapacity: maxCapacity
    }
    gatewayIPConfigurations: [
      {
        name: 'gateway-ip-config'
        properties: {
          subnet: {
            id: resourceId('Microsoft.Network/virtualNetworks/subnets', vnetName, subnetName)
          }
        }
      }
    ]
    frontendIPConfigurations: [
      {
        name: 'frontend-public-ip'
        properties: {
          publicIPAddress: {
            id: publicIp.id
          }
        }
      }
    ]
    frontendPorts: [
      {
        name: 'http-port'
        properties: {
          port: 80
        }
      }
      {
        name: 'https-port'
        properties: {
          port: 443
        }
      }
    ]
    backendAddressPools: [
      {
        name: 'backend-pool'
        properties: {
          backendAddresses: backendAddresses
        }
      }
    ]
    backendHttpSettingsCollection: [
      {
        name: 'http-settings'
        properties: {
          port: 80
          protocol: 'Http'
          cookieBasedAffinity: 'Disabled'
          requestTimeout: 30
          pickHostNameFromBackendAddress: true
        }
      }
    ]
    httpListeners: [
      {
        name: 'http-listener'
        properties: {
          frontendIPConfiguration: {
            id: resourceId('Microsoft.Network/applicationGateways/frontendIPConfigurations', appGatewayName, 'frontend-public-ip')
          }
          frontendPort: {
            id: resourceId('Microsoft.Network/applicationGateways/frontendPorts', appGatewayName, 'http-port')
          }
          protocol: 'Http'
        }
      }
    ]
    requestRoutingRules: [
      {
        name: 'routing-rule'
        properties: {
          priority: 100
          ruleType: 'Basic'
          httpListener: {
            id: resourceId('Microsoft.Network/applicationGateways/httpListeners', appGatewayName, 'http-listener')
          }
          backendAddressPool: {
            id: resourceId('Microsoft.Network/applicationGateways/backendAddressPools', appGatewayName, 'backend-pool')
          }
          backendHttpSettings: {
            id: resourceId('Microsoft.Network/applicationGateways/backendHttpSettingsCollection', appGatewayName, 'http-settings')
          }
        }
      }
    ]
    enableHttp2: true
    webApplicationFirewallConfiguration: {
      enabled: true
      firewallMode: wafMode
      ruleSetType: 'OWASP'
      ruleSetVersion: ruleSetVersion
      disabledRuleGroups: []
      requestBodyCheck: true
      maxRequestBodySizeInKb: 128
      fileUploadLimitInMb: 100
    }
  }
  dependsOn: [
    vnet
  ]
}

// Outputs
@description('Resource ID of the Application Gateway')
output applicationGatewayId string = appGw.id

@description('Public IP address of the Application Gateway')
output publicIpAddress string = publicIp.properties.ipAddress

@description('FQDN of the public IP (if configured)')
output publicIpFqdn string = contains(publicIp.properties, 'dnsSettings') ? publicIp.properties.dnsSettings.fqdn : ''
