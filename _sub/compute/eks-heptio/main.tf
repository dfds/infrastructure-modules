# --------------------------------------------------
# Kubeconfig
# --------------------------------------------------

resource "local_file" "kubeconfig_admin" {
  content  = local.kubeconfig_admin_template
  filename = local.temp_kubeconfig_path

  # The path ${var.kubeconfig_path} is OS and user context-depdendent. This causes problems e.g. when executed locally.
  # The path to the config file might be different than in the state, causing Terraform to fail refreshing state for the KUBECONFIG file.
  # The current workaround is to generate the file in a relative but non-expanded path, and move it using a script.

  provisioner "local-exec" {
    command = "bash -c '${path.module}/move_kubeconfig.sh ${local.temp_kubeconfig_path} ${var.kubeconfig_path}'"
  }
}


# --------------------------------------------------
# AWS auth configmap - default or from Blaster S3 bucket
# --------------------------------------------------

locals {
  path_default_configmap = "${path.cwd}/default-auth-cm.yaml"
}

resource "local_file" "default-configmap" {
  content  = local.default_auth_cm_template
  filename = local.path_default_configmap
}

resource "terraform_data" "enable-workers-default" {
  count = length(var.blaster_configmap_s3_bucket) > 0 ? 0 : 1

  provisioner "local-exec" {
    command = "kubectl --kubeconfig ${var.kubeconfig_path} apply -f ${local.path_default_configmap}"
  }

  depends_on = [
    local_file.kubeconfig_admin,
    local_file.default-configmap,
  ]
}

resource "terraform_data" "enable-workers-from-s3" {
  count = length(var.blaster_configmap_s3_bucket) > 0 ? 1 : 0

  # Terraform does not seem to re-run script, unless a trigger is defined
  triggers_replace = {
    timestamp = timestamp()
  }

  provisioner "local-exec" {
    command = "bash ${path.module}/apply_blaster_configmap.sh ${data.aws_region.current.region} ${var.kubeconfig_path} ${var.blaster_configmap_s3_bucket} ${var.blaster_configmap_key} ${local.path_default_configmap} ${var.aws_assume_role_arn}"
    quiet   = true
  }

  depends_on = [
    local_file.kubeconfig_admin,
    local_file.default-configmap,
  ]
}

moved {
  from = null_resource.enable-workers-default
  to   = terraform_data.enable-workers-default
}

moved {
  from = null_resource.enable-workers-from-s3
  to   = terraform_data.enable-workers-from-s3
}
