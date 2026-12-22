mock_provider "helm" {}
# Mock-only: the upgrader CronJob is only known after the bootstrap hook installs it.
mock_provider "kubernetes" {
  mock_data "kubernetes_resource" {
    defaults = {
      object = {
        metadata = {
          labels = {
            "helm.sh/chart"             = "helpdesk-upgrader-0.6.28"
            "app.kubernetes.io/version" = "0.6.28"
          }
        }
        spec = {
          jobTemplate = {
            spec = {
              template = {
                spec = {
                  containers = [{
                    image = "quay.io/duplocloud/duplo-helpdesk-upgrader:0.6.28"
                  }]
                }
              }
            }
          }
        }
      }
    }
  }
}
mock_provider "azurerm" {
  mock_resource "azurerm_user_assigned_identity" {
    defaults = { client_id = "11111111-2222-3333-4444-555555555555", principal_id = "99999999-0000-0000-0000-000000000000", id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/acme-helpdesk-backend" }
  }
  mock_resource "azurerm_cognitive_account" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.CognitiveServices/accounts/acme-helpdesk-foundry" }
  }
}
# Mock-only: the mock cannot honour `length`, so assertions check the configured length.
mock_provider "random" {}

override_data {
  target = data.terraform_remote_state.platform
  values = {
    outputs = {
      resource_group_name         = "acme-rg"
      location                    = "westus2"
      cluster_name                = "acme-aks"
      cluster_endpoint            = "https://acme-aks.hcp.westus2.azmk8s.io:443"
      cluster_ca_certificate      = "Y2E="
      app_gateway_public_ip       = "20.0.0.2"
      ssl_certificate_name        = "helpdesk-tls"
      storage_account_name        = "stacmenfsabc123"
      storage_resource_group_name = "acme-rg"
      backend_share_name          = "backend"
      backend_share_gib           = 200
      dns_mode                    = "external"
      agic_restart_key            = "2026-11-27T00:00:00Z"
      oidc_issuer_url             = "https://westus2.oic.prod-aks.azure.com/tenant/acme/"
    }
  }
}

variables {
  deployment = {
    name       = "acme"
    region     = "westus2"
    host       = "helpdesk.example.com"
    xterm_host = "xterm.example.com"
    account_id = "00000000-0000-0000-0000-000000000000"
  }
  state = {
    bucket              = "tfstate123"
    region              = "westus2"
    platform_key        = "helpdesk/platform.tfstate"
    resource_group_name = "tfstate-rg"
    container_name      = "tfstate"
  }
  addons = { mode = "create", values = {} }
  helpdesk = {
    mode = "create"
    values = {
      local_admin_email = "admin@example.com"
      azure_base_url    = "https://acme.services.ai.azure.com/anthropic"
    }
  }
  secrets = {
    local_admin_password = "admin-pw"
    azure_api_key        = "foundry-key"
  }
}

run "local_admin_and_foundry" {
  command = apply

  assert {
    condition     = module.helpdesk.chart_version == "1.0.0"
    error_message = "chart_version must default to helpdesk chart 1.0.0"
  }

  assert {
    condition     = length(kubernetes_annotations.agic_restart) == 1 && kubernetes_annotations.agic_restart[0].template_annotations["duplocloud.net/agic-roles-propagated"] == "2026-11-27T00:00:00Z"
    error_message = "AGIC should be restarted once, keyed on the platform's agic_restart_key"
  }

  assert {
    condition     = kubernetes_annotations.agic_restart[0].metadata[0].namespace == "kube-system" && kubernetes_annotations.agic_restart[0].metadata[0].name == "ingress-appgw-deployment" && kubernetes_annotations.agic_restart[0].kind == "Deployment"
    error_message = "the restart should target the AKS AGIC add-on deployment"
  }

  assert {
    condition     = length(module.addons) == 1
    error_message = "addons module should be created"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).secrets.googleClientId == "" && yamldecode(module.helpdesk.rendered_values).secrets.microsoftClientId == "" && yamldecode(module.helpdesk.rendered_values).secrets.microsoftTenantId == ""
    error_message = "Google and Microsoft sign-in must stay off."
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).config.authSuperUsers == "admin@example.com"
    error_message = "the local admin should be the only super user"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).config.azureBaseUrl == "https://acme.services.ai.azure.com/anthropic"
    error_message = "the Foundry endpoint should be rendered"
  }

  assert {
    condition     = contains(module.helpdesk.sensitive_value_labels, "backend.extraEnv.Authentication__LocalAdminPassword") && contains(module.helpdesk.sensitive_value_labels, "secrets.azureApiKey")
    error_message = "the admin password and model key should be sensitive set values"
  }

  assert {
    condition     = !strcontains(module.helpdesk.rendered_values, "admin-pw") && !strcontains(module.helpdesk.rendered_values, "foundry-key")
    error_message = "secrets must never be rendered into the values document"
  }

  assert {
    condition     = !contains(module.helpdesk.sensitive_value_labels, "secrets.licensingToken")
    error_message = "an absent licensing token should not be set"
  }

  assert {
    condition = yamldecode(module.helpdesk.rendered_values).upgrader.bootstrap == {
      enabled = true
      values  = { channels = { initialChannel = "hdst-stable" } }
    }
    error_message = "the upgrader hook is on and this install enrolls on hdst-stable"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).duploAgent.securityContext == { appArmorProfile = { type = "Unconfined" } }
    error_message = "the agent container runs AppArmor-unconfined so its bwrap sandbox can mount"
  }

  assert {
    condition     = !can(yamldecode(module.helpdesk.rendered_values).duploAgent.image)
    error_message = "without agent_image_tag the duplo-agent image must use the chart default"
  }

  # Auth and the service account stay with the chart: license first, cloud identity second.
  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).collector == { enabled = true, product = { instance = "acme" } }
    error_message = "the analytics collector runs by default, reporting as the deployment, with the chart's auth"
  }

  assert {
    condition     = module.helpdesk.upgrader_release.chart == "helpdesk-upgrader" && module.helpdesk.upgrader_release.version == "0.6.28"
    error_message = "the duplo-helpdesk-upgrader image keeps the helpdesk-upgrader chart path and the installed chart version"
  }

  assert {
    condition = (
      module.helpdesk.upgrader_release.set["rbac.clusterScope"] == "true"
      && module.helpdesk.upgrader_release.set["rbac.clusterScopeExtensions.collectorK8s"] == "true"
      && module.helpdesk.upgrader_release.set["rbac.namespaceScopeExtensions.collectorK8s"] == "true"
    )
    error_message = "a default install turns clusterScope and both collector Kubernetes grants on"
  }
}

run "collector_disabled" {
  command = apply

  variables {
    helpdesk = {
      mode = "create"
      values = {
        local_admin_email                    = "admin@example.com"
        helpdesk_analytics_collector_enabled = false
      }
    }
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).collector == { enabled = false, product = { instance = "acme" } }
    error_message = "helpdesk_analytics_collector_enabled = false turns the collector off and keeps its instance"
  }

  assert {
    condition = (
      module.helpdesk.upgrader_release.set["rbac.clusterScope"] == "true"
      && module.helpdesk.upgrader_release.set["rbac.clusterScopeExtensions.collectorK8s"] == "false"
      && module.helpdesk.upgrader_release.set["rbac.namespaceScopeExtensions.collectorK8s"] == "false"
    )
    error_message = "collector off keeps clusterScope on and leaves both collector Kubernetes grants off"
  }
}

run "upgrader_duplo_ai_chart" {
  command = apply

  override_data {
    target = module.helpdesk.data.kubernetes_resource.helpdesk_upgrader[0]
    values = {
      object = {
        metadata = {
          labels = {
            "helm.sh/chart"             = "helpdesk-upgrader-0.6.28"
            "app.kubernetes.io/version" = "0.6.28"
          }
        }
        spec = {
          jobTemplate = {
            spec = {
              template = {
                spec = {
                  containers = [{
                    image = "quay.io/duplocloud/duplo-ai-upgrader:0.6.28"
                  }]
                }
              }
            }
          }
        }
      }
    }
  }

  assert {
    condition = (
      module.helpdesk.upgrader_release.chart == "duplo-ai-upgrader-chart"
      && module.helpdesk.upgrader_release.version == "0.6.28"
    )
    error_message = "a duplo-ai-upgrader image uses the duplo-ai-upgrader-chart path and keeps the installed chart version"
  }
}

# Chart 0.2.24 has no upgrader hook, so the CronJob is absent. The data source
# fails on a missing object, and this flag skips that read.
run "chart_without_upgrader_hook" {
  command = plan

  variables {
    helpdesk = {
      mode = "create"
      values = {
        local_admin_email       = "admin@example.com"
        chart_version           = "0.2.24"
        upgrader_collector_rbac = false
      }
    }
  }

  assert {
    condition     = module.helpdesk.chart_version == "0.2.24" && module.helpdesk.upgrader_release == null
    error_message = "upgrader_collector_rbac = false must skip the collector RBAC upgrade"
  }
}

run "image_tag_overrides" {
  command = apply

  variables {
    helpdesk = {
      mode = "create"
      values = {
        local_admin_email  = "admin@example.com"
        backend_image_tag  = "b-1.2.3"
        frontend_image_tag = "f-1.2.3"
        agent_image_tag    = "a-1.2.3"
      }
    }
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).duploAgent.image.tag == "a-1.2.3"
    error_message = "agent_image_tag must set duploAgent.image.tag"
  }
  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).duploAgent.securityContext == { appArmorProfile = { type = "Unconfined" } }
    error_message = "the agent tag must not replace the rest of the duploAgent block"
  }
  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).backend.image.tag == "b-1.2.3" && yamldecode(module.helpdesk.rendered_values).frontend.image.tag == "f-1.2.3"
    error_message = "backend and frontend tags must still be set"
  }
}

run "azure_ingress_and_storage" {
  command = apply

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).ingress.className == "azure-application-gateway"
    error_message = "the ingress should use the Application Gateway ingress class"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).ingress.annotations["appgw.ingress.kubernetes.io/appgw-ssl-certificate"] == "helpdesk-tls"
    error_message = "the ingress should reference the gateway certificate"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).ingress.annotations["appgw.ingress.kubernetes.io/request-timeout"] == "1900"
    error_message = "the gateway holds a request open 1900 s, longer than the agent's ask_human callback (1860 s)"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).ingress.annotations["alb.ingress.kubernetes.io/ssl-redirect"] == null
    error_message = "the chart's AWS ALB annotation should be removed"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).backend.persistence.existingClaim == "helpdesk-backend-static"
    error_message = "the backend should use the static NFS claim"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).duploAgent.persistence.existingClaim == "helpdesk-backend-static" && yamldecode(module.helpdesk.rendered_values).backend.persistence.size == "200Gi"
    error_message = "the agent should share the backend claim, sized from the share"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).mongodbBackup.storage.storageClass == "helpdesk-disk-immediate"
    error_message = "the backup volume should use the Immediate-binding class"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).xterm.hostname == "https://xterm.example.com"
    error_message = "xterm should be served on the xterm host"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).bedrockSubscription.enabled == false
    error_message = "AWS-only components should be off"
  }
}

run "local_login" {
  command = apply

  variables {
    helpdesk = {
      mode   = "create"
      values = { local_admin_email = " admin@example.com " }
    }
    secrets = { local_admin_password = "pw", licensing_token = "lic" }
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).backend.extraEnv[0].name == "Authentication__LocalAdminEmail"
    error_message = "local login should render the admin email env var"
  }

  assert {
    condition     = contains(module.helpdesk.sensitive_value_labels, "backend.extraEnv.Authentication__LocalAdminPassword") && contains(module.helpdesk.sensitive_value_labels, "secrets.licensingToken")
    error_message = "the admin password and licensing token should be sensitive set values"
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).backend.extraEnv[0].value == "admin@example.com"
    error_message = "the admin email should be trimmed"
  }
}

run "addons_existing" {
  command = apply

  variables {
    addons = { mode = "existing", values = {} }
  }

  assert {
    condition     = length(module.addons) == 0
    error_message = "existing mode should not create the add-ons"
  }
}

run "external_dns_records" {
  command = apply

  assert {
    condition     = length(output.dns_records) == 2 && output.dns_records[0].name == "helpdesk.example.com" && output.dns_records[1].name == "xterm.example.com" && alltrue([for r in output.dns_records : r.type == "A" && r.value == "20.0.0.2"])
    error_message = "external DNS should output A records for both hosts"
  }

  assert {
    condition     = output.helpdesk_url == "https://helpdesk.example.com"
    error_message = "helpdesk_url should use the host"
  }
}

run "generated_secrets" {
  command = apply

  assert {
    condition     = random_password.mongodb_root_password.length == 32 && random_password.mongodb_root_password.special == false
    error_message = "the MongoDB password must be URI-safe"
  }

  assert {
    condition     = contains(module.helpdesk.sensitive_value_labels, "mongodb.auth.rootPassword") && contains(module.helpdesk.sensitive_value_labels, "secrets.jwtSharedSecret")
    error_message = "generated secrets should be passed as sensitive set values"
  }
}

run "rejects_sso_login_method" {
  command = plan

  variables {
    helpdesk = { mode = "create", values = { login_method = "microsoft", microsoft_client_id = "mid", local_admin_email = "admin@example.com" } }
  }

  expect_failures = [var.helpdesk]
}

run "rejects_missing_admin_email" {
  command = plan

  variables {
    helpdesk = { mode = "create", values = {} }
  }

  expect_failures = [var.helpdesk]
}

run "rejects_null_admin_email" {
  command = plan

  variables {
    helpdesk = { mode = "create", values = { local_admin_email = null } }
  }

  expect_failures = [var.helpdesk]
}

run "rejects_bad_admin_email" {
  command = plan

  variables {
    helpdesk = { mode = "create", values = { local_admin_email = "not-an-email" } }
  }

  expect_failures = [var.helpdesk]
}

run "requires_admin_password" {
  command = plan

  variables {
    secrets = { azure_api_key = "foundry-key" }
  }

  expect_failures = [var.secrets]
}

run "foundry_requires_key" {
  command = plan

  variables {
    secrets = { local_admin_password = "admin-pw" }
  }

  expect_failures = [var.helpdesk]
}

run "plans_without_platform_outputs" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform
    values = { outputs = {} }
  }

  assert {
    condition     = length(output.dns_records) == 0
    error_message = "with no platform state the app root should still plan (for destroy)"
  }

  assert {
    condition     = length(kubernetes_annotations.agic_restart) == 0
    error_message = "no restart key (adopted cluster, or no platform state) means no AGIC restart"
  }
}

# First-run setup (DUPLOAI-5822): a keyless Azure Foundry LLM provider. Terraform creates what always succeeds (the
# Foundry account, the backend's managed identity and its roles); the chart's setup Job creates the Claude deployments
# best-effort, so a subscription that can't deploy Anthropic models never fails the apply.
run "foundry_create" {
  command = apply

  assert {
    condition = yamldecode(module.helpdesk.rendered_values).firstRunSetup.llm.azureFoundry == {
      baseUrl   = "https://${module.helpdesk.foundry.subdomain}.services.ai.azure.com/anthropic"
      clientId  = "11111111-2222-3333-4444-555555555555"
      accountId = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/acme-rg/providers/Microsoft.CognitiveServices/accounts/acme-helpdesk-foundry"
      deployments = [
        { name = "claude-sonnet-4-6", model = "claude-sonnet-4-6", version = "1", capacity = 80 },
        { name = "claude-opus-4-7", model = "claude-opus-4-7", version = "1", capacity = 40 },
        { name = "claude-haiku-4-5", model = "claude-haiku-4-5", version = "20251001", capacity = 80 },
      ]
      organization = { name = "", industry = "", country = "" }
    }
    error_message = "the chart's first-run setup must get the Foundry endpoint, the identity, the account and the deployments to create"
  }
  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).firstRunSetup.activeDeadlineSeconds == 840
    error_message = "the setup Job's deadline must stay under the helm_release timeout"
  }
  assert {
    condition = (
      yamldecode(module.helpdesk.rendered_values).backend.podLabels == { "azure.workload.identity/use" = "true" }
      && yamldecode(module.helpdesk.rendered_values).backend.serviceAccount.annotations == { "azure.workload.identity/client-id" = "11111111-2222-3333-4444-555555555555" }
      && yamldecode(module.helpdesk.rendered_values).backend.serviceAccount.name == "helpdesk-backend"
    )
    error_message = "the backend must sign in as its managed identity through AKS workload identity"
  }
  assert {
    condition = (
      module.helpdesk.foundry.mode == "create"
      && module.helpdesk.foundry.kind == "AIServices"
      && module.helpdesk.foundry.local_auth_enabled == false
      && toset(module.helpdesk.foundry.roles) == toset(["Cognitive Services User", "Cognitive Services Contributor"])
      && module.helpdesk.foundry.federated_subject == "system:serviceaccount:helpdesk:helpdesk-backend"
      && module.helpdesk.foundry.federated_issuer == "https://westus2.oic.prod-aks.azure.com/tenant/acme/"
    )
    error_message = "create: a keyless AIServices account, the identity federated to the backend's service account, with data-plane and deployment rights on that account only"
  }
  assert {
    condition     = output.foundry.account_created == true
    error_message = "the Foundry details must be an app output"
  }
  assert {
    condition     = module.helpdesk.foundry.location == "eastus2"
    error_message = "a region without Claude (westus2) falls back to eastus2"
  }
}

run "foundry_existing" {
  command = apply

  variables {
    helpdesk = {
      mode = "create"
      values = {
        local_admin_email = "admin@example.com"
        foundry = {
          mode        = "existing"
          resource_id = "/subscriptions/s/resourceGroups/theirs/providers/Microsoft.CognitiveServices/accounts/theirs"
          base_url    = "https://theirs.services.ai.azure.com/anthropic"
          deployments = ["claude-sonnet-4-6", "claude-haiku-4-5"]
        }
      }
    }
  }

  assert {
    condition = yamldecode(module.helpdesk.rendered_values).firstRunSetup.llm == {
      azureFoundry = { baseUrl = "https://theirs.services.ai.azure.com/anthropic", clientId = "11111111-2222-3333-4444-555555555555" }
      models       = [{ id = "claude-sonnet-4-6" }, { id = "claude-haiku-4-5" }]
    }
    error_message = "existing: setup uses the given resource and deployments and creates none"
  }
  assert {
    condition     = module.helpdesk.foundry.account_created == false && module.helpdesk.foundry.roles == ["Cognitive Services User"] && module.helpdesk.foundry.role_scope == "/subscriptions/s/resourceGroups/theirs/providers/Microsoft.CognitiveServices/accounts/theirs"
    error_message = "existing: no account, only the data-plane role on the given resource"
  }
}

run "foundry_none" {
  command = apply

  variables {
    helpdesk = { mode = "create", values = { local_admin_email = "admin@example.com", foundry = { mode = "none" } } }
  }

  assert {
    condition     = !can(yamldecode(module.helpdesk.rendered_values).firstRunSetup.llm) && !can(yamldecode(module.helpdesk.rendered_values).backend.podLabels)
    error_message = "none: no LLM provider seeded and no workload identity"
  }
  assert {
    condition     = module.helpdesk.foundry.mode == "none" && module.helpdesk.foundry.account_created == false
    error_message = "none: nothing created"
  }
}

run "foundry_existing_requires_ids" {
  command = plan

  variables {
    helpdesk = { mode = "create", values = { local_admin_email = "admin@example.com", foundry = { mode = "existing" } } }
  }

  expect_failures = [var.helpdesk]
}

# Azure deploys Claude only with the organization that will use it (name, industry, two-letter country code).
run "foundry_organization" {
  command = apply

  variables {
    helpdesk = { mode = "create", values = { local_admin_email = "admin@example.com", foundry = { organization = { name = "Contoso", industry = "Law", country = "us" } } } }
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).firstRunSetup.llm.azureFoundry.organization == { name = "Contoso", industry = "Law", country = "US" }
    error_message = "the organization must reach the chart's first-run setup, country upper-cased"
  }
}

run "foundry_organization_rejects_bad_country" {
  command = plan

  variables {
    helpdesk = { mode = "create", values = { local_admin_email = "admin@example.com", foundry = { organization = { name = "Contoso", industry = "Law", country = "United States" } } } }
  }

  expect_failures = [var.helpdesk]
}

# The Cloud Setup wizard sets the organization as flat values (it can't edit the foundry object).
run "foundry_organization_from_wizard" {
  command = apply

  variables {
    helpdesk = { mode = "create", values = { local_admin_email = "admin@example.com", organization_name = " Contoso ", organization_industry = "Law", organization_country = "us" } }
  }

  assert {
    condition     = yamldecode(module.helpdesk.rendered_values).firstRunSetup.llm.azureFoundry.organization == { name = "Contoso", industry = "Law", country = "US" }
    error_message = "the wizard's organization values must reach the chart's first-run setup, trimmed and the country upper-cased"
  }
}

run "foundry_organization_from_wizard_rejects_bad_country" {
  command = plan

  variables {
    helpdesk = { mode = "create", values = { local_admin_email = "admin@example.com", organization_name = "Contoso", organization_industry = "Law", organization_country = "USA" } }
  }

  expect_failures = [var.helpdesk]
}
