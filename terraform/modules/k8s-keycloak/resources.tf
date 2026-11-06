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

resource "kubernetes_namespace" "keycloak" {
  count = var.create_namespace ? 1 : 0

  metadata {
    name   = var.namespace
    labels = var.labels
  }
}

locals {
  resolved_namespace = var.create_namespace ? kubernetes_namespace.keycloak[0].metadata[0].name : var.namespace
  realm_import       = var.realm_json_path != null
  realm_content      = local.realm_import ? file(var.realm_json_path) : null
  realm_content_hash = local.realm_import ? sha256(local.realm_content) : null
  image_tag_values   = var.image_tag != null ? { image = { tag = var.image_tag } } : {}
  pod_annotations = merge(
    var.pod_annotations,
    local.realm_import ? { "checksum/realm-config" = local.realm_content_hash } : {},
    var.app_association_enabled ? { "checksum/app-association-config" = local.app_association_checksum } : {},
  )
  service_host = "${var.release_name}.${local.resolved_namespace}.svc.cluster.local"
  port_suffix  = var.service_port != 80 ? ":${var.service_port}" : ""
}

resource "kubernetes_secret" "db_credentials" {
  metadata {
    name        = "${var.release_name}-db-credentials"
    namespace   = local.resolved_namespace
    labels      = var.labels
    annotations = var.db_secret_annotations
  }

  data = { db-password = var.db_password }

  lifecycle {
    ignore_changes = [data]

    precondition {
      condition     = var.db_password != null
      error_message = "db_password must be supplied."
    }
  }
}

resource "kubernetes_secret" "admin_credentials" {
  metadata {
    name        = "${var.release_name}-admin-credentials"
    namespace   = local.resolved_namespace
    labels      = var.labels
    annotations = var.admin_secret_annotations
  }

  data = { admin-password = var.admin_password }

  lifecycle {
    ignore_changes = [data]

    precondition {
      condition     = var.admin_password != null
      error_message = "admin_password must be supplied."
    }
  }
}

resource "kubernetes_config_map" "realm_import" {
  count = local.realm_import ? 1 : 0

  metadata {
    name      = "${var.release_name}-realm-import"
    namespace = local.resolved_namespace
    labels    = var.labels
  }

  data = { "realm.json" = local.realm_content }
}


# --- App association files (iOS Universal Links / Android App Links) ---
#
# Warning-level completeness check: identity inputs may be unset while they
# are procured — the files still render (placeholder) so the sidecar deploys
# and the HTTP contract is exercisable; the check re-warns until real values
# land. A precondition would be wrong here: missing inputs are a warning,
# not a plan failure.
check "app_association_inputs" {
  assert {
    condition = !var.app_association_enabled || (
      var.app_association_team_id != null &&
      var.app_association_ios_bundle_id != null &&
      var.app_association_callback_path != null &&
      var.app_association_android_package != null &&
      length(var.app_association_android_cert_fingerprints) > 0
    )
    error_message = "App association is enabled but one or more identity inputs are unset (team_id, ios_bundle_id, callback_path, android_package, android_cert_fingerprints). The association files will serve placeholder content — iOS Universal Links and Android App Links will NOT validate until real values are supplied."
  }
}

locals {
  # Fixed contract: the sidecar listens on 8081, port name "app-assoc".
  # Consumers routing a Service port through the proxy set targetPort to
  # that name. Keycloak stays on the chart-default 8080 over pod loopback.
  app_association_port      = 8081
  app_association_port_name = "app-assoc"

  app_association_aasa = jsonencode({
    applinks = {
      apps = []
      details = [
        {
          appID = "${coalesce(var.app_association_team_id, "TEAMID-NOT-SET")}.${coalesce(var.app_association_ios_bundle_id, "BUNDLE-ID-NOT-SET")}"
          paths = ["${coalesce(var.app_association_callback_path, "/CALLBACK-PATH-NOT-SET")}*"]
        }
      ]
    }
    webcredentials = {
      apps = ["${coalesce(var.app_association_team_id, "TEAMID-NOT-SET")}.${coalesce(var.app_association_ios_bundle_id, "BUNDLE-ID-NOT-SET")}"]
    }
  })

  app_association_assetlinks = jsonencode([
    {
      relation = ["delegate_permission/common.handle_all_urls"]
      target = {
        namespace                = "android_app"
        package_name             = coalesce(var.app_association_android_package, "PACKAGE-NOT-SET")
        sha256_cert_fingerprints = var.app_association_android_cert_fingerprints
      }
    }
  ])

  # Terraform interpolates ${...} but not bare $-variables — the nginx
  # config deliberately contains no ${...} sequences.
  app_association_nginx_conf = <<-EOT
    # Managed by Terraform (root-modules-tf k8s-keycloak). Do not edit.
    #
    # App-association reverse proxy in front of Keycloak:
    #   /.well-known/apple-app-site-association -> static (iOS Universal Links)
    #   /.well-known/assetlinks.json            -> static (Android App Links)
    #   everything else                         -> Keycloak 127.0.0.1:8080
    #
    # Apple/Google fetchers require HTTP 200 directly (they do NOT follow
    # redirects), Content-Type: application/json, and no auth challenge.
    server {
        listen 8081;
        server_name _;
        server_tokens off;

        location = /healthz {
            access_log off;
            default_type text/plain;
            return 200 "ok";
        }

        location = /.well-known/apple-app-site-association {
            default_type application/json;
            root /usr/share/nginx/html;
            add_header Cache-Control "public, max-age=86400" always;
        }

        location = /.well-known/assetlinks.json {
            default_type application/json;
            root /usr/share/nginx/html;
            add_header Cache-Control "public, max-age=86400" always;
        }

        # X-Forwarded-Proto passes through from the upstream load balancer;
        # overwriting it with the listener scheme would make Keycloak emit
        # http:// URLs in OIDC discovery and redirects.
        location / {
            proxy_pass http://127.0.0.1:8080;
            proxy_http_version 1.1;
            proxy_set_header Host $host;
            proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
            proxy_set_header X-Forwarded-Host $host;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_connect_timeout 5s;
            proxy_read_timeout 60s;
            proxy_send_timeout 60s;
        }
    }
  EOT

  app_association_checksum = sha256(jsonencode({
    nginx_conf = local.app_association_nginx_conf
    aasa       = local.app_association_aasa
    assetlinks = local.app_association_assetlinks
  }))

  # Separate values document (concatenated ahead of var.extra_helm_values):
  # a conditional object branch cannot unify with {} when attributes are
  # deeply nested. Chart keys used: sidecars, extraVolumes, and
  # networkPolicy.extraIngress — the chart's default policy only admits the
  # Keycloak container ports, so 8081 must be opened explicitly.
  # The unprivileged nginx image keeps pid/temp paths under /tmp, so a
  # single writable emptyDir at /tmp is the only scratch mount needed.
  app_association_helm_values = var.app_association_enabled ? [
    yamlencode({
      sidecars = [
        {
          name  = "app-association-proxy"
          image = var.app_association_nginx_image
          ports = [{
            name          = local.app_association_port_name
            containerPort = local.app_association_port
            protocol      = "TCP"
          }]
          securityContext = {
            runAsNonRoot             = true
            runAsUser                = 101
            runAsGroup               = 1001
            allowPrivilegeEscalation = false
            readOnlyRootFilesystem   = true
            capabilities = {
              drop = ["ALL"]
            }
          }
          volumeMounts = [
            {
              name      = "app-association-config"
              mountPath = "/etc/nginx/conf.d/default.conf"
              subPath   = "nginx.conf"
              readOnly  = true
            },
            {
              name      = "app-association-config"
              mountPath = "/usr/share/nginx/html/.well-known/apple-app-site-association"
              subPath   = "apple-app-site-association"
              readOnly  = true
            },
            {
              name      = "app-association-config"
              mountPath = "/usr/share/nginx/html/.well-known/assetlinks.json"
              subPath   = "assetlinks.json"
              readOnly  = true
            },
            {
              name      = "app-association-tmp"
              mountPath = "/tmp"
            },
          ]
          resources = {
            requests = {
              cpu    = "10m"
              memory = "16Mi"
            }
            limits = {
              cpu    = "100m"
              memory = "64Mi"
            }
          }
          readinessProbe = {
            httpGet             = { path = "/healthz", port = local.app_association_port }
            initialDelaySeconds = 2
            periodSeconds       = 10
            timeoutSeconds      = 2
          }
          livenessProbe = {
            httpGet             = { path = "/healthz", port = local.app_association_port }
            initialDelaySeconds = 10
            periodSeconds       = 30
            timeoutSeconds      = 3
          }
        }
      ]
      extraVolumes = [
        {
          name = "app-association-config"
          configMap = {
            name = kubernetes_config_map.app_association[0].metadata[0].name
          }
        },
        {
          name     = "app-association-tmp"
          emptyDir = {}
        },
      ]
      networkPolicy = {
        extraIngress = [
          {
            ports = [{ port = local.app_association_port }]
          }
        ]
      }
    })
  ] : []
}

resource "kubernetes_config_map" "app_association" {
  count = var.app_association_enabled ? 1 : 0

  metadata {
    name      = "${var.release_name}-app-association"
    namespace = local.resolved_namespace
    labels    = var.labels
  }

  data = {
    "nginx.conf"                 = local.app_association_nginx_conf
    "apple-app-site-association" = local.app_association_aasa
    "assetlinks.json"            = local.app_association_assetlinks
  }
}

resource "helm_release" "keycloak" {
  name             = var.release_name
  namespace        = local.resolved_namespace
  create_namespace = false
  repository       = "oci://registry-1.docker.io/bitnamicharts"
  chart            = "keycloak"
  version          = var.chart_version

  values = concat([yamlencode(merge({
    fullnameOverride = var.release_name
    replicaCount     = var.replicas
    auth = {
      adminUser         = var.admin_user
      existingSecret    = kubernetes_secret.admin_credentials.metadata[0].name
      passwordSecretKey = "admin-password"
    }
    externalDatabase = {
      host                      = var.db_endpoint
      port                      = var.db_port
      user                      = var.db_user
      database                  = var.db_name
      existingSecret            = kubernetes_secret.db_credentials.metadata[0].name
      existingSecretPasswordKey = "db-password"
    }
    postgresql = { enabled = false }
    service = {
      type  = var.service_type
      ports = { http = var.service_port }
    }
    resources = {
      requests = { cpu = var.resources_requests_cpu, memory = var.resources_requests_memory }
      limits   = { cpu = var.resources_limits_cpu, memory = var.resources_limits_memory }
    }
    keycloakConfigCli = local.realm_import ? {
      enabled           = true
      existingConfigmap = kubernetes_config_map.realm_import[0].metadata[0].name
      } : {
      enabled = false
    }
    }, local.image_tag_values, length(local.pod_annotations) > 0 ? {
    podAnnotations = local.pod_annotations
  } : {}))], local.app_association_helm_values, var.extra_helm_values)

  depends_on = [kubernetes_secret.db_credentials, kubernetes_secret.admin_credentials]
  timeout    = var.helm_timeout
  wait       = true
}
