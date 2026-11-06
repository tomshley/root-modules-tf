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
  description = "Name of the Helm release and prefix for all K8s resources (secrets, configmap). Must be unique within the namespace when deploying multiple Keycloak instances."
  type        = string
  default     = "keycloak"

  validation {
    condition     = can(regex("^[a-z]([a-z0-9]*(-[a-z0-9]+)*)?$", var.release_name)) && length(var.release_name) <= 53
    error_message = "release_name must be a valid DNS label (lowercase alphanumeric + hyphens, max 53 chars)."
  }
}

variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for Keycloak"
  type        = string
  default     = "identity"
}

variable "create_namespace" {
  description = "Whether to create the namespace if it does not exist"
  type        = bool
  default     = true
}

variable "keycloak_chart_version" {
  description = "Bitnami Keycloak Helm chart version"
  type        = string
  default     = "24.4.2"
}

variable "keycloak_image_tag" {
  description = "Keycloak container image tag (overrides chart default)"
  type        = string
  default     = null
}

# --- Database connection (from aws-eks-aurora-cluster outputs) ---

variable "db_secret_arn" {
  description = "Secrets Manager ARN containing database credentials (username, password, host, port, dbname). From aws-eks-aurora-cluster master_secret_arn output."
  type        = string
}

variable "db_endpoint" {
  description = "Aurora cluster writer endpoint. From aws-eks-aurora-cluster cluster_endpoint output."
  type        = string
}

variable "db_port" {
  description = "Aurora cluster port. From aws-eks-aurora-cluster port output."
  type        = number
  default     = 5432
}

variable "db_name" {
  description = "Database name for Keycloak. From aws-eks-aurora-cluster database_name output."
  type        = string
}

variable "db_user" {
  description = "Database user for Keycloak. Must match the master username in the Aurora cluster secret."
  type        = string
}

variable "db_password" {
  description = "Database password for Keycloak. When null, resolved from Secrets Manager via db_secret_arn at plan time — no ExternalSecretsOperator required for first apply. Note: ignore_changes on the K8s secret data means subsequent changes to this variable are not applied — taint kubernetes_secret.db_credentials to rotate."
  type        = string
  default     = null
  sensitive   = true
}

# --- Admin credentials ---

variable "admin_secret_arn" {
  description = "Secrets Manager ARN containing Keycloak admin credentials (username, password). Required when admin_password is null."
  type        = string
  default     = null
}

variable "admin_user" {
  description = "Keycloak admin username"
  type        = string
  default     = "admin"
}

variable "admin_password" {
  description = "Keycloak admin password. When null, resolved from Secrets Manager via admin_secret_arn at plan time — no ExternalSecretsOperator required for first apply. Note: ignore_changes on the K8s secret data means subsequent changes to this variable are not applied — taint kubernetes_secret.admin_credentials to rotate."
  type        = string
  default     = null
  sensitive   = true
}

# --- Realm import ---

variable "realm_json_path" {
  description = "Local filesystem path to the realm JSON file to import. Set to null to skip realm import. Resolved by Terraform file() relative to the root module working directory — use path.module in the consumer to build an absolute path."
  type        = string
  default     = null
}

# --- Networking ---

variable "service_port" {
  description = "Kubernetes Service port for Keycloak HTTP. Reflects the Bitnami chart default (HTTP/80). Override if TLS termination or a non-standard port is configured via extra_helm_values."
  type        = number
  default     = 80

  validation {
    condition     = var.service_port >= 1 && var.service_port <= 65535
    error_message = "service_port must be a valid TCP port (1-65535)."
  }
}

variable "service_type" {
  description = "Kubernetes Service type for Keycloak (ClusterIP, LoadBalancer, NodePort)"
  type        = string
  default     = "ClusterIP"

  validation {
    condition     = contains(["ClusterIP", "LoadBalancer", "NodePort"], var.service_type)
    error_message = "service_type must be one of: ClusterIP, LoadBalancer, NodePort."
  }
}

variable "replicas" {
  description = "Number of Keycloak replicas"
  type        = number
  default     = 1

  validation {
    condition     = var.replicas >= 1
    error_message = "replicas must be at least 1."
  }
}

variable "pod_annotations" {
  description = "Additional annotations applied to the Keycloak pod template (chart podAnnotations). Deep-merged with module-managed annotations; the realm-import checksum annotation wins on key conflict so realm-change rolling restarts are preserved. Common uses: scheduler hints such as karpenter.sh/do-not-disrupt=true to keep a single-replica deployment from being voluntarily disrupted, service-mesh sidecar injection, or metrics scrape config."
  type        = map(string)
  default     = {}
}

# --- Resource limits ---

variable "resources_requests_cpu" {
  description = "CPU request for Keycloak pods"
  type        = string
  default     = "500m"
}

variable "resources_requests_memory" {
  description = "Memory request for Keycloak pods"
  type        = string
  default     = "512Mi"
}

variable "resources_limits_cpu" {
  description = "CPU limit for Keycloak pods"
  type        = string
  default     = "1000m"
}

variable "resources_limits_memory" {
  description = "Memory limit for Keycloak pods"
  type        = string
  default     = "1024Mi"
}

variable "helm_timeout" {
  description = "Helm release timeout in seconds. Keycloak runs DB migrations on first boot, so the default is higher than lightweight chart modules."
  type        = number
  default     = 600
}

variable "extra_helm_values" {
  description = "Additional Helm values YAML strings appended after module-managed values. Last value wins (standard Helm merge semantics). Use for TLS, ingress, extra env vars, or any chart value not exposed as a module variable."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Additional tags applied as Kubernetes labels to all managed resources"
  type        = map(string)
  default     = {}
}

# --- App association files (iOS Universal Links / Android App Links) ---
#
# Deploys an nginx sidecar in the Keycloak pod that serves the two
# platform association files required for HTTPS OAuth callbacks:
#   /.well-known/apple-app-site-association  (iOS)
#   /.well-known/assetlinks.json            (Android)
# All other traffic is reverse-proxied to the Keycloak container in the
# same pod (127.0.0.1:8080). The sidecar listens on container port 8081
# with the Kubernetes port name "app-assoc" — consumers wiring an
# NLB/Service listener through the proxy must set their Service port's
# targetPort to "app-assoc" (see app_association_port_name output).
#
# Serving requirements enforced by Apple/Google (missing any one fails
# validation silently): HTTP 200 directly (no redirects — Apple's fetcher
# does not follow them), Content-Type: application/json, and public
# unauthenticated access. The nginx config satisfies all three.

variable "app_association_enabled" {
  description = "Deploy the nginx app-association sidecar alongside Keycloak. Serves /.well-known/apple-app-site-association and /.well-known/assetlinks.json from a ConfigMap and reverse-proxies all other traffic to Keycloak on 127.0.0.1:8080. When enabled, the module also opens the sidecar's container port (8081, name \"app-assoc\") in the chart's NetworkPolicy — the default policy only admits the Keycloak container ports."
  type        = bool
  default     = false
}

variable "app_association_team_id" {
  description = "Apple Developer Team ID for the app that will handle the OAuth callback (10-character identifier from the Apple Developer Membership page). Rendered into the AASA file's appID entries. May be null while the ID is being procured — the AASA still serves valid JSON with a placeholder, and a plan-time check warns; iOS Universal Links will not validate until the real value is supplied."
  type        = string
  default     = null

  validation {
    condition     = var.app_association_team_id == null || can(regex("^[A-Z0-9]{10}$", var.app_association_team_id))
    error_message = "app_association_team_id must be the 10-character Apple Developer Team ID (uppercase alphanumeric), or null."
  }
}

variable "app_association_ios_bundle_id" {
  description = "iOS app bundle identifier rendered into the AASA file (combined with team_id as \"<team_id>.<bundle_id>\"). May be null while the app identity is being confirmed — see app_association_team_id for the placeholder behavior."
  type        = string
  default     = null
}

variable "app_association_callback_path" {
  description = "Path prefix of the OAuth callback inside the app, rendered into the AASA file's applinks paths as \"<path>*\". Must match the redirect URI path registered on the Keycloak client (e.g. \"/mobile/oauthredirect\")."
  type        = string
  default     = null

  validation {
    condition     = var.app_association_callback_path == null || can(regex("^/[^?#]*[^?#*]$", var.app_association_callback_path))
    error_message = "app_association_callback_path must start with '/' and contain no query, fragment, or trailing '*' (the AASA wildcard is appended by the module)."
  }
}

variable "app_association_android_package" {
  description = "Android app package name rendered into assetlinks.json. May be null while the app identity is being confirmed — see app_association_team_id for the placeholder behavior."
  type        = string
  default     = null
}

variable "app_association_android_cert_fingerprints" {
  description = "SHA-256 fingerprints (colon-separated hex, as printed by keytool -list -v) of the Android signing certificates authorized for the app link. Multiple entries are allowed (e.g. staging debug key + production release key). May be empty while the fingerprints are being procured — assetlinks.json serves an empty fingerprint list and Android verification fails (with a plan-time warning) until real values are supplied."
  type        = list(string)
  default     = []
}

variable "app_association_nginx_image" {
  description = "Container image for the app-association sidecar. Must be an unprivileged nginx image (nginxinc/nginx-unprivileged): the sidecar runs non-root with a read-only root filesystem, and that image keeps nginx's pid file and all temp paths under /tmp so a single writable emptyDir mounted at /tmp suffices. The stock nginx image declares VOLUME /var/cache/nginx, which stays root-owned 0755 and makes it unusable for a hardened non-root sidecar. Pinned by digest for supply-chain determinism; override to move to a newer version."
  type        = string
  default     = "nginxinc/nginx-unprivileged:1.28-alpine@sha256:7377697a821c131a924a7105fafbe7414db4e9fcc77a6f08f776f33f141ec3f8"
}
