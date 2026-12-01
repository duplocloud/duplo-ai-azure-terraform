# Mock-only: the AKS module on its own, which modes.tftest.hcl overrides as a whole. The cluster mock
# fills the computed AGIC identity and kube_config the module reads at plan time; the provider's mock
# expects a configured block's override as an object.
mock_provider "azurerm" {
  mock_resource "azurerm_user_assigned_identity" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/acme-id" }
  }
  mock_resource "azurerm_kubernetes_cluster" {
    defaults = {
      id                          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.ContainerService/managedClusters/acme-aks"
      kube_config                 = [{ host = "https://acme-aks.hcp.westus2.azmk8s.io:443", cluster_ca_certificate = "Q0E=", client_certificate = "", client_key = "", password = "", username = "" }]
      ingress_application_gateway = { ingress_application_gateway_identity = [{ object_id = "33333333-3333-3333-3333-333333333333", client_id = "", user_assigned_identity_id = "" }] }
    }
  }
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id = "11111111-1111-1111-1111-111111111111"
      object_id = "22222222-2222-2222-2222-222222222222"
    }
  }
}

run "aks_node_os_defaults_to_azure_linux" {
  command = plan

  module {
    source = "../modules/aks"
  }

  variables {
    cluster_name          = "acme-aks"
    location              = "westus2"
    resource_group_name   = "acme-rg"
    resource_group_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg"
    vnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet"
    aks_subnet_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-aks-nodes"
    app_gateway_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/applicationGateways/acme-appgw"
    app_gateway_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-appgw"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].os_sku == "AzureLinux3"
    error_message = "nodes default to Azure Linux 3: Ubuntu 24.04 denies the agent's bwrap sandbox a user namespace"
  }
}

run "aks_waits_for_agic_role_propagation" {
  command = plan

  module {
    source = "../modules/aks"
  }

  variables {
    cluster_name          = "acme-aks"
    location              = "westus2"
    resource_group_name   = "acme-rg"
    resource_group_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg"
    vnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet"
    aks_subnet_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-aks-nodes"
    app_gateway_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/applicationGateways/acme-appgw"
    app_gateway_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-appgw"
  }

  assert {
    condition     = time_sleep.agic_role_propagation.create_duration == "5m"
    error_message = "the platform waits 5 minutes for the AGIC role assignments to propagate before the app root restarts AGIC"
  }

  assert {
    condition     = toset(keys(time_sleep.agic_role_propagation.triggers)) == toset(["gateway", "resource_group", "subnet", "gateway_identity"])
    error_message = "the wait is keyed on every AGIC role assignment, so it waits again whenever one is recreated"
  }

  assert {
    condition     = time_sleep.agic_role_propagation.triggers["gateway_identity"] == ""
    error_message = "with no gateway identity there is no Managed Identity Operator assignment to wait for"
  }
}

# DUPLOAI-5982: the default node pool fits a subscription's default 10-vCPU regional quota. Helpdesk requests about
# 4.1 vCPU / 6.5 GiB, so 2 x Standard_D4s_v5 (8 vCPUs) holds it with room to spare. The nodes span 2 zones, one node
# each, so every zone a zonal (LRS) disk can be created in has a node to attach it to. An upgrade still adds one surge
# node (12 vCPUs): azurerm 4.x has no max_unavailable on the default node pool, and AKS needs max_surge >= 1.
run "aks_default_pool_fits_a_10_vcpu_quota" {
  command = plan

  module {
    source = "../modules/aks"
  }

  variables {
    cluster_name          = "acme-aks"
    location              = "westus2"
    resource_group_name   = "acme-rg"
    resource_group_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg"
    vnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet"
    aks_subnet_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-aks-nodes"
    app_gateway_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/applicationGateways/acme-appgw"
    app_gateway_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-appgw"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].node_count == 2
    error_message = "the default pool is 2 nodes (2 x Standard_D4s_v5 = 8 vCPUs, inside a 10-vCPU regional quota)"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].vm_size == "Standard_D4s_v5"
    error_message = "the default node size stays Standard_D4s_v5"
  }

  assert {
    condition     = tolist(azurerm_kubernetes_cluster.this.default_node_pool[0].zones) == tolist(["1", "2"])
    error_message = "the default pool spans zones 1 and 2, one node in each"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].upgrade_settings[0].max_surge == "1"
    error_message = "upgrades add at most one surge node"
  }
}

run "aks_autoscaling_minimum_is_node_count" {
  command = plan

  module {
    source = "../modules/aks"
  }

  variables {
    cluster_name          = "acme-aks"
    location              = "westus2"
    resource_group_name   = "acme-rg"
    resource_group_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg"
    vnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet"
    aks_subnet_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-aks-nodes"
    app_gateway_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/applicationGateways/acme-appgw"
    app_gateway_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-appgw"
    node_autoscaling      = true
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].min_count == 2
    error_message = "with autoscaling, node_count is the pool's minimum"
  }
}

run "aks_refuses_a_zone_without_a_node" {
  command = plan

  module {
    source = "../modules/aks"
  }

  variables {
    cluster_name          = "acme-aks"
    location              = "westus2"
    resource_group_name   = "acme-rg"
    resource_group_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg"
    vnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet"
    aks_subnet_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-aks-nodes"
    app_gateway_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/applicationGateways/acme-appgw"
    app_gateway_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-appgw"
    node_count            = 2
    node_zones            = ["1", "2", "3"]
  }

  expect_failures = [var.node_count]
}

run "aks_refuses_one_node" {
  command = plan

  module {
    source = "../modules/aks"
  }

  variables {
    cluster_name          = "acme-aks"
    location              = "westus2"
    resource_group_name   = "acme-rg"
    resource_group_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg"
    vnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet"
    aks_subnet_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-aks-nodes"
    app_gateway_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/applicationGateways/acme-appgw"
    app_gateway_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/snet-appgw"
    node_count            = 1
    node_zones            = []
  }

  expect_failures = [var.node_count]
}
