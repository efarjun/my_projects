## Target Group and Target Attachment
# Data source for Resources
data "aws_vpc" "use1" {
  filter {
    name   = "tag:Name"
    values = ["${terraform.workspace}-abc-main-vpc"]
  }
}


data "aws_lb" "alb-abc" {
  name = "alb-abc-${terraform.workspace}-01"
}

data "aws_lb" "nlb-abc" {
  name = "nlb-abc-${terraform.workspace}-01"
}

# Create Target group for iplus-mem-prov-choice-api-service
resource "aws_lb_target_group" "example1-api-service" {
#  count = terraform.workspace == "prod" ? 1 : 0
  name     = "nlb-example1-api"
  port     = 8225
  protocol = "TCP"
  vpc_id   = data.aws_vpc.use1.id
  health_check {
    path = "/example1/health"
  }
  target_type = "alb"
}

resource "aws_lb_listener" "example1-api-service" {
#  count = terraform.workspace == "prod" ? 1 : 0
  load_balancer_arn = data.aws_lb.nlb-abc.arn
  port              = "8225"
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.example1-api-service.arn
  }
}

resource "aws_lb_target_group_attachment" "example1-api-service" {
  count = terraform.workspace == "prod" || terraform.workspace == "dr" ? 0 : 1
  target_group_arn = aws_lb_target_group.example1-api-service.arn
  target_id        = data.aws_lb.alb-abc.arn
  port             = 8225
}
