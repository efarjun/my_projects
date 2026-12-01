## Task Definition for example1-service

# Data source for secret in Secret Manager
data "aws_secretsmanager_secret" "DATABASE_INTEGRATION_PASSWORD" {
  name = "/iplus/${terraform.workspace}/DATABASE_INTEGRATION_PASSWORD"
}


data "aws_secretsmanager_secret" "truststore-credentials" {
  name = "/abc/${terraform.workspace}/rds/truststore-credentials"
}

# Create the Task Definition Resources
resource "aws_ecs_task_definition" "example1-service" {
  family = "example1-service-${terraform.workspace}"
  container_definitions = jsonencode([
    {
      name              = "example1-service-${terraform.workspace}"
      image             = "${local.account_id}.dkr.ecr.${var.region}.amazonaws.com/iplus/example1-service:${var.image_tag}"
      cpu               = 0
      memory            = 512
      memoryReservation = 256
      essential         = true
      portMappings = [
        {
          containerPort = 8222
        }
      ]
      mountPoints = [
        {
          containerPath = "/data/example1/inbound/input"
          sourceVolume  = "fsxmount"
        },
        {
          containerPath = "/data/rds-certificate/"
          sourceVolume  = "rds-cert-mount"
        },
      ]
      healthCheck = {
        command = [
          "CMD-SHELL",
          "curl -f http://localhost:8222/example1/health || exit 1"
        ],
        interval = 30
        timeout  = 5
        retries  = 3
      }
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = "/ecs/example1-service-${terraform.workspace}"
          awslogs-region        = "${var.region}"
          awslogs-stream-prefix = "ecs"
          awslogs-create-group  = "true"
        }
      }
      secrets = [
        {
          name      = "DATABASE_INTEGRATION_PASSWORD"
          valueFrom = "${data.aws_secretsmanager_secret.DATABASE_INTEGRATION_PASSWORD.arn}:DATABASE_INTEGRATION_PASSWORD::"
        },
        {
          name      = "example1_WEB_ENDPOINTS"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/example1_WEB_ENDPOINTS"
        },
        {
          name      = "DATABASE_INTEGRATION_DRIVER"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/DATABASE_INTEGRATION_DRIVER"
        },
        {
          name      = "DATABASE_INTEGRATION_URL"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/DATABASE_INTEGRATION_URL"
        },
        {
          name      = "DATABASE_INTEGRATION_USERNAME"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/DATABASE_INTEGRATION_USERNAME"
        },
        {
          name      = "HIKARI_CONNECTION_TIMEOUT"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/HIKARI_CONNECTION_TIMEOUT"
        },
        {
          name      = "HIKARI_IDLE_TIMEOUT"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/HIKARI_IDLE_TIMEOUT"
        },
        {
          name      = "HIKARI_MIN_IDLE"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/HIKARI_MIN_IDLE"
        },
        {
          name      = "HPSCIL_ARCHIVE_STORAGE"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/HPSCIL_ARCHIVE_STORAGE"
        },
        {
          name      = "LOGS_ROOT_FOLDER"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/LOGS_ROOT_FOLDER"
        },
        {
          name      = "TARGET_TIMEZONE"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/TARGET_TIMEZONE"
        },
        {
          name      = "example1_INBOUND_INPUT_FILE_PATH"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/example1_INBOUND_INPUT_FILE_PATH"
        },
        {
          name      = "example1_INBOUND_XML_QUEUE"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/example1_INBOUND_XML_QUEUE"
        },
        {
          name      = "example1_INBOUND_CONVERTER_MESSAGE_BROKER_CONFIG"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/iplus/${terraform.workspace}/example1_INBOUND_CONVERTER_MESSAGE_BROKER_CONFIG"
        },
        {
          name      = "RDS_TRUST_STORE_PASSWORD"
          valueFrom = "${data.aws_secretsmanager_secret.truststore-credentials.arn}:truststore-credentials::"
        },
        {
          name      = "RDS_TRUST_STORE_TYPE"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/abc/${terraform.workspace}/rds/TRUST_STORE_TYPE"
        },
        {
          name      = "RDS_TRUST_STORE_FILE_NAME"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/abc/${terraform.workspace}/rds/TRUST_STORE_FILE_NAME"
        },
        {
          name      = "RDS_TRUST_STORE_CERTIFICATE_FILE_PATH"
          valueFrom = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/abc/${terraform.workspace}/rds/TRUST_STORE_CERTIFICATE_FILE_PATH"
        },
      ]
    }
  ])
  volume {
    name      = "fsxmount"
    host_path = "/mnt/Integration/example1/inbound/input"
    #  configure_at_launch = true
  }
  volume {
    name      = "rds-cert-mount"
    host_path = "/rds_sql_server_cert"
  }
  execution_role_arn = "arn:aws:iam::${local.account_id}:role/abc-ecsTaskExecutionRole"
  task_role_arn      = "arn:aws:iam::${local.account_id}:role/abc-ecsTaskRole-Iplus"
  requires_compatibilities = [
    "EC2",
  ]
}
