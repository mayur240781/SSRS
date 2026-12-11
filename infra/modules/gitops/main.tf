resource "azurerm_kubernetes_cluster_extension" "flux" {
  name           = "flux"
  cluster_id     = var.cluster_id
  extension_type = "microsoft.flux"

  # source-controller pulls the app's Helm chart from ACR as the Flux identity.
  configuration_settings = {
    "workloadIdentity.enable"        = "true"
    "workloadIdentity.azureClientId" = var.flux_client_id
  }
}

resource "azurerm_kubernetes_flux_configuration" "this" {
  name       = "bandhan-qacoe"
  cluster_id = var.cluster_id
  namespace  = "flux-system"
  scope      = "cluster"

  git_repository {
    url                      = var.repository_url
    reference_type           = "branch"
    reference_value          = var.branch
    sync_interval_in_seconds = 60
  }

  kustomizations {
    name                       = "infrastructure"
    path                       = "./gitops/infrastructure"
    sync_interval_in_seconds   = 120
    retry_interval_in_seconds  = 60
    garbage_collection_enabled = true
  }

  kustomizations {
    name                       = "apps"
    path                       = "./gitops/apps/${var.environment}"
    depends_on                 = ["infrastructure"]
    sync_interval_in_seconds   = 60
    retry_interval_in_seconds  = 60
    garbage_collection_enabled = true

    post_build {
      substitute = var.substitutions
    }
  }

  depends_on = [azurerm_kubernetes_cluster_extension.flux]
}
