locals {
  workspace = terraform.workspace

  allowed_workspaces = ["uat", "prod", "dr"]

  config = {
    uat = {
      account_id             = "18852031853"
      environment            = "uat"
      deployment_role        = "primary"
      region                 = "us-east-2"
      vpc_cidr               = "10.102.0.0/16"
      management_cidr_blocks = ["10.200.0.0/22"]
      instance_class         = "db.t3.xlarge"
      multi_az               = false
      skip_final_snapshot    = true
      deletion_protection    = false
      backup_retention       = 1
      edition                = "se"
      option_group_description = "Option group for bhb-uat SQL Server SE 2019"
      parameter_group_description = "Parameter group for bhb-uat SQL Server SE 2019"
      option_settings = {
        value = "arn:aws:iam::188612031843:role/bhb-sql-server-backup-restore-role"
            }
      domain_id              = "d-9a63565d3d"
    }
    prod = {
      account_id             = "189310298656"
      environment            = "prod"
      deployment_role        = "primary"
      region                 = "us-east-2"
      vpc_cidr               = "10.101.0.0/16"
      management_cidr_blocks = ["10.200.0.0/22"]
      instance_class         = "db.r6i.xlarge"
      multi_az               = true
      skip_final_snapshot    = false
      deletion_protection    = true
      backup_retention       = 7
      edition                = "ee"
      option_group_description = "Option group for bhb-prod SQL Server 2019"
      parameter_group_description = "Parameter group for bhb-prod SQL Server 2019"
      option_settings = {
        value = "arn:aws:iam::119317299655:role/bhb-prod-restore-testing-role"
            }
      domain_id              = "d-9a67568d8c"
    }
    dr = {
      account_id             = "119317499657"
      environment            = "prod"
      deployment_role        = "dr"
      region                 = "us-west-2"
      vpc_cidr               = "10.111.0.0/16"
      management_cidr_blocks = ["10.201.0.0/22"]
      instance_class         = "db.t3.xlarge"
      multi_az               = false
      skip_final_snapshot    = true
      deletion_protection    = false
      backup_retention       = 1
      edition                = "ee"
    }
  }

  current         = local.config[local.workspace]
  assume_role_arn = "arn:aws:iam::${local.current.account_id}:role/iac"

  # SQL Server edition: Enterprise (ee) is required for TDE; uat stays Standard (se).
  rds_engine = local.current.edition == "ee" ? "sqlserver-ee" : "sqlserver-se"
  rds_family = "${local.rds_engine}-16.0"
  enable_tde = local.current.edition == "ee" || local.current.edition == "se" 

  common_tags = {
    Environment = local.current.environment
    Workspace   = local.workspace
    Region      = local.current.region
    Role        = local.current.deployment_role
    ManagedBy   = "terraform"
    Resource    = "rds"
  }
}
