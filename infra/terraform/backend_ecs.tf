data "aws_availability_zones" "available" {
  state = "available"

  # The GitHub Actions role gains this permission in the same apply as the
  # network resources, so wait for that policy update before querying AZs.
  depends_on = [aws_iam_role_policy.github_actions_deploy]
}

resource "aws_vpc" "backend" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "cpondoc-backend-vpc"
  }

  depends_on = [aws_iam_role_policy.github_actions_deploy]
}

resource "aws_internet_gateway" "backend" {
  vpc_id = aws_vpc.backend.id

  tags = {
    Name = "cpondoc-backend-igw"
  }
}

resource "aws_subnet" "backend_public" {
  count = 2

  vpc_id                  = aws_vpc.backend.id
  cidr_block              = "10.20.${count.index + 1}.0/24"
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "cpondoc-backend-public-${count.index + 1}"
  }
}

resource "aws_route_table" "backend_public" {
  vpc_id = aws_vpc.backend.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.backend.id
  }

  tags = {
    Name = "cpondoc-backend-public"
  }
}

resource "aws_route_table_association" "backend_public" {
  count = 2

  subnet_id      = aws_subnet.backend_public[count.index].id
  route_table_id = aws_route_table.backend_public.id
}

resource "aws_security_group" "backend_alb" {
  name        = "cpondoc-backend-alb"
  description = "Public HTTP access to the backend Application Load Balancer."
  vpc_id      = aws_vpc.backend.id

  ingress {
    description = "HTTP from the internet."
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS from the internet."
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "cpondoc-backend-alb"
  }
}

resource "aws_security_group" "backend_tasks" {
  name        = "cpondoc-backend-tasks"
  description = "Allow backend traffic only from the Application Load Balancer."
  vpc_id      = aws_vpc.backend.id

  ingress {
    description     = "API traffic from the ALB."
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.backend_alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "cpondoc-backend-tasks"
  }
}

resource "aws_lb" "backend" {
  name               = "cpondoc-backend"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.backend_alb.id]
  subnets            = aws_subnet.backend_public[*].id

  tags = {
    Name = "cpondoc-backend"
  }
}

resource "aws_lb_target_group" "backend" {
  name        = "cpondoc-api"
  port        = 8080
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.backend.id

  health_check {
    enabled             = true
    path                = "/health"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "backend_http" {
  load_balancer_arn = aws_lb.backend.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "backend_https" {
  load_balancer_arn = aws_lb.backend.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.backend_origin.arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.backend.arn
  }

  depends_on = [aws_acm_certificate_validation.backend_origin]
}

resource "aws_cloudwatch_log_group" "backend" {
  name              = "/ecs/cpondoc-api"
  retention_in_days = 14

  depends_on = [aws_iam_role_policy.github_actions_deploy]
}

resource "aws_iam_role" "backend_task_execution" {
  name = local.backend_task_execution_role_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ecs-tasks.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })

  tags = {
    Name = local.backend_task_execution_role_name
  }

  depends_on = [aws_iam_role_policy.github_actions_deploy]
}

data "aws_iam_policy_document" "backend_common_execution" {
  statement {
    sid       = "PullBackendImage"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "PullBackendImageLayers"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
    ]
    resources = [aws_ecr_repository.backend.arn]
  }

  statement {
    sid    = "WriteBackendContainerLogs"
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.backend.arn}:log-stream:*"]
  }

}

data "aws_iam_policy_document" "backend_task_execution" {
  source_policy_documents = [data.aws_iam_policy_document.backend_common_execution.json]
  statement {
    sid       = "ReadBlogAPISecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.blog_api.arn]
  }
}

resource "aws_iam_role_policy" "backend_task_execution" {
  name   = local.backend_task_execution_role_name
  role   = aws_iam_role.backend_task_execution.id
  policy = data.aws_iam_policy_document.backend_task_execution.json
}

resource "aws_ecs_cluster" "backend" {
  name = "cpondoc-backend"

  tags = {
    Name = "cpondoc-backend"
  }

  depends_on = [aws_iam_role_policy.github_actions_deploy]
}

resource "aws_ecs_task_definition" "backend" {
  family                   = "cpondoc-api"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.backend_task_execution.arn

  container_definitions = jsonencode([{
    name      = "api"
    image     = "${aws_ecr_repository.backend.repository_url}:${var.backend_image_tag}"
    essential = true
    portMappings = [{
      containerPort = 8080
      hostPort      = 8080
      protocol      = "tcp"
    }]
    environment = [{
      name  = "PORT"
      value = "8080"
    }]
    secrets = [{
      name      = "DATABASE_URL"
      valueFrom = aws_secretsmanager_secret.blog_api.arn
    }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.backend.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "api"
      }
    }
  }])
}

resource "aws_ecs_service" "backend" {
  name            = "cpondoc-api"
  cluster         = aws_ecs_cluster.backend.id
  task_definition = aws_ecs_task_definition.backend.arn
  lifecycle {
    ignore_changes = [task_definition]
  }
  launch_type                        = "FARGATE"
  desired_count                      = 1
  health_check_grace_period_seconds  = 60
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    subnets          = aws_subnet.backend_public[*].id
    security_groups  = [aws_security_group.backend_tasks.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.backend.arn
    container_name   = "api"
    container_port   = 8080
  }

  depends_on = [
    aws_iam_role_policy.backend_task_execution,
    aws_lb_listener.backend_http,
  ]
}
