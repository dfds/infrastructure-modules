data "external" "blaster_configmap" {
  count = length(var.blaster_configmap_s3_bucket) > 0 ? 1 : 0

  program = ["python3", "${path.module}/aws_auth_configmap.py", "query"]
  query = {
    region   = data.aws_region.current.region
    role_arn = var.aws_assume_role_arn
    bucket   = var.blaster_configmap_s3_bucket
    key      = var.blaster_configmap_key
  }
}

locals {
  configmap_triggers = {
    kubeconfig        = sha256(local.kubeconfig_admin_template)
    default_configmap = sha256(local.default_auth_cm_template)
    script            = filesha256("${path.module}/aws_auth_configmap.py")
    bucket            = var.blaster_configmap_s3_bucket
    key               = var.blaster_configmap_key
    s3_configmap      = length(var.blaster_configmap_s3_bucket) > 0 ? data.external.blaster_configmap[0].result.sha256 : "missing"
  }
}

resource "terraform_data" "enable-workers-default" {
  count            = length(var.blaster_configmap_s3_bucket) > 0 ? 0 : 1
  triggers_replace = local.configmap_triggers

  provisioner "local-exec" {
    command = "python3 \"${path.module}/aws_auth_configmap.py\" apply"
    environment = {
      AWS_AUTH_REGION            = data.aws_region.current.region
      AWS_AUTH_ROLE_ARN          = var.aws_assume_role_arn
      AWS_AUTH_BUCKET            = var.blaster_configmap_s3_bucket
      AWS_AUTH_KEY               = var.blaster_configmap_key
      AWS_AUTH_EXPECTED_SHA256   = self.triggers_replace.s3_configmap
      AWS_AUTH_KUBECONFIG        = local.kubeconfig_admin_template
      AWS_AUTH_DEFAULT_CONFIGMAP = local.default_auth_cm_template
    }
  }
}

resource "terraform_data" "enable-workers-from-s3" {
  count            = length(var.blaster_configmap_s3_bucket) > 0 ? 1 : 0
  triggers_replace = local.configmap_triggers

  provisioner "local-exec" {
    command = "python3 \"${path.module}/aws_auth_configmap.py\" apply"
    environment = {
      AWS_AUTH_REGION            = data.aws_region.current.region
      AWS_AUTH_ROLE_ARN          = var.aws_assume_role_arn
      AWS_AUTH_BUCKET            = var.blaster_configmap_s3_bucket
      AWS_AUTH_KEY               = var.blaster_configmap_key
      AWS_AUTH_EXPECTED_SHA256   = self.triggers_replace.s3_configmap
      AWS_AUTH_KUBECONFIG        = local.kubeconfig_admin_template
      AWS_AUTH_DEFAULT_CONFIGMAP = local.default_auth_cm_template
    }
  }
}

moved {
  from = null_resource.enable-workers-default
  to   = terraform_data.enable-workers-default
}

moved {
  from = null_resource.enable-workers-from-s3
  to   = terraform_data.enable-workers-from-s3
}
