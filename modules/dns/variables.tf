variable "hostnames" {
  description = "Hostnames to point at the gateway"
  type        = list(string)
}

variable "ip_address" {
  description = "Gateway public IP"
  type        = string
}

variable "zone_name" {
  description = "Existing Azure DNS zone (e.g. example.com) that contains the hostnames"
  type        = string
  default     = ""
  nullable    = false
}

variable "zone_resource_group_name" {
  description = "Resource group of the Azure DNS zone"
  type        = string
  default     = ""
  nullable    = false
}

variable "ttl" {
  description = "Record TTL in seconds"
  type        = number
  default     = 300
  nullable    = false
}

variable "tags" {
  description = "Tags for the A records. Azure DNS drops tag names with special characters, so use letters and digits only."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for k in keys(var.tags) : can(regex("^[0-9A-Za-z]+$", k))])
    error_message = "Azure DNS tag names may use letters and digits only."
  }
}
