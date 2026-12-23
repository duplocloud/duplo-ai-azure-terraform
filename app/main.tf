data "terraform_remote_state" "platform" {
  backend = "azurerm"

  config = {
    resource_group_name  = var.state.resource_group_name
    storage_account_name = var.state.bucket
    container_name       = var.state.container_name
    key                  = var.state.platform_key
    subscription_id      = var.deployment.account_id
    use_azuread_auth     = true
  }
}

locals {
  # Every platform output is read through try(): destroy must still plan when the platform state is
  # partial or gone (an interrupted platform apply, or platform destroyed first), so the app root
  # never blocks the platform's own destroy.
  platform_outputs = data.terraform_remote_state.platform.outputs
  platform = {
    cluster_endpoint            = try(local.platform_outputs.cluster_endpoint, "")
    cluster_ca_certificate      = try(local.platform_outputs.cluster_ca_certificate, "")
    app_gateway_public_ip       = try(local.platform_outputs.app_gateway_public_ip, "")
    ssl_certificate_name        = try(local.platform_outputs.ssl_certificate_name, "helpdesk-tls")
    storage_account_name        = try(local.platform_outputs.storage_account_name, "")
    storage_resource_group_name = try(local.platform_outputs.storage_resource_group_name, "")
    backend_share_name          = try(local.platform_outputs.backend_share_name, "backend")
    backend_share_gib           = try(local.platform_outputs.backend_share_gib, 100)
    dns_mode                    = try(local.platform_outputs.dns_mode, "")
    agic_restart_key            = try(local.platform_outputs.agic_restart_key, "")
    resource_group_name         = try(local.platform_outputs.resource_group_name, "")
    location                    = try(local.platform_outputs.location, "")
    oidc_issuer_url             = try(local.platform_outputs.oidc_issuer_url, "")
  }

  create_addons = var.addons.mode == "create"

  backup_storage_class_name = try(var.addons.values.disk_immediate_storage_class_name, "helpdesk-disk-immediate")
}

resource "random_password" "jwt_shared_secret" {
  length  = 48
  special = false
}

# The chart embeds this password unescaped in a mongodb:// URI, so no special characters.
resource "random_password" "mongodb_root_password" {
  length  = 32
  special = false
}

# AGIC (the AKS add-on) starts before the platform root grants it access to the gateway, and gives up
# in CrashLoopBackOff on the 403s. The platform waits for those role assignments to propagate and
# exports agic_restart_key; a pod template annotation carrying the key restarts AGIC once per key
# (like `kubectl rollout restart`, under a key of our own so a manual restart does not show up as
# drift) so it comes up with working access before the Helpdesk ingress needs it. No key (adopted
# cluster, or no platform state while destroying): leave AGIC alone.
resource "kubernetes_annotations" "agic_restart" {
  count = local.platform.agic_restart_key == "" ? 0 : 1

  api_version = "apps/v1"
  kind        = "Deployment"
  metadata {
    name      = "ingress-appgw-deployment"
    namespace = "kube-system"
  }
  template_annotations = {
    "duplocloud.net/agic-roles-propagated" = local.platform.agic_restart_key
  }
  # Take the field over if another field manager ever set it.
  force = true
}

module "addons" {
  source = "../modules/addons"
  count  = local.create_addons ? 1 : 0

  disk_immediate_storage_class_name = local.backup_storage_class_name
  disk_sku                          = try(var.addons.values.disk_sku, null)
}

module "helpdesk" {
  source = "../modules/helpdesk"

  region               = var.deployment.region
  helpdesk_dns         = var.deployment.host
  helpdesk_xterm_dns   = var.deployment.xterm_host
  ssl_certificate_name = local.platform.ssl_certificate_name

  storage_account_name        = local.platform.storage_account_name
  storage_resource_group_name = local.platform.storage_resource_group_name
  backend_share_name          = local.platform.backend_share_name
  backend_share_gib           = local.platform.backend_share_gib
  backup_storage_class_name   = local.backup_storage_class_name

  secrets               = var.secrets
  jwt_shared_secret     = random_password.jwt_shared_secret.result
  mongodb_root_password = random_password.mongodb_root_password.result

  release_name            = try(var.helpdesk.values.release_name, null)
  namespace               = try(var.helpdesk.values.namespace, null)
  chart_version           = try(var.helpdesk.values.chart_version, null)
  upgrader_collector_rbac = try(var.helpdesk.values.upgrader_collector_rbac, null)
  azure_base_url          = try(var.helpdesk.values.azure_base_url, null)

  local_admin_email = try(trimspace(var.helpdesk.values.local_admin_email), "")

  # First-run setup's keyless Foundry LLM provider (helpdesk.values.foundry; default mode "create").
  deployment_name       = var.deployment.name
  resource_group_name   = local.platform.resource_group_name
  location              = local.platform.location
  oidc_issuer_url       = local.platform.oidc_issuer_url
  foundry               = try(var.helpdesk.values.foundry, {})
  organization_name     = try(var.helpdesk.values.organization_name, null)
  organization_industry = try(var.helpdesk.values.organization_industry, null)
  organization_country  = try(var.helpdesk.values.organization_country, null)

  xterm_enabled                        = try(var.helpdesk.values.xterm_enabled, null)
  mongodb_backup_enabled               = try(var.helpdesk.values.mongodb_backup_enabled, null)
  helpdesk_mcp_enabled                 = try(var.helpdesk.values.helpdesk_mcp_enabled, null)
  helpdesk_analytics_collector_enabled = try(var.helpdesk.values.helpdesk_analytics_collector_enabled, null)
  backend_image_tag                    = try(var.helpdesk.values.backend_image_tag, null)
  frontend_image_tag                   = try(var.helpdesk.values.frontend_image_tag, null)
  agent_image_tag                      = try(var.helpdesk.values.agent_image_tag, null)
  slack_backend_enabled                = try(var.helpdesk.values.slack_backend_enabled, null)
  slack_backend_image_tag              = try(var.helpdesk.values.slack_backend_image_tag, null)
  slack_helpdesk_default_agent         = try(var.helpdesk.values.slack_helpdesk_default_agent, null)
  slack_helpdesk_default_workspace     = try(var.helpdesk.values.slack_helpdesk_default_workspace, null)
  slack_app_portals                    = try(var.helpdesk.values.slack_app_portals, null)

  # The backup storage class must exist first, and AGIC must be running with access to the gateway.
  depends_on = [module.addons, kubernetes_annotations.agic_restart]
}
