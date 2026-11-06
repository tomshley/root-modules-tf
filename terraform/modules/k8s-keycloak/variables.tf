# Copyright (c) 2017–present Tomshley LLC
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

variable "release_name" {
  type    = string
  default = "keycloak"
}
variable "namespace" {
  type    = string
  default = "identity"
}
variable "create_namespace" {
  type    = bool
  default = true
}
variable "chart_version" {
  type    = string
  default = "24.4.2"
}
variable "image_tag" {
  type    = string
  default = null
}
variable "db_endpoint" { type = string }
variable "db_port" {
  type    = number
  default = 5432
}
variable "db_name" { type = string }
variable "db_user" { type = string }
variable "db_password" {
  type      = string
  sensitive = true
}
variable "admin_user" {
  type    = string
  default = "admin"
}
variable "admin_password" {
  type      = string
  sensitive = true
}
variable "realm_json_path" {
  type    = string
  default = null
}
variable "service_port" {
  type    = number
  default = 80
}
variable "service_type" {
  type    = string
  default = "ClusterIP"
}
variable "replicas" {
  type    = number
  default = 1
}
variable "pod_annotations" {
  type    = map(string)
  default = {}
}
variable "labels" {
  type        = map(string)
  default     = {}
  description = "Provider-neutral labels applied to Kubernetes resources."
}
variable "db_secret_annotations" {
  type        = map(string)
  default     = {}
  description = "Annotations applied to the database credentials Secret by the provider adapter."
}
variable "admin_secret_annotations" {
  type        = map(string)
  default     = {}
  description = "Annotations applied to the admin credentials Secret by the provider adapter."
}
variable "resources_requests_cpu" {
  type    = string
  default = "500m"
}
variable "resources_requests_memory" {
  type    = string
  default = "512Mi"
}
variable "resources_limits_cpu" {
  type    = string
  default = "1000m"
}
variable "resources_limits_memory" {
  type    = string
  default = "1024Mi"
}
variable "helm_timeout" {
  type    = number
  default = 600
}
variable "extra_helm_values" {
  type    = list(string)
  default = []
}

# --- App association files (iOS Universal Links / Android App Links) ---

variable "app_association_enabled" {
  type    = bool
  default = false
}
variable "app_association_team_id" {
  type    = string
  default = null

  validation {
    condition     = var.app_association_team_id == null || can(regex("^[A-Z0-9]{10}$", var.app_association_team_id))
    error_message = "app_association_team_id must be the 10-character Apple Developer Team ID (uppercase alphanumeric), or null."
  }
}
variable "app_association_ios_bundle_id" {
  type    = string
  default = null
}
variable "app_association_callback_path" {
  type    = string
  default = null

  validation {
    condition     = var.app_association_callback_path == null || can(regex("^/[^?#]*[^?#*]$", var.app_association_callback_path))
    error_message = "app_association_callback_path must start with '/' and contain no query, fragment, or trailing '*' (the AASA wildcard is appended by the module)."
  }
}
variable "app_association_android_package" {
  type    = string
  default = null
}
variable "app_association_android_cert_fingerprints" {
  type    = list(string)
  default = []
}
variable "app_association_nginx_image" {
  type    = string
  default = "nginxinc/nginx-unprivileged:1.28-alpine@sha256:7377697a821c131a924a7105fafbe7414db4e9fcc77a6f08f776f33f141ec3f8"
}
