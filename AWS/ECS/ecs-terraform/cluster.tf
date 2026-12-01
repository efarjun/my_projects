# Iplus API
resource "aws_ecs_cluster" "example-cluster1-api" {
  provider = aws.prod
  name     = "ecs-${terraform.workspace}-example1-api"
  tags     = {}
  tags_all = {}

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

# Iplus Core
resource "aws_ecs_cluster" "example-cluster2-core" { 
#  provider = terraform.workspace == "prod" ? aws.prod : aws
  provider = aws.prod
  name     = "ecs-${terraform.workspace}-example2-core"
  tags     = {}
  tags_all = {}

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

# Iplus Batch
resource "aws_ecs_cluster" "example-cluster3-batch" {
  provider = aws.prod
  name     = "ecs-${terraform.workspace}-example3-batch"
  tags     = {}
  tags_all = {}

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}
