@description('Name of the VM Scale Set')
param name string

@description('Resource ID of the subnet where VMSS instances will be deployed')
param subnetId string

@description('VM size SKU')
param sku string = 'Standard_B2ms'

@description('Number of VM instances')
@minValue(1)
@maxValue(1000)
param instanceCount int = 2

@description('Azure region for deployment')
param location string = resourceGroup().location

@description('Admin username for VM instances')
param adminUsername string

@description('SSH public key for authentication (Linux) or admin password (Windows)')
@secure()
param adminPasswordOrKey string

@description('Type of authentication: sshPublicKey or password')
@allowed([
  'sshPublicKey'
  'password'
])
param authenticationType string = 'sshPublicKey'

@description('OS disk type')
@allowed([
  'Premium_LRS'
  'StandardSSD_LRS'
  'Standard_LRS'
])
param osDiskType string = 'Premium_LRS'

@description('OS disk size in GB')
@minValue(30)
@maxValue(2048)
param osDiskSizeGB int = 30

@description('Image reference object')
param imageReference object = {
  publisher: 'Canonical'
  offer: '0001-com-ubuntu-server-jammy'
  sku: '22_04-lts-gen2'
  version: 'latest'
}

@description('Upgrade policy mode')
@allowed([
  'Automatic'
  'Manual'
  'Rolling'
])
param upgradePolicyMode string = 'Manual'

@description('Enable automatic OS upgrades')
param enableAutomaticOSUpgrade bool = false

@description('Resource tags')
param tags object = {}

@description('Custom data script (base64 encoded)')
param customData string = ''

// Linux SSH configuration
var linuxConfiguration = {
  disablePasswordAuthentication: true
  ssh: {
    publicKeys: [
      {
        path: '/home/${adminUsername}/.ssh/authorized_keys'
        keyData: adminPasswordOrKey
      }
    ]
  }
}

// Virtual Machine Scale Set
resource vmss 'Microsoft.Compute/virtualMachineScaleSets@2023-09-01' = {
  name: name
  location: location
  tags: tags
  sku: {
    name: sku
    capacity: instanceCount
    tier: 'Standard'
  }
  properties: {
    overprovision: true
    upgradePolicy: {
      mode: upgradePolicyMode
      automaticOSUpgradePolicy: enableAutomaticOSUpgrade ? {
        enableAutomaticOSUpgrade: true
        disableAutomaticRollback: false
      } : null
    }
    virtualMachineProfile: {
      storageProfile: {
        osDisk: {
          createOption: 'FromImage'
          caching: 'ReadWrite'
          managedDisk: {
            storageAccountType: osDiskType
          }
          diskSizeGB: osDiskSizeGB
        }
        imageReference: imageReference
      }
      osProfile: {
        computerNamePrefix: take(name, 9)
        adminUsername: adminUsername
        adminPassword: authenticationType == 'password' ? adminPasswordOrKey : null
        customData: !empty(customData) ? customData : null
        linuxConfiguration: authenticationType == 'sshPublicKey' ? linuxConfiguration : null
      }
      networkProfile: {
        networkInterfaceConfigurations: [
          {
            name: '${name}-nic'
            properties: {
              primary: true
              enableAcceleratedNetworking: false
              ipConfigurations: [
                {
                  name: 'ipconfig1'
                  properties: {
                    subnet: {
                      id: subnetId
                    }
                    privateIPAddressVersion: 'IPv4'
                  }
                }
              ]
            }
          }
        ]
      }
    }
  }
}

// Outputs
@description('Resource ID of the VM Scale Set')
output id string = vmss.id

@description('Name of the VM Scale Set')
output name string = vmss.name

@description('Principal ID for managed identity (if enabled)')
output principalId string = contains(vmss.identity, 'principalId') ? vmss.identity.principalId : ''
