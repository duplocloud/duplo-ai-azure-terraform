output "release_name" {
  description = "Helm release name"
  value       = helm_release.helpdesk.name
}

output "chart_version" {
  description = "Helm chart version"
  value       = helm_release.helpdesk.version
}

output "release_status" {
  description = "Helm release status"
  value       = helm_release.helpdesk.status
}

output "rendered_values" {
  description = "Rendered Helm values document. Contains no secrets: those are passed as sensitive set values."
  value       = local.rendered_values
}

output "values_preview_keys" {
  description = "Non-sensitive preview of what is set: top-level values keys plus backend.extraEnv.<NAME> entries"
  value = concat(
    keys(yamldecode(local.rendered_values)),
    [for e in local.extra_env : "backend.extraEnv.${e.name}"],
    [for s in local.sensitive_entries : s.label if startswith(s.label, "backend.extraEnv.")]
  )
}

output "sensitive_value_labels" {
  description = "Labels (never values) of the secrets passed to Helm as sensitive set values"
  value       = [for s in local.sensitive_entries : s.label]
}

output "upgrader_release" {
  description = "Upgrader chart path, version, and RBAC flags, or null when that upgrade is skipped (for tests)"
  value = try({
    chart   = helm_release.upgrader_collector_rbac[0].chart
    version = helm_release.upgrader_collector_rbac[0].version
    set     = { for s in helm_release.upgrader_collector_rbac[0].set : s.name => s.value }
  }, null)
}

output "foundry" {
  description = "First-run setup's Azure Foundry LLM provider: what was created and granted (for tests and audits)"
  value = {
    mode               = local.foundry_mode
    account_created    = local.foundry_create
    account_id         = local.foundry_account_id
    base_url           = local.foundry_base_url
    subdomain          = local.foundry_subdomain
    location           = local.foundry_location
    kind               = try(azurerm_cognitive_account.foundry[0].kind, "")
    local_auth_enabled = try(azurerm_cognitive_account.foundry[0].local_auth_enabled, null)
    identity_client_id = try(azurerm_user_assigned_identity.backend[0].client_id, "")
    federated_subject  = try(azurerm_federated_identity_credential.backend[0].subject, "")
    federated_issuer   = try(azurerm_federated_identity_credential.backend[0].issuer, "")
    roles              = concat([for r in azurerm_role_assignment.foundry_user : r.role_definition_name], [for r in azurerm_role_assignment.foundry_contributor : r.role_definition_name])
    role_scope         = try(azurerm_role_assignment.foundry_user[0].scope, "")
  }
}
