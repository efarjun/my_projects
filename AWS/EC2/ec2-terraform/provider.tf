provider "aws" {
  region = local.current.region

  assume_role {
    role_arn     = local.assume_role_arn
    session_name = "terraform-${local.workspace}"
  }

  default_tags {
    tags = local.common_tags
  }
}

provider "aws" {
  alias  = "uat"
  region = "us-east-2"

  assume_role {
    role_arn     = "arn:aws:iam::603420506674:role/iac"
    session_name = "terraform-${local.workspace}-pipeline"
  }
}
