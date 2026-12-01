## Target Group and Target Attachment
# Data source for Resources
data "aws_vpc" "use1" {
  filter {
    name   = "tag:Name"
    values = ["${terraform.workspace}-example-main-vpc"]
  }
}

data "aws_lb" "alb-example" {
  name = "alb-example-${terraform.workspace}-01"
}

# Create Target group
resource "aws_lb_target_group" "example1-service" {
  name     = "tgp-example1-svc"
  port     = 80
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.use1.id
  health_check {
    path = "/example1/health"
  }
}

# Create ALB Listener for the Target group
resource "aws_lb_listener" "example1-service" {
  load_balancer_arn = data.aws_lb.alb-example.arn
  port              = "8222"
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.example1-service.arn
  }
}
