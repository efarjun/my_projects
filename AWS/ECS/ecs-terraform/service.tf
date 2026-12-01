## AWS ECS Service for accumulator-inbound-convertor-service

# Datasource for iplus-core cluster
data "aws_ecs_cluster" "example1-core" {
  cluster_name = "ecs-${terraform.workspace}-core"
}

# Create General Ledger Extract - Claims Expense Service
resource "aws_ecs_service" "example1-service" {
  cluster                           = data.aws_ecs_cluster.example1.arn
  desired_count                     = 0
  enable_ecs_managed_tags           = true
  enable_execute_command            = false
  health_check_grace_period_seconds = 0
  iam_role                          = "ecsServiceRole"
  launch_type                       = "EC2"
  name                              = "example1-service-${terraform.workspace}"
  scheduling_strategy               = "REPLICA"
  task_definition                   = aws_ecs_task_definition.example1-service.arn

  deployment_circuit_breaker {
    enable   = false
    rollback = false
  }

  deployment_controller {
    type = "ECS"
  }

  load_balancer {
    container_name   = "example1-service-${terraform.workspace}"
    container_port   = 8222
    target_group_arn = aws_lb_target_group.example1-service.arn
  }

  ordered_placement_strategy {
    type  = "spread"
    field = "attribute:ecs.availability-zone"
  }

  ordered_placement_strategy {
    type  = "spread"
    field = "instanceId"
  }

  timeouts {}
}
