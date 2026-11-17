#####################################################################################
# SageMaker Unified Studio — Multi-Account Deployment Example
#
# Architecture:
#   Account A (Domain)   — SMUS domain, Tooling blueprint, project profiles, projects
#   Account B (Producer) — Delegated blueprints: DataLake, LakehouseCatalog,
#                          RedshiftServerless, EmrServerless, EmrOnEc2, Workflows
#   Account C (Consumer) — Delegated blueprints: DataLake, LakehouseCatalog,
#                          Workflows, MLExperiments
#
# Use enable_account_b / enable_account_c flags to deploy incrementally.
# For example, to test only Domain + Producer:
#   enable_account_b = true
#   enable_account_c = false
#####################################################################################

#####################################################################################
# Providers — one per account, using AWS CLI profiles
#
# Configure your ~/.aws/config with profiles for each account, e.g.:
#
#   [profile domain-account]
#   sso_start_url = https://my-org.awsapps.com/start
#   sso_account_id = 111111111111
#   sso_role_name = AdministratorAccess
#   region = us-east-1
#
#   [profile producer-account]
#   sso_start_url = https://my-org.awsapps.com/start
#   sso_account_id = 222222222222
#   sso_role_name = AdministratorAccess
#   region = us-east-1
#
#   [profile consumer-account]
#   ...
#
# Then set the profile names in your terraform.tfvars:
#   aws_profile_account_a = "domain-account"
#   aws_profile_account_b = "producer-account"
#   aws_profile_account_c = "consumer-account"
#####################################################################################

# Account A — Domain account (always required)
provider "aws" {
  alias   = "account_a"
  region  = var.aws_region
  profile = var.aws_profile_account_a
  default_tags {
    tags = merge(var.tags, {
      Project   = "SMUS-Multi-Account"
      ManagedBy = "Terraform"
      Account   = "domain"
    })
  }
}

provider "awscc" {
  alias   = "account_a"
  region  = var.aws_region
  profile = var.aws_profile_account_a
}

# Account B — Producer account
provider "aws" {
  alias   = "account_b"
  region  = var.aws_region
  profile = var.aws_profile_account_b
  default_tags {
    tags = merge(var.tags, {
      Project   = "SMUS-Multi-Account"
      ManagedBy = "Terraform"
      Account   = "producer"
    })
  }
}

provider "awscc" {
  alias   = "account_b"
  region  = var.aws_region
  profile = var.aws_profile_account_b
}

# Account C — Consumer account
provider "aws" {
  alias   = "account_c"
  region  = var.aws_region
  profile = var.aws_profile_account_c
  default_tags {
    tags = merge(var.tags, {
      Project   = "SMUS-Multi-Account"
      ManagedBy = "Terraform"
      Account   = "consumer"
    })
  }
}

provider "awscc" {
  alias   = "account_c"
  region  = var.aws_region
  profile = var.aws_profile_account_c
}

#####################################################################################
# VPCs
# Account A: use existing SageMaker VPC (already created by console wizard)
# Account B/C: create new VPCs matching the SMUS wizard layout
#####################################################################################

# Look up existing SMUS VPC in Account A
data "aws_vpc" "account_a" {
  provider = aws.account_a

  filter {
    name   = "tag:Name"
    values = ["SageMakerUnifiedStudioVPC"]
  }
}

data "aws_subnets" "account_a_private" {
  provider = aws.account_a

  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.account_a.id]
  }
  filter {
    name   = "tag:Name"
    values = ["SageMakerUnifiedStudioPrivateSubnet*"]
  }
}

module "vpc_account_b" {
  count  = var.enable_account_b ? 1 : 0
  source = "../../modules/vpc"
  providers = {
    aws = aws.account_b
  }

  name_prefix = "SageMakerUnifiedStudio"
  tags        = var.tags
}

module "vpc_account_c" {
  count  = var.enable_account_c ? 1 : 0
  source = "../../modules/vpc"
  providers = {
    aws = aws.account_c
  }

  name_prefix = "SageMakerUnifiedStudio"
  tags        = var.tags
}

#####################################################################################
# Blueprint ID Lookups (run against Account A — the domain account)
# DataZone ListEnvironmentBlueprints requires domain-account credentials.
#####################################################################################

data "aws_datazone_environment_blueprint" "account_b" {
  provider  = aws.account_a
  for_each  = local.account_b_blueprints
  domain_id = module.domain.domain_id
  name      = each.value.blueprint_name
  managed   = true
}

data "aws_datazone_environment_blueprint" "account_b_tooling" {
  provider  = aws.account_a
  for_each  = local.account_b_tooling
  domain_id = module.domain.domain_id
  name      = "Tooling"
  managed   = true
}

#####################################################################################
# Phase 1: Domain + Tooling in Account A (always deployed)
#####################################################################################

module "domain" {
  source = "../.."
  providers = {
    aws    = aws.account_a
    awscc  = awscc.account_a
    random = random
  }

  domain_name = var.domain_name
  description = "Multi-account SMUS domain with producer and consumer projects"
  vpc_id      = data.aws_vpc.account_a.id
  subnet_ids  = data.aws_subnets.account_a_private.ids
  enable_sso  = var.enable_sso

  tags = var.tags
}

#####################################################################################
# Per-Account S3 Buckets
# Each associated account gets its own sagemaker-studio bucket, matching the
# layout the SMUS console wizard creates. The Tooling blueprint in each account
# references its local bucket, avoiding cross-account S3 access entirely.
#####################################################################################

#checkov:skip=CKV2_AWS_61:Lifecycle configuration not required for tooling storage
#checkov:skip=CKV2_AWS_62:Event notifications not required for tooling storage
#checkov:skip=CKV_AWS_144:Cross-region replication not required for tooling storage
resource "aws_s3_bucket" "account_b" {
  provider = aws.account_b
  count    = var.enable_account_b ? 1 : 0
  bucket   = "sagemaker-studio-${var.account_b_id}-${var.aws_region}"

  tags = merge(var.tags, {
    Purpose = "SageMaker Unified Studio Domain Storage"
  })
}

#tfsec:ignore:aws-s3-encryption-customer-key
resource "aws_s3_bucket_server_side_encryption_configuration" "account_b" {
  provider = aws.account_b
  count    = var.enable_account_b ? 1 : 0
  bucket   = aws_s3_bucket.account_b[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "account_b" {
  provider = aws.account_b
  count    = var.enable_account_b ? 1 : 0
  bucket   = aws_s3_bucket.account_b[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "account_b" {
  provider                = aws.account_b
  count                   = var.enable_account_b ? 1 : 0
  bucket                  = aws_s3_bucket.account_b[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

#####################################################################################
# Phase 2: Account B — Producer (gated by enable_account_b)
#####################################################################################

# Share the domain with Account B via RAM (required before Account B can call DataZone APIs)
resource "aws_ram_resource_share" "account_b" {
  provider = aws.account_a
  count    = var.enable_account_b ? 1 : 0

  name                      = "DataZone-EXTENDED_ACCESS-${module.domain.domain_id}-account-b"
  allow_external_principals = false
  permission_arns           = ["arn:aws:ram::aws:permission/AWSRAMPermissionsAmazonDatazoneDomainExtendedServiceAccess"]

  tags = var.tags
}

resource "aws_ram_resource_association" "account_b_domain" {
  provider = aws.account_a
  count    = var.enable_account_b ? 1 : 0

  resource_share_arn = aws_ram_resource_share.account_b[0].arn
  resource_arn       = module.domain.domain_arn
}

resource "aws_ram_principal_association" "account_b" {
  provider = aws.account_a
  count    = var.enable_account_b ? 1 : 0

  resource_share_arn = aws_ram_resource_share.account_b[0].arn
  principal          = var.account_b_id
}

# Bootstrap IAM roles in Account B with trust back to Account A
module "bootstrap_account_b" {
  count  = var.enable_account_b ? 1 : 0
  source = "../../modules/blueprint-bootstrap"
  providers = {
    aws = aws.account_b
  }

  domain_id         = module.domain.domain_id
  domain_account_id = var.account_a_id
  tags              = var.tags

  depends_on = [aws_ram_principal_association.account_b]
}

# Configure blueprints in Account B (including Tooling — required for ON_CREATE blueprints)
locals {
  account_b_blueprints = var.enable_account_b ? {
    data_lake = { blueprint_name = "DataLake" }
  } : {}

  # Tooling is separate because it needs global_parameters (query execution role)
  account_b_tooling = var.enable_account_b ? {
    tooling = { blueprint_name = "Tooling" }
  } : {}

  account_b_regional_params = var.enable_account_b ? {
    (var.aws_region) = {
      vpc_id     = module.vpc_account_b[0].vpc_id
      subnet_ids = module.vpc_account_b[0].private_subnet_ids
      s3_uri     = "s3://${aws_s3_bucket.account_b[0].id}"
    }
  } : {}
}

# Tooling blueprint in Account B — needs global_parameters so uses awscc provider path
module "tooling_blueprint_account_b" {
  source   = "../../modules/blueprint"
  for_each = local.account_b_tooling
  providers = {
    aws   = aws.account_b
    awscc = awscc.account_b
    time  = time
  }

  domain_id         = module.domain.domain_id
  domain_account_id = var.account_a_id
  blueprint_name    = "Tooling"

  environment_blueprint_id = data.aws_datazone_environment_blueprint.account_b_tooling["tooling"].id

  regional_parameters = local.account_b_regional_params

  global_parameters = {}

  manage_access_role_arn = module.bootstrap_account_b[0].manage_access_role_arn
  provisioning_role_arn  = module.bootstrap_account_b[0].provisioning_role_arn

  domain_unit_ids        = [module.domain.domain_root_unit_id]
  create_policy_grant    = false
  skip_subnet_validation = true

  tags = var.tags
}

module "blueprints_account_b" {
  source   = "../../modules/blueprint"
  for_each = local.account_b_blueprints
  providers = {
    aws   = aws.account_b
    awscc = awscc.account_b
    time  = time
  }

  domain_id         = module.domain.domain_id
  domain_account_id = var.account_a_id
  blueprint_name    = each.value.blueprint_name

  # Pre-resolved from Account A — avoids cross-account ListEnvironmentBlueprints call
  environment_blueprint_id = data.aws_datazone_environment_blueprint.account_b[each.key].id

  regional_parameters = local.account_b_regional_params

  manage_access_role_arn = module.bootstrap_account_b[0].manage_access_role_arn
  provisioning_role_arn  = module.bootstrap_account_b[0].provisioning_role_arn

  # Cross-account: pass domain_unit_ids explicitly
  domain_unit_ids = [module.domain.domain_root_unit_id]

  # Policy grants created separately using Account A's provider
  create_policy_grant = false

  # VPC is created in the same apply — subnet IDs aren't known at plan time
  skip_subnet_validation = true

  tags = var.tags
}

# Policy grants for Account B blueprints (domain-level, runs in Account A)
resource "awscc_datazone_policy_grant" "account_b_blueprints" {
  provider = awscc.account_b
  for_each = local.account_b_blueprints

  domain_identifier = module.domain.domain_id
  entity_type       = "ENVIRONMENT_BLUEPRINT_CONFIGURATION"
  entity_identifier = module.blueprints_account_b[each.key].entity_id
  policy_type       = "CREATE_ENVIRONMENT_FROM_BLUEPRINT"

  detail = {
    create_environment_from_blueprint = jsonencode({})
  }

  principal = {
    project = {
      project_designation = "CONTRIBUTOR"
      project_grant_filter = {
        domain_unit_filter = {
          domain_unit                = module.domain.domain_root_unit_id
          include_child_domain_units = true
        }
      }
    }
  }

  depends_on = [module.blueprints_account_b]
}

# Policy grant for Tooling blueprint in Account B
resource "awscc_datazone_policy_grant" "account_b_tooling" {
  provider = awscc.account_b
  for_each = local.account_b_tooling

  domain_identifier = module.domain.domain_id
  entity_type       = "ENVIRONMENT_BLUEPRINT_CONFIGURATION"
  entity_identifier = module.tooling_blueprint_account_b[each.key].entity_id
  policy_type       = "CREATE_ENVIRONMENT_FROM_BLUEPRINT"

  detail = {
    create_environment_from_blueprint = jsonencode({})
  }

  principal = {
    project = {
      project_designation = "CONTRIBUTOR"
      project_grant_filter = {
        domain_unit_filter = {
          domain_unit                = module.domain.domain_root_unit_id
          include_child_domain_units = true
        }
      }
    }
  }

  depends_on = [module.tooling_blueprint_account_b]
}

# Producer project profile
module "producer_profile" {
  count  = var.enable_account_b ? 1 : 0
  source = "../../modules/project-profile"
  providers = {
    aws   = aws.account_a
    awscc = awscc.account_a
  }

  domain_id          = module.domain.domain_id
  name               = "Producer - DataLake"
  description        = "Minimal DataLake (Glue + Athena) in Account B"
  tooling_account_id          = var.account_b_id
  additional_tooling_accounts = []

  blueprints = {
    "DataLake" = {
      account_id      = var.account_b_id
      deployment_mode = "ON_CREATE"
    }
  }

  blueprint_dependencies = [for k, bp in module.blueprints_account_b : bp.entity_id]

  # Cross-account: blueprint configs in Account B aren't visible from Account A
  skip_blueprint_validation = true

  depends_on = [awscc_datazone_policy_grant.account_b_blueprints, awscc_datazone_policy_grant.account_b_tooling]
}

#####################################################################################
# Phase 3: Account C — Consumer (gated by enable_account_c)
#####################################################################################

# Share the domain with Account C via RAM
resource "aws_ram_resource_share" "account_c" {
  provider = aws.account_a
  count    = var.enable_account_c ? 1 : 0

  name                      = "DataZone-EXTENDED_ACCESS-${module.domain.domain_id}-account-c"
  allow_external_principals = false
  permission_arns           = ["arn:aws:ram::aws:permission/AWSRAMPermissionsAmazonDatazoneDomainExtendedServiceAccess"]

  tags = var.tags
}

resource "aws_ram_resource_association" "account_c_domain" {
  provider = aws.account_a
  count    = var.enable_account_c ? 1 : 0

  resource_share_arn = aws_ram_resource_share.account_c[0].arn
  resource_arn       = module.domain.domain_arn
}

resource "aws_ram_principal_association" "account_c" {
  provider = aws.account_a
  count    = var.enable_account_c ? 1 : 0

  resource_share_arn = aws_ram_resource_share.account_c[0].arn
  principal          = var.account_c_id
}

module "bootstrap_account_c" {
  count  = var.enable_account_c ? 1 : 0
  source = "../../modules/blueprint-bootstrap"
  providers = {
    aws = aws.account_c
  }

  domain_id         = module.domain.domain_id
  domain_account_id = var.account_a_id
  tags              = var.tags

  depends_on = [aws_ram_principal_association.account_c]
}

#checkov:skip=CKV2_AWS_61:Lifecycle configuration not required for tooling storage
#checkov:skip=CKV2_AWS_62:Event notifications not required for tooling storage
#checkov:skip=CKV_AWS_144:Cross-region replication not required for tooling storage
resource "aws_s3_bucket" "account_c" {
  provider = aws.account_c
  count    = var.enable_account_c ? 1 : 0
  bucket   = "sagemaker-studio-${var.account_c_id}-${var.aws_region}"

  tags = merge(var.tags, {
    Purpose = "SageMaker Unified Studio Domain Storage"
  })
}

#tfsec:ignore:aws-s3-encryption-customer-key
resource "aws_s3_bucket_server_side_encryption_configuration" "account_c" {
  provider = aws.account_c
  count    = var.enable_account_c ? 1 : 0
  bucket   = aws_s3_bucket.account_c[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "account_c" {
  provider = aws.account_c
  count    = var.enable_account_c ? 1 : 0
  bucket   = aws_s3_bucket.account_c[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "account_c" {
  provider                = aws.account_c
  count                   = var.enable_account_c ? 1 : 0
  bucket                  = aws_s3_bucket.account_c[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

locals {
  account_c_blueprints = var.enable_account_c ? {
    data_lake = { blueprint_name = "DataLake" }
  } : {}

  account_c_tooling = var.enable_account_c ? {
    tooling = { blueprint_name = "Tooling" }
  } : {}

  account_c_regional_params = var.enable_account_c ? {
    (var.aws_region) = {
      vpc_id     = module.vpc_account_c[0].vpc_id
      subnet_ids = module.vpc_account_c[0].private_subnet_ids
      s3_uri     = "s3://${aws_s3_bucket.account_c[0].id}"
    }
  } : {}
}

data "aws_datazone_environment_blueprint" "account_c" {
  provider  = aws.account_a
  for_each  = local.account_c_blueprints
  domain_id = module.domain.domain_id
  name      = each.value.blueprint_name
  managed   = true
}

data "aws_datazone_environment_blueprint" "account_c_tooling" {
  provider  = aws.account_a
  for_each  = local.account_c_tooling
  domain_id = module.domain.domain_id
  name      = "Tooling"
  managed   = true
}

# Tooling blueprint in Account C
module "tooling_blueprint_account_c" {
  source   = "../../modules/blueprint"
  for_each = local.account_c_tooling
  providers = {
    aws   = aws.account_c
    awscc = awscc.account_c
    time  = time
  }

  domain_id         = module.domain.domain_id
  domain_account_id = var.account_a_id
  blueprint_name    = "Tooling"

  environment_blueprint_id = data.aws_datazone_environment_blueprint.account_c_tooling["tooling"].id

  regional_parameters = local.account_c_regional_params

  global_parameters = {}

  manage_access_role_arn = module.bootstrap_account_c[0].manage_access_role_arn
  provisioning_role_arn  = module.bootstrap_account_c[0].provisioning_role_arn

  domain_unit_ids        = [module.domain.domain_root_unit_id]
  create_policy_grant    = false
  skip_subnet_validation = true

  tags = var.tags
}

module "blueprints_account_c" {
  source   = "../../modules/blueprint"
  for_each = local.account_c_blueprints
  providers = {
    aws   = aws.account_c
    awscc = awscc.account_c
    time  = time
  }

  domain_id         = module.domain.domain_id
  domain_account_id = var.account_a_id
  blueprint_name    = each.value.blueprint_name

  environment_blueprint_id = data.aws_datazone_environment_blueprint.account_c[each.key].id

  regional_parameters = local.account_c_regional_params

  manage_access_role_arn = module.bootstrap_account_c[0].manage_access_role_arn
  provisioning_role_arn  = module.bootstrap_account_c[0].provisioning_role_arn

  domain_unit_ids     = [module.domain.domain_root_unit_id]
  create_policy_grant = false

  # VPC is created in the same apply
  skip_subnet_validation = true

  tags = var.tags
}

resource "awscc_datazone_policy_grant" "account_c_blueprints" {
  provider = awscc.account_c
  for_each = local.account_c_blueprints

  domain_identifier = module.domain.domain_id
  entity_type       = "ENVIRONMENT_BLUEPRINT_CONFIGURATION"
  entity_identifier = module.blueprints_account_c[each.key].entity_id
  policy_type       = "CREATE_ENVIRONMENT_FROM_BLUEPRINT"

  detail = {
    create_environment_from_blueprint = jsonencode({})
  }

  principal = {
    project = {
      project_designation = "CONTRIBUTOR"
      project_grant_filter = {
        domain_unit_filter = {
          domain_unit                = module.domain.domain_root_unit_id
          include_child_domain_units = true
        }
      }
    }
  }

  depends_on = [module.blueprints_account_c]
}

# Policy grant for Tooling blueprint in Account C
resource "awscc_datazone_policy_grant" "account_c_tooling" {
  provider = awscc.account_c
  for_each = local.account_c_tooling

  domain_identifier = module.domain.domain_id
  entity_type       = "ENVIRONMENT_BLUEPRINT_CONFIGURATION"
  entity_identifier = module.tooling_blueprint_account_c[each.key].entity_id
  policy_type       = "CREATE_ENVIRONMENT_FROM_BLUEPRINT"

  detail = {
    create_environment_from_blueprint = jsonencode({})
  }

  principal = {
    project = {
      project_designation = "CONTRIBUTOR"
      project_grant_filter = {
        domain_unit_filter = {
          domain_unit                = module.domain.domain_root_unit_id
          include_child_domain_units = true
        }
      }
    }
  }

  depends_on = [module.tooling_blueprint_account_c]
}

module "consumer_profile" {
  count  = var.enable_account_c ? 1 : 0
  source = "../../modules/project-profile"
  providers = {
    aws   = aws.account_a
    awscc = awscc.account_a
  }

  domain_id          = module.domain.domain_id
  name               = "Consumer - DataLake"
  description        = "Minimal DataLake (Glue + Athena) in Account C"
  tooling_account_id          = var.account_c_id
  additional_tooling_accounts = []

  blueprints = {
    "DataLake" = {
      account_id      = var.account_c_id
      deployment_mode = "ON_CREATE"
    }
  }

  blueprint_dependencies = [for k, bp in module.blueprints_account_c : bp.entity_id]

  skip_blueprint_validation = true

  depends_on = [awscc_datazone_policy_grant.account_c_blueprints, awscc_datazone_policy_grant.account_c_tooling]
}

#####################################################################################
# Phase 4: Projects + Access Grants
#####################################################################################

locals {
  # Collect all available profile IDs
  all_profile_ids = concat(
    [for p in module.producer_profile : p.project_profile_id],
    [for p in module.consumer_profile : p.project_profile_id],
  )
}

module "project_grants" {
  count  = length(local.all_profile_ids) > 0 ? 1 : 0
  source = "../../modules/policy-grant-create-project"
  providers = {
    aws   = aws.account_a
    awscc = awscc.account_a
  }

  domain_id           = module.domain.domain_id
  domain_unit_id      = module.domain.domain_root_unit_id
  project_profile_ids = local.all_profile_ids
  all_users           = true

  depends_on = [module.producer_profile, module.consumer_profile]
}

resource "random_id" "project_suffix" {
  byte_length = 3
}

module "producer_project" {
  count  = var.enable_account_b ? 1 : 0
  source = "../../modules/project"
  providers = {
    aws   = aws.account_a
    awscc = awscc.account_a
  }

  domain_id           = module.domain.domain_id
  project_name        = "data-producer-${random_id.project_suffix.hex}"
  project_description = "Producer project — data engineering workloads in Account B"
  project_profile_id  = module.producer_profile[0].project_profile_id
  user_list           = var.producer_users

  depends_on = [module.project_grants]
}

module "consumer_project" {
  count  = var.enable_account_c ? 1 : 0
  source = "../../modules/project"
  providers = {
    aws   = aws.account_a
    awscc = awscc.account_a
  }

  domain_id           = module.domain.domain_id
  project_name        = "ml-consumer-${random_id.project_suffix.hex}"
  project_description = "Consumer project — ML and analytics workloads in Account C"
  project_profile_id  = module.consumer_profile[0].project_profile_id
  user_list           = var.consumer_users

  depends_on = [module.project_grants]
}
