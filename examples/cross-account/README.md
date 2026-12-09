<!-- BEGIN_TF_DOCS -->
# SageMaker Unified Studio Quick-Setup Example

This example aims to closely mirror the [AWS Console quick-setup experience](https://docs.aws.amazon.com/sagemaker-unified-studio/latest/userguide/quick-setup.html) for Amazon SageMaker Unified Studio as closely as possible using Terraform resources.

## What This Example Deploys

### Root Module (Domain)

- A SageMaker Unified Studio **domain** with the **Tooling blueprint** enabled
- All required **IAM roles** (domain execution, manage access, provisioning)
- **Model governance resources** (Bedrock model management and consumption roles)
- An **S3 bucket** for tooling environment storage

### Blueprint Module

- Enables the necessary **environment blueprints** based on which capabilities are toggled on (e.g. LakehouseCatalog, MLExperiments, RedshiftServerless, Bedrock blueprints, and more)

### Project Profile Module

- Creates the three default **project profiles** that mirror the console quick-setup:
  - **SQL Analytics** — Analyze data in SageMaker Lakehouse using SQL
  - **Generative AI Application Development** — Build generative AI applications powered by Amazon Bedrock
  - **All Capabilities** — Full suite including analytics, ML, and generative AI

### Project Module

- Deploys a basic **project** using the first available project profile from the ones created above

## Prerequisites

1. **AWS CLI** configured with appropriate permissions
2. **Terraform** >= 1.5 installed
3. **AWS Account** with SageMaker Unified Studio available in your region

## Quick Start

1. Review and update `terraform.tfvars` with your desired configuration (domain name, region, tags, etc.)

2. Initialize and apply:

```bash
terraform init
terraform apply
```

By default all three project profiles (SQL Analytics, Generative AI, All Capabilities) are enabled. You can toggle them individually via the `enable_sql_analytics`, `enable_generative_ai`, and `enable_all_capabilities` variables.

## Using the Sub-Modules Independently

This example is intended as a reference implementation. For production use cases, consume the individual sub-modules directly and compose them to fit your needs:

| Module | Path | Purpose |
|---|---|---|
| Domain (root) | `../..` | Domain, Tooling blueprint, IAM roles, S3 bucket, model governance |
| Blueprint | `../../modules/blueprint` | Enable a single environment blueprint on a domain |
| Project Profile | `../../modules/project-profile` | Compose blueprints into a deployable project profile |
| Project | `../../modules/project` | Create a project from a project profile |

For example, if you only need SQL Analytics you can invoke the domain module, enable just the relevant blueprints, and create a single project profile — no need to deploy the full quick-setup.

## Known Issues

### Policy-grant error on subsequent `terraform apply`

The `awscc_datazone_policy_grant` resource has a known issue where updating a policy grant that shares the same domain unit and principal as an existing grant will successfully replace the policy content but then return an `AlreadyExists` error. One policy grant is used to grant access to multiple project profiles. We are actively working with the service team to resolve this behavior.

**Workaround**: Remove any existing CREATE\_PROJECT\_FROM\_PROJECT\_PROFILE policy grants that share the same domain unit and principal before running the `policy-grant/create_project` module. You can do this via the AWS Console or CLI:

```bash
aws datazone delete-policy-grant \
  --domain-identifier <domain-id> \
  --entity-type DOMAIN_UNIT \
  --entity-identifier <domain-unit-id> \
  --policy-type CREATE_PROJECT_FROM_PROJECT_PROFILE \
  --principal <principal>
```

Then re-run `terraform apply` to recreate the grants cleanly.

## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.7 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.46.0 |
| <a name="requirement_awscc"></a> [awscc](#requirement\_awscc) | >= 1.85.0 |
| <a name="requirement_null"></a> [null](#requirement\_null) | >= 3.2.4 |
| <a name="requirement_random"></a> [random](#requirement\_random) | >= 3.8.1 |
| <a name="requirement_time"></a> [time](#requirement\_time) | >= 0.13.1 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.46.0 |

## Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_cross_account"></a> [cross\_account](#module\_cross\_account) | ../../modules/cross-account | n/a |
| <a name="module_domain"></a> [domain](#module\_domain) | ../.. | n/a |

## Resources

| Name | Type |
|------|------|
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |
| [aws_subnets.default](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/subnets) | data source |
| [aws_vpc.default](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/vpc) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_aws_region"></a> [aws\_region](#input\_aws\_region) | AWS region where the domain will be created | `string` | `"us-east-1"` | no |
| <a name="input_destination_profile"></a> [destination\_profile](#input\_destination\_profile) | AWS named profile for the destination account (the account being associated with the domain via cross-account RAM share). Set to null to use the default credential chain. | `string` | `null` | no |
| <a name="input_domain_description"></a> [domain\_description](#input\_domain\_description) | Description of the SageMaker Unified Studio domain | `string` | `"SageMaker Unified Studio domain shared cross-account"` | no |
| <a name="input_domain_name"></a> [domain\_name](#input\_domain\_name) | Name of the SageMaker Unified Studio domain | `string` | `"terraform-quick-setup-domain"` | no |
| <a name="input_enable_sso"></a> [enable\_sso](#input\_enable\_sso) | Enable single sign on (SSO) using the default IAM Identity Center instance for the region | `bool` | `false` | no |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name (e.g., dev, staging, prod). Used in default\_tags on both AWS providers. | `string` | `"test"` | no |
| <a name="input_s3_bucket_name"></a> [s3\_bucket\_name](#input\_s3\_bucket\_name) | Existing S3 bucket name for Tooling blueprint storage. If null, a dedicated bucket is created by the domain module. | `string` | `null` | no |
| <a name="input_source_profile"></a> [source\_profile](#input\_source\_profile) | AWS named profile (from ~/.aws/credentials or ~/.aws/config) for the source account that owns the SageMaker Unified Studio domain. Set to null to use the default credential chain. | `string` | `null` | no |
| <a name="input_subnet_ids"></a> [subnet\_ids](#input\_subnet\_ids) | Subnet IDs for blueprint regional parameters. If null, subnets from the default VPC are used. | `list(string)` | `null` | no |
| <a name="input_user_role_policy_arns"></a> [user\_role\_policy\_arns](#input\_user\_role\_policy\_arns) | List of IAM policy ARNs to apply as user role policies on the Tooling blueprint | `list(string)` | `null` | no |
| <a name="input_using_organizations"></a> [using\_organizations](#input\_using\_organizations) | Set to true if both accounts are in the same AWS Organization. When true, RAM shares are auto-accepted and the manual accept step is skipped. | `bool` | `false` | no |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | VPC ID for blueprint regional parameters. If null, the default VPC is used. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_account_id"></a> [account\_id](#output\_account\_id) | Source AWS account ID where the domain is created |
| <a name="output_cross_account_destination_account_id"></a> [cross\_account\_destination\_account\_id](#output\_cross\_account\_destination\_account\_id) | AWS account ID that received the domain share (destination) |
| <a name="output_cross_account_manage_access_role_arn"></a> [cross\_account\_manage\_access\_role\_arn](#output\_cross\_account\_manage\_access\_role\_arn) | ARN of the ManageAccess role bootstrapped in the destination account |
| <a name="output_cross_account_provisioning_role_arn"></a> [cross\_account\_provisioning\_role\_arn](#output\_cross\_account\_provisioning\_role\_arn) | ARN of the Provisioning role bootstrapped in the destination account |
| <a name="output_cross_account_resource_share_arn"></a> [cross\_account\_resource\_share\_arn](#output\_cross\_account\_resource\_share\_arn) | ARN of the RAM resource share created in the source account |
| <a name="output_domain_arn"></a> [domain\_arn](#output\_domain\_arn) | ARN of the created SageMaker Unified Studio domain |
| <a name="output_domain_execution_role_arn"></a> [domain\_execution\_role\_arn](#output\_domain\_execution\_role\_arn) | ARN of the domain execution role |
| <a name="output_domain_id"></a> [domain\_id](#output\_domain\_id) | ID of the created SageMaker Unified Studio domain |
| <a name="output_domain_name"></a> [domain\_name](#output\_domain\_name) | Name of the created SageMaker Unified Studio domain |
| <a name="output_domain_root_unit_id"></a> [domain\_root\_unit\_id](#output\_domain\_root\_unit\_id) | Root domain unit ID of the domain |
| <a name="output_domain_service_role_arn"></a> [domain\_service\_role\_arn](#output\_domain\_service\_role\_arn) | ARN of the domain service role |
| <a name="output_domain_url"></a> [domain\_url](#output\_domain\_url) | Portal URL for accessing the SageMaker Unified Studio domain |
| <a name="output_manage_access_role_arn"></a> [manage\_access\_role\_arn](#output\_manage\_access\_role\_arn) | ARN of the manage access role (from domain module) |
| <a name="output_provisioning_role_arn"></a> [provisioning\_role\_arn](#output\_provisioning\_role\_arn) | ARN of the provisioning role (from domain module) |
| <a name="output_region"></a> [region](#output\_region) | Source AWS region where the domain is created |
| <a name="output_s3_bucket_name"></a> [s3\_bucket\_name](#output\_s3\_bucket\_name) | S3 bucket name used by the domain |
| <a name="output_subnet_ids"></a> [subnet\_ids](#output\_subnet\_ids) | Subnet IDs used for blueprint configurations |
| <a name="output_tooling_blueprint_id"></a> [tooling\_blueprint\_id](#output\_tooling\_blueprint\_id) | ID of the Tooling blueprint (created by the domain module) |
| <a name="output_vpc_id"></a> [vpc\_id](#output\_vpc\_id) | VPC ID used for blueprint configurations |
<!-- END_TF_DOCS -->