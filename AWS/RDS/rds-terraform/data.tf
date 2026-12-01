data "terraform_remote_state" "vpc" {
  backend = "s3"

  config = {
    bucket               = "abc-terraform-bucket"
    key                  = "network/vpc/terraform.tfstate"
    region               = "us-east-2"
    workspace_key_prefix = "env"
  }

  workspace = terraform.workspace
}
