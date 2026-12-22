variable "region" {
  description = "Azure region (rendered as config.infraRegion)"
  type        = string
}

variable "release_name" {
  description = "Helm release name"
  type        = string
  default     = "helpdesk"
  nullable    = false
}

variable "namespace" {
  description = "Kubernetes namespace for the release"
  type        = string
  default     = "helpdesk"
  nullable    = false
}

variable "chart_version" {
  description = "Helm chart version"
  type        = string
  default     = "1.0.0"
  nullable    = false
}

variable "upgrader_collector_rbac" {
  description = "Upgrade the hook-installed upgrader after helpdesk. Set false with no upgrader hook. False after an apply uninstalls it."
  type        = bool
  default     = true
  nullable    = false
}

variable "helpdesk_dns" {
  description = "DuploCloud AI DNS hostname (e.g. duplo-ai.example.com)"
  type        = string
}

variable "helpdesk_xterm_dns" {
  description = "DuploCloud AI xterm DNS hostname"
  type        = string
}

variable "ssl_certificate_name" {
  description = "Application Gateway TLS certificate the ingress uses"
  type        = string
}

# ── Storage ───────────────────────────────────────────────────────────────────
variable "storage_account_name" {
  description = "Azure Files NFS storage account"
  type        = string
}

variable "storage_resource_group_name" {
  description = "Resource group of the storage account"
  type        = string
}

variable "backend_share_name" {
  description = "NFS share for the backend volume (also mounted by the agent)"
  type        = string
}

variable "backend_share_gib" {
  description = "Size of the share in GiB"
  type        = number
}

variable "backup_storage_class_name" {
  description = "Storage class of the MongoDB backup volume (must bind Immediately)"
  type        = string
  default     = "helpdesk-disk-immediate"
  nullable    = false
}

# ── Model ─────────────────────────────────────────────────────────────────────
variable "azure_base_url" {
  description = "Microsoft Foundry Anthropic endpoint, e.g. https://<resource>.services.ai.azure.com/anthropic. Its key is secrets.azure_api_key."
  type        = string
  default     = ""
  nullable    = false
}

# Azure deploys Anthropic (Claude) models only with the organization that will use them. The Cloud Setup wizard sets
# these; they take precedence over foundry.organization.
variable "organization_name" {
  description = "Your organization's legal name. Azure requires it to deploy Anthropic (Claude) models in your subscription."
  type        = string
  default     = ""
  nullable    = false
}

variable "organization_industry" {
  description = "Your organization's industry, e.g. Technology, Financial Services or Healthcare. Azure requires it to deploy Anthropic (Claude) models."
  type        = string
  default     = ""
  nullable    = false
}

variable "organization_country" {
  description = "Two-letter country code of your organization's headquarters, e.g. US. Azure requires it to deploy Anthropic (Claude) models."
  type        = string
  default     = ""
  nullable    = false
}

# ── Authentication ────────────────────────────────────────────────────────────
# Sign-in is the local admin only; SSO is configured in DuploCloud AI after deployment.
variable "local_admin_email" {
  description = "Email of the local admin, who signs in first with secrets.local_admin_password and is the only super user"
  type        = string

  validation {
    condition     = can(regex("^[^@\\s,]+@[^@\\s,]+\\.[^@\\s,]+$", var.local_admin_email))
    error_message = "local_admin_email must be an email address."
  }
}

# ── Secrets (never rendered into the values document) ────────────────────────
variable "secrets" {
  description = "User-entered secrets: licensing_token, azure_api_key, local_admin_password, slack_app_token, slack_bot_token"
  type        = map(string)
  default     = {}
  nullable    = false
  sensitive   = true
}

variable "jwt_shared_secret" {
  description = "JWT shared secret"
  type        = string
  sensitive   = true
}

variable "mongodb_root_password" {
  description = "MongoDB root password"
  type        = string
  sensitive   = true
}

# ── Features ──────────────────────────────────────────────────────────────────
variable "xterm_enabled" {
  description = "Enable the browser terminal (served on the xterm host)"
  type        = bool
  default     = true
  nullable    = false
}

variable "mongodb_backup_enabled" {
  description = "Enable the nightly MongoDB backup CronJob"
  type        = bool
  default     = true
  nullable    = false
}

variable "helpdesk_analytics_collector_enabled" {
  description = "Run the analytics collector, which reports usage and inventory to the console"
  type        = bool
  default     = true
  nullable    = false
}

variable "helpdesk_mcp_enabled" {
  description = "Enable the helpdesk-mcp deployment"
  type        = bool
  default     = true
  nullable    = false
}

variable "backend_image_tag" {
  description = "Override for backend.image.tag. Empty string uses the chart default."
  type        = string
  default     = ""
  nullable    = false
}

variable "frontend_image_tag" {
  description = "Override for frontend.image.tag. Empty string uses the chart default."
  type        = string
  default     = ""
  nullable    = false
}

variable "agent_image_tag" {
  description = "Override for duploAgent.image.tag (the duplo-agent image). Empty string uses the chart default."
  type        = string
  default     = ""
  nullable    = false
}

# ── Slack backend ─────────────────────────────────────────────────────────────
variable "slack_backend_enabled" {
  description = "Enable the Slack backend"
  type        = bool
  default     = false
  nullable    = false
}

variable "slack_backend_image_tag" {
  description = "Slack backend image tag. Empty string uses the chart default."
  type        = string
  default     = ""
  nullable    = false
}

variable "slack_helpdesk_default_agent" {
  description = "Default agent for Slack helpdesk"
  type        = string
  default     = ""
  nullable    = false
}

variable "slack_helpdesk_default_workspace" {
  description = "Default workspace for Slack helpdesk"
  type        = string
  default     = ""
  nullable    = false
}

variable "slack_app_portals" {
  description = "Slack app portals JSON config"
  type        = string
  default     = ""
  nullable    = false
}

variable "deployment_name" {
  description = "Deployment name; prefixes the Foundry account and the backend's managed identity, and names the analytics collector instance"
  type        = string
  default     = "helpdesk"
  nullable    = false
}

variable "resource_group_name" {
  description = "Resource group for the Foundry account and the backend's managed identity (the platform's)"
  type        = string
  default     = ""
  nullable    = false
}

variable "location" {
  description = "Region of the backend's managed identity (the platform's)"
  type        = string
  default     = ""
  nullable    = false
}

variable "oidc_issuer_url" {
  description = "AKS OIDC issuer URL; the backend's managed identity trusts tokens it issues for the backend's service account"
  type        = string
  default     = ""
  nullable    = false
}

variable "foundry" {
  description = <<-EOT
    First-run setup's keyless Azure Foundry LLM provider (DUPLOAI-5822). mode: "create" (default: a Foundry account
    here; the chart's setup Job creates the Claude deployments, best-effort), "existing" (resource_id, base_url and
    deployment names of the user's own Foundry account) or "none". location: Foundry region for "create" (default: the
    deployment region if it offers Claude, else eastus2). deployments: for "create", [{name, model, version, capacity}]
    (default Sonnet 4.6, Opus 4.7, Haiku 4.5); for "existing", the deployment names. organization: { name, industry,
    country } of the organization that will use Claude; Azure requires it (the real organization's values; country is
    a two-letter code such as US) to deploy Anthropic models, so without it no Claude deployment is created.
  EOT
  type        = any
  default     = {}
  nullable    = false
}
