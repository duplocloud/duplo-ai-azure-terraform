# First-run setup (DUPLOAI-5822): a keyless Azure Foundry LLM provider, so the first ticket on a fresh install works.
#
# Terraform creates only what always succeeds: the Foundry account, the backend's managed identity (AKS workload
# identity) and its roles. The chart's setup Job creates the Claude deployments, best-effort: a subscription that is
# not allowed to deploy Anthropic models must never fail this apply and leave a new prospect stuck. The Job logs why
# and the install comes up without an LLM provider.

locals {
  foundry_mode   = try(var.foundry.mode, "create")
  foundry_on     = local.foundry_mode != "none" && var.resource_group_name != "" && var.oidc_issuer_url != ""
  foundry_create = local.foundry_on && local.foundry_mode == "create"

  # Regions that offer the Claude models through Foundry (GlobalStandard), checked 2026-11-28.
  foundry_claude_regions = ["eastus2", "westus3", "swedencentral"]
  foundry_location = try(var.foundry.location, "") != "" ? var.foundry.location : (
    contains(local.foundry_claude_regions, var.region) ? var.region : "eastus2"
  )

  # Capacity is in thousands of tokens per minute; capacity 1 rate-limits every agent turn. These match the standard
  # GlobalStandard Claude quota (Sonnet and Haiku 80, Opus 40); with less quota the setup Job deploys what is left.
  foundry_default_deployments = [
    { name = "claude-sonnet-4-6", model = "claude-sonnet-4-6", version = "1", capacity = 80 },
    { name = "claude-opus-4-7", model = "claude-opus-4-7", version = "1", capacity = 40 },
    { name = "claude-haiku-4-5", model = "claude-haiku-4-5", version = "20251001", capacity = 80 },
  ]
  # create: what the setup Job deploys; existing: the user's deployment names, registered as models.
  foundry_deployments = local.foundry_mode == "create" ? [
    for d in try(var.foundry.deployments, local.foundry_default_deployments) : {
      name     = d.name
      model    = try(d.model, d.name)
      version  = tostring(d.version)
      capacity = try(tonumber(d.capacity), 1)
    }
  ] : []
  foundry_existing_models = local.foundry_mode == "existing" ? [for n in try(var.foundry.deployments, []) : { id = n }] : []

  # Azure deploys Claude only with the organization that will use it; the setup Job sends it on each deployment.
  # The wizard's flat organization_* values win over foundry.organization.
  foundry_organization = {
    name     = trimspace(coalesce(var.organization_name, try(tostring(var.foundry.organization.name), ""), " "))
    industry = trimspace(coalesce(var.organization_industry, try(tostring(var.foundry.organization.industry), ""), " "))
    country  = upper(trimspace(coalesce(var.organization_country, try(tostring(var.foundry.organization.country), ""), " ")))
  }

  # Globally unique subdomain, stable per deployment and resource group.
  foundry_subdomain = lower(substr("${var.deployment_name}-helpdesk-${substr(sha1("${var.resource_group_name}/${var.deployment_name}"), 0, 6)}", 0, 63))

  # The chart's backend service account: its fullname rule (the release name, plus "-helpdesk" unless it contains it)
  # and "-backend". Set explicitly in the values so the federated credential's subject can't drift from it.
  chart_fullname          = trimsuffix(substr(strcontains(var.release_name, "helpdesk") ? var.release_name : "${var.release_name}-helpdesk", 0, 63), "-")
  backend_service_account = "${local.chart_fullname}-backend"

  foundry_account_id = local.foundry_create ? azurerm_cognitive_account.foundry[0].id : try(var.foundry.resource_id, "")
  foundry_base_url   = local.foundry_create ? "https://${local.foundry_subdomain}.services.ai.azure.com/anthropic" : try(var.foundry.base_url, "")
}

resource "azurerm_user_assigned_identity" "backend" {
  count = local.foundry_on ? 1 : 0

  name                = "${var.deployment_name}-helpdesk-backend"
  resource_group_name = var.resource_group_name
  location            = var.location
}

resource "azurerm_federated_identity_credential" "backend" {
  count = local.foundry_on ? 1 : 0

  name                      = "helpdesk-backend"
  user_assigned_identity_id = azurerm_user_assigned_identity.backend[0].id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.oidc_issuer_url
  subject                   = "system:serviceaccount:${var.namespace}:${local.backend_service_account}"
}

resource "azurerm_cognitive_account" "foundry" {
  count = local.foundry_create ? 1 : 0

  name                  = local.foundry_subdomain
  resource_group_name   = var.resource_group_name
  location              = local.foundry_location
  kind                  = "AIServices"
  sku_name              = "S0"
  custom_subdomain_name = local.foundry_subdomain
  # Keyless: only Entra ID tokens (the backend's managed identity) can call it.
  local_auth_enabled = false
}

# Data plane: the backend mints tokens for the Anthropic endpoint each ticket turn.
resource "azurerm_role_assignment" "foundry_user" {
  count = local.foundry_on ? 1 : 0

  scope                = local.foundry_account_id
  role_definition_name = "Cognitive Services User"
  principal_id         = azurerm_user_assigned_identity.backend[0].principal_id
  principal_type       = "ServicePrincipal"
}

# Control plane, on this account only: the setup Job creates the Claude deployments.
resource "azurerm_role_assignment" "foundry_contributor" {
  count = local.foundry_create ? 1 : 0

  scope                = azurerm_cognitive_account.foundry[0].id
  role_definition_name = "Cognitive Services Contributor"
  principal_id         = azurerm_user_assigned_identity.backend[0].principal_id
  principal_type       = "ServicePrincipal"
}
