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

output "release_name" { value = helm_release.keycloak.name }
output "release_namespace" { value = helm_release.keycloak.namespace }
output "release_version" { value = helm_release.keycloak.version }
output "release_status" { value = helm_release.keycloak.status }
output "keycloak_service_name" { value = helm_release.keycloak.name }
output "keycloak_service_port" { value = var.service_port }
output "base_url" { value = "http://${local.service_host}${local.port_suffix}" }
output "jwks_uri_template" { value = "http://${local.service_host}${local.port_suffix}/realms/{realm}/protocol/openid-connect/certs" }
output "admin_console_url" { value = "http://${local.service_host}${local.port_suffix}/admin" }
output "app_association_port_name" { value = local.app_association_port_name }
output "app_association_config_map_name" { value = var.app_association_enabled ? kubernetes_config_map.app_association[0].metadata[0].name : null }
