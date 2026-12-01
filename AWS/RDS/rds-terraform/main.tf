resource "terraform_data" "workspace_guard" {
  lifecycle {
    precondition {
      condition     = contains(local.allowed_workspaces, local.workspace)
      error_message = "Invalid workspace '${local.workspace}'. Use one of: ${join(", ", local.allowed_workspaces)}."
    }
  }
}

# ── Parameter Group ───────────────────────────────────────────────────────────

resource "aws_db_parameter_group" "this" {
  name        = local.workspace == "prod" ? "abc-${local.workspace}-mssql-pg" : "abc-${local.workspace}-mssql-parameter-group"
  family      = "sqlserver-${local.current.edition}-16.0"
  description = local.current.parameter_group_description

  # ITE: force all client connections to use SSL/TLS.
  # rds.force_ssl is a static parameter, so it must apply on reboot.
  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "pending-reboot"
  }

  tags = {
    Name = "abc-${local.workspace}-mssql-pg"
  }

  depends_on = [terraform_data.workspace_guard]
}

# ── Option Group ──────────────────────────────────────────────────────────────

resource "aws_db_option_group" "this" {
  name                     = "abc-${local.workspace}-mssql-option-group"
  engine_name              = local.rds_engine
  major_engine_version     = "16.00"
  option_group_description = local.current.option_group_description

  # SQL Server Native Backup/Restore
  option {
    option_name = "SQLSERVER_BACKUP_RESTORE"

    option_settings {
      name  = "IAM_ROLE_ARN"
      value = local.current.option_settings.value
    }
  }

  # TDE: SQL Server native Transparent Data Encryption (Enterprise edition only).
  dynamic "option" {
    for_each = local.enable_tde ? [1] : []

    content {
      option_name = "TDE"
    }
  }

  tags = {
    Name = "abc-${local.workspace}-mssql-option-group"
  }

  depends_on = [terraform_data.workspace_guard]
}

# ── RDS MSSQL Instance ────────────────────────────────────────────────────────

module "rds" {
  source = "git::https://git-codecommit.us-east-2.amazonaws.com/v1/repos/abc-terraform-modules//rds?ref=main"

  identifier        = "abc-${local.workspace}-mssql"
  engine            = local.rds_engine
  engine_version    = "16.00.4250.1.v1"
  license_model     = "license-included"
  instance_class    = local.current.instance_class
  allocated_storage = 100
  db_port           = 1433
  username          = "admin"
  domain            = local.current.domain_id
  domain_iam_role_name = "AmazonRDSDirectoryServiceAccessRole"

  parameter_group_name = aws_db_parameter_group.this.id
  option_group_name    = aws_db_option_group.this.id

  vpc_id              = data.terraform_remote_state.vpc.outputs.vpc_id
  subnet_ids          = data.terraform_remote_state.vpc.outputs.private_subnet_ids
  allowed_cidr_blocks = concat([local.current.vpc_cidr], local.current.management_cidr_blocks)

  multi_az              = local.current.multi_az
  skip_final_snapshot   = local.current.skip_final_snapshot
  deletion_protection   = local.current.deletion_protection
  backup_retention_days = local.current.backup_retention

  depends_on = [
    terraform_data.workspace_guard,
    aws_db_parameter_group.this,
    # aws_db_option_group.this,
  ]
}
