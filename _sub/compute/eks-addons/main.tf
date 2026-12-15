resource "aws_eks_addon" "vpc-cni" {
  cluster_name  = var.cluster_name
  addon_name    = "vpc-cni"
  addon_version = local.vpccni_version
  configuration_values = jsonencode({
    "env" = {
      "ENABLE_PREFIX_DELEGATION"      = tostring(true)
      "NETWORK_POLICY_ENFORCING_MODE" = "standard" # default allow policy, change to "strict" default deny policy (see https://docs.aws.amazon.com/eks/latest/userguide/cni-network-policy-configure.html#cni-network-policy-configure-policy)
    }
    "enableNetworkPolicy" = "true" # see https://docs.aws.amazon.com/eks/latest/userguide/cni-network-policy-configure.html#enable-network-policy-parameter
    "nodeAgent" = {
      "healthProbeBindAddr" = "8163" # this port must be free on node
      "metricsBindAddr"     = "8162" # this port must be free on node
    }
  })
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
}

resource "aws_eks_addon" "coredns" {
  cluster_name  = var.cluster_name
  addon_name    = "coredns"
  addon_version = local.coredns_version
  configuration_values = jsonencode({
    autoScaling = {
      enabled     = true
      minReplicas = 2
      maxReplicas = 5
    }
  })
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
}

resource "aws_eks_addon" "kube-proxy" {
  cluster_name                = var.cluster_name
  addon_name                  = "kube-proxy"
  addon_version               = local.kubeproxy_version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
}

resource "aws_eks_addon" "aws-ebs-csi-driver" {
  cluster_name                = var.cluster_name
  addon_name                  = "aws-ebs-csi-driver"
  addon_version               = local.awsebscsidriver_version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  service_account_role_arn    = aws_iam_role.ebs-csi-driver-role.arn
  configuration_values = jsonencode({
    node = {
      metadataSources = "kubernetes" # IMDS is no longer available for AL2023, because of hop limit of 1
    }
    sidecars = {
      snapshotter = {
        resources = {
          requests = {
            cpu    = "10m"
            memory = var.ebs_csi_snapshotter_memory
          }
          limits = {
            memory = var.ebs_csi_snapshotter_memory
          }
        }
      }
    }
  })

  depends_on = [
    aws_iam_role_policy_attachment.managed-ebs-csi-driver-policy
  ]
}

resource "aws_eks_addon" "aws-efs-csi-driver" {
  cluster_name                = var.cluster_name
  addon_name                  = "aws-efs-csi-driver"
  addon_version               = local.awsefscsidriver_version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  service_account_role_arn    = aws_iam_role.efs-csi-driver-role.arn
  configuration_values = jsonencode({
    node = {
      updateStrategy = {
        type = "RollingUpdate"
        rollingUpdate = {
          maxUnavailable = "10%"
        }
      }
    }
  })

  depends_on = [
    aws_iam_role_policy_attachment.managed-efs-csi-driver-policy
  ]
}

# Roles & policies
# https://docs.aws.amazon.com/eks/latest/userguide/csi-iam-role.html

data "aws_caller_identity" "this" {
}

locals {
  oidc_issuer = trim(var.eks_openid_connect_provider_url, "https://")
}

data "aws_iam_policy_document" "ebs-csi-driver-assume-role-policy" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.this.account_id}:oidc-provider/${local.oidc_issuer}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer}:sub"
      values   = ["system:serviceaccount:kube-system:ebs-csi-controller-sa"]
    }
  }
}

resource "aws_iam_role" "ebs-csi-driver-role" {
  name        = "eks-${var.cluster_name}-ebs-csi-driver"
  description = "Role the EBS CSI driver assumes"

  assume_role_policy = data.aws_iam_policy_document.ebs-csi-driver-assume-role-policy.json
}

resource "aws_iam_role_policy_attachment" "managed-ebs-csi-driver-policy" {
  role       = aws_iam_role.ebs-csi-driver-role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

resource "aws_iam_role_policy" "ebs-csi-driver-kms" {
  count = var.ebs_csi_kms_arn != "" ? 1 : 0
  name  = "ebs-csi-driver-kms-policy"
  role  = aws_iam_role.ebs-csi-driver-role.name

  policy = data.aws_iam_policy_document.ebs-csi-driver-kms-policy[0].json
}

data "aws_iam_policy_document" "ebs-csi-driver-kms-policy" {
  count = var.ebs_csi_kms_arn != "" ? 1 : 0
  statement {
    actions = [
      "kms:CreateGrant",
      "kms:ListGrants",
      "kms:RevokeGrant"
    ]

    resources = [var.ebs_csi_kms_arn]
    effect    = "Allow"

    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }
  statement {
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:DescribeKey"
    ]
    resources = [var.ebs_csi_kms_arn]
    effect    = "Allow"
  }
}



### AWS EFS CSI driver
data "aws_iam_policy_document" "efs-csi-driver-assume-role-policy" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.this.account_id}:oidc-provider/${local.oidc_issuer}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer}:sub"
      values   = ["system:serviceaccount:kube-system:efs-csi-controller-sa"]
    }
  }
}

resource "aws_iam_role" "efs-csi-driver-role" {
  name        = "eks-${var.cluster_name}-efs-csi-driver"
  description = "Role the EFS CSI driver assumes"

  assume_role_policy = data.aws_iam_policy_document.efs-csi-driver-assume-role-policy.json
}

resource "aws_iam_role_policy_attachment" "managed-efs-csi-driver-policy" {
  role       = aws_iam_role.efs-csi-driver-role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEFSCSIDriverPolicy"
}

# Storage classes

resource "kubernetes_storage_class_v1" "csi-gp3" {
  metadata {
    name = "csi-gp3"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = "true"
    }
  }
  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = "true"

  parameters = {
    type = "gp3"
  }

  depends_on = [
    aws_eks_addon.aws-ebs-csi-driver
  ]
}

# This storage class is coming from the EKS addon,
# but we need to patch it to not be the default storage class,
# since it uses gp2 which we don't want to use.
resource "kubernetes_annotations" "gp2-not-default" {
  api_version = "storage.k8s.io/v1"
  kind        = "StorageClass"
  force       = "true"

  metadata {
    name = "gp2"
  }
  annotations = {
    "storageclass.kubernetes.io/is-default-class" = "false"
  }

  depends_on = [
    aws_eks_addon.aws-ebs-csi-driver
  ]
}

resource "kubernetes_storage_class_v1" "csi-efs" {
  metadata {
    name = "csi-efs"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = "false"
    }
  }
  storage_provisioner    = "efs.csi.aws.com"
  reclaim_policy         = "Delete" # ?
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = "true"
  parameters = {
    provisioningMode      = "efs-ap"
    fileSystemId          = var.efs_fs_id
    directoryPerms        = "700"
    gidRangeStart         = "1000"
    gidRangeEnd           = "2000000"
    basePath              = "/namespaces"
    subPathPattern        = "$${.PVC.namespace}/$${.PVC.name}"
    ensureUniqueDirectory = "true"
    reuseAccessPoint      = "false"
  }
  mount_options = ["tls"]
  depends_on = [
    aws_eks_addon.aws-efs-csi-driver
  ]
}

# Pod identity
resource "aws_eks_addon" "pod_identity" {
  cluster_name                = var.cluster_name
  addon_name                  = "eks-pod-identity-agent"
  addon_version               = local.podidentity_version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
}
