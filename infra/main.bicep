targetScope = 'resourceGroup'

param location string = resourceGroup().location
param owner string
param userObjectId string = ''
param environment string = 'dev'
param enableDiagnostics bool = true

param storageName string = 'prathamadlsstorage'
param kvName string = 'pratham-kv'
param adfName string = 'pratham-adf'
param lawName string = 'pratham-log'
param dbxName string = 'pratham-dbw'
param dbxConnectorName string = 'pratham-dbx-connector'

var tags = {
  workload: 'hdp'
  env: environment
  owner: owner
  costCenter: 'training'
  dataClass: 'phi-synthetic'
}

var storageBlobDataContributorId = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
var keyVaultSecretsUserId = '4633458b-17de-408a-b874-0445c86b69e6'
var keyVaultSecretsOfficerId = 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'
var dbxManagedRgName = 'databricks-rg-${dbxName}-${uniqueString(dbxName, resourceGroup().id)}'

resource lake 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageName
  location: location
  tags: tags
  sku: { name: 'Standard_LRS' }
  kind: 'StorageV2'
  properties: {
    isHnsEnabled: true
    accessTier: 'Hot'
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
  }
}

resource blob 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: lake
  name: 'default'
  properties: {
    deleteRetentionPolicy: { enabled: true, days: 7 }
    containerDeleteRetentionPolicy: { enabled: true, days: 7 }
  }
}

resource zones 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = [for z in ['landing', 'bronze', 'silver', 'gold', 'synapse']: {
  parent: blob
  name: z
  properties: { publicAccess: 'None' }
}]

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: lawName
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: 30
    workspaceCapping: { dailyQuotaGb: json('0.1') }
  }
}

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: kvName
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId
    sku: { family: 'A', name: 'standard' }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
  }
}

resource adf 'Microsoft.DataFactory/factories@2018-06-01' = {
  name: adfName
  location: location
  tags: tags
  identity: { type: 'SystemAssigned' }
}

resource dbx 'Microsoft.Databricks/workspaces@2023-02-01' = {
  name: dbxName
  location: location
  tags: tags
  sku: { name: 'premium' }
  properties: {
    managedResourceGroupId: subscriptionResourceId('Microsoft.Resources/resourceGroups', dbxManagedRgName)
    parameters: {
      enableNoPublicIp: { value: false }
    }
  }
}

resource dbxConnector 'Microsoft.Databricks/accessConnectors@2024-05-01' = {
  name: dbxConnectorName
  location: location
  tags: tags
  identity: { type: 'SystemAssigned' }
}

resource adfLakeAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(lake.id, adf.id, storageBlobDataContributorId)
  scope: lake
  properties: {
    principalId: adf.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataContributorId)
  }
}

resource adfKvAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(kv.id, adf.id, keyVaultSecretsUserId)
  scope: kv
  properties: {
    principalId: adf.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserId)
  }
}

resource dbxLakeAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(lake.id, dbxConnector.id, storageBlobDataContributorId)
  scope: lake
  properties: {
    principalId: dbxConnector.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataContributorId)
  }
}

resource userLakeAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(userObjectId)) {
  name: guid(lake.id, userObjectId, storageBlobDataContributorId)
  scope: lake
  properties: {
    principalId: userObjectId
    principalType: 'User'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataContributorId)
  }
}

resource userKvAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(userObjectId)) {
  name: guid(kv.id, userObjectId, keyVaultSecretsOfficerId)
  scope: kv
  properties: {
    principalId: userObjectId
    principalType: 'User'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsOfficerId)
  }
}

resource lakeDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (enableDiagnostics) {
  name: 'diag-to-law'
  scope: blob
  properties: {
    workspaceId: law.id
    logs: [
      { category: 'StorageRead', enabled: true }
      { category: 'StorageWrite', enabled: true }
      { category: 'StorageDelete', enabled: true }
    ]
    metrics: [
      { category: 'Transaction', enabled: true }
    ]
  }
}

resource kvDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (enableDiagnostics) {
  name: 'diag-to-law'
  scope: kv
  properties: {
    workspaceId: law.id
    logs: [
      { categoryGroup: 'audit', enabled: true }
    ]
  }
}

resource adfDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (enableDiagnostics) {
  name: 'diag-to-law'
  scope: adf
  properties: {
    workspaceId: law.id
    logAnalyticsDestinationType: 'Dedicated'
    logs: [
      { categoryGroup: 'allLogs', enabled: true }
    ]
    metrics: [
      { category: 'AllMetrics', enabled: true }
    ]
  }
}

output storageAccountName string = lake.name
output keyVaultName string = kv.name
output dataFactoryName string = adf.name
output logAnalyticsName string = law.name
output databricksWorkspaceUrl string = dbx.properties.workspaceUrl
output accessConnectorId string = dbxConnector.id
