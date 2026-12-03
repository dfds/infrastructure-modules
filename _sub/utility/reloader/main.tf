# --------------------------------------------------
# Create YAML files to be picked up by Flux CD
# --------------------------------------------------
resource "github_repository_file" "reloader_helm" {
  repository          = var.repo_name
  branch              = local.repo_branch
  file                = "${local.cluster_repo_path}/${local.app_install_name}-helm.yaml"
  content             = templatefile("${path.module}/values/app-helm.yaml", {
  path                = local.app_helm_path
  })
  overwrite_on_create = true
}

resource "github_repository_file" "reloader_helm_install" {
  repository          = var.repo_name
  branch              = local.repo_branch
  file                = "${local.helm_repo_path}/kustomization.yaml"
  content             = templatefile("${path.module}/values/helm-install.yaml", {
  path                = local.helm_install
  })
  overwrite_on_create = true
}
