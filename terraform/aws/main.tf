# EPHEMERAL lab stack. Apply at the start of a session, DESTROY at the end.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

provider "aws" {
  region = var.region
  default_tags { tags = { Project = "sentinelpay" } }
}

variable "region" { default = "ap-south-1" }
variable "email" { type = string }
variable "k8s_version" { default = "1.36" }
variable "private_nodes" { default = true } # true = prod style (NAT Gateway, about $0.06/h)
variable "my_ip_cidr" { type = string }     # who may reach the Kubernetes API, e.g. 1.2.3.4/32

data "aws_availability_zones" "az" { state = "available" }

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name             = "sentinelpay"
  cidr             = "10.20.0.0/16"
  azs              = slice(data.aws_availability_zones.az.names, 0, 2)
  public_subnets   = ["10.20.0.0/24", "10.20.1.0/24"]
  private_subnets  = ["10.20.10.0/24", "10.20.11.0/24"]
  database_subnets = ["10.20.20.0/24", "10.20.21.0/24"]

  enable_nat_gateway      = var.private_nodes
  single_nat_gateway      = true # cost trade-off; prod uses one per AZ
  map_public_ip_on_launch = !var.private_nodes

  # Stateless firewall on the DB subnets: only Postgres from inside the VPC
  database_dedicated_network_acl = true
  database_inbound_acl_rules = [{ rule_number = 100, rule_action = "allow", protocol = "tcp",
  from_port = 5432, to_port = 5432, cidr_block = "10.20.0.0/16" }]
  database_outbound_acl_rules = [{ rule_number = 100, rule_action = "allow", protocol = "tcp",
  from_port = 1024, to_port = 65535, cidr_block = "10.20.0.0/16" }]

  public_subnet_tags  = { "kubernetes.io/role/elb" = 1 }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = 1 }
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = "sentinelpay"
  kubernetes_version = var.k8s_version
  vpc_id             = module.vpc.vpc_id
  subnet_ids         = var.private_nodes ? module.vpc.private_subnets : module.vpc.public_subnets

  endpoint_public_access                   = true
  endpoint_public_access_cidrs             = [var.my_ip_cidr]
  enable_cluster_creator_admin_permissions = true

  enabled_log_types                      = ["api", "audit", "authenticator"]
  cloudwatch_log_group_retention_in_days = 3
  create_kms_key                         = false
  encryption_config                      = null

  addons = {
    coredns                = {}
    kube-proxy             = {}
    metrics-server         = {}
    eks-pod-identity-agent = { before_compute = true }
    vpc-cni = {
      before_compute       = true
      configuration_values = jsonencode({ enableNetworkPolicy = "true" })
    }
  }

  eks_managed_node_groups = {
    main = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = ["m7i-flex.large"] # allowed on the Free plan: 2 vCPU / 8 GiB
      min_size       = 2
      desired_size   = 2
      max_size       = 3
    }
  }
}

# Cluster Autoscaler permissions, handed to the pod through EKS Pod Identity
resource "aws_iam_role" "autoscaler" {
  name = "sentinelpay-cluster-autoscaler"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow",
  Principal = { Service = "pods.eks.amazonaws.com" }, Action = ["sts:AssumeRole", "sts:TagSession"] }] })
}
resource "aws_iam_role_policy" "autoscaler" {
  role = aws_iam_role.autoscaler.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Resource = "*", Action = [
      "autoscaling:DescribeAutoScalingGroups", "autoscaling:DescribeAutoScalingInstances",
      "autoscaling:DescribeLaunchConfigurations", "autoscaling:DescribeScalingActivities",
      "autoscaling:DescribeTags", "ec2:DescribeImages", "ec2:DescribeInstanceTypes",
    "ec2:DescribeLaunchTemplateVersions", "ec2:GetInstanceTypesFromInstanceRequirements", "eks:DescribeNodegroup"] },
    { Effect = "Allow", Resource = "*",
      Action = ["autoscaling:SetDesiredCapacity", "autoscaling:TerminateInstanceInAutoScalingGroup"],
    Condition = { StringEquals = { "aws:ResourceTag/k8s.io/cluster-autoscaler/sentinelpay" = "owned" } } }
  ] })
}
resource "aws_eks_pod_identity_association" "autoscaler" {
  cluster_name    = module.eks.cluster_name
  namespace       = "kube-system"
  service_account = "cluster-autoscaler"
  role_arn        = aws_iam_role.autoscaler.arn
}

resource "aws_security_group" "db" {
  name   = "sentinelpay-db"
  vpc_id = module.vpc.vpc_id
  ingress {
    description     = "Postgres from EKS nodes only"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }
}

resource "aws_db_instance" "pg" {
  identifier                  = "sentinelpay"
  engine                      = "postgres"
  engine_version              = "17"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  storage_type                = "gp3"
  storage_encrypted           = true
  db_name                     = "payments"
  username                    = "payadmin"
  manage_master_user_password = true # password lives in Secrets Manager, not in code or state
  db_subnet_group_name        = module.vpc.database_subnet_group_name
  vpc_security_group_ids      = [aws_security_group.db.id]
  multi_az                    = false # set true for the failover drill, then back
  backup_retention_period     = 1
  skip_final_snapshot         = true
  publicly_accessible         = false
  apply_immediately           = true
}

resource "aws_sns_topic" "alerts" { name = "sentinelpay-alerts" }
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.email
}
resource "aws_cloudwatch_metric_alarm" "db_cpu" {
  alarm_name          = "sentinelpay-db-cpu"
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  dimensions          = { DBInstanceIdentifier = aws_db_instance.pg.identifier }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

output "db_host" { value = aws_db_instance.pg.address }
output "db_secret_arn" { value = aws_db_instance.pg.master_user_secret[0].secret_arn }
