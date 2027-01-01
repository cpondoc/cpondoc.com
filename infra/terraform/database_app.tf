resource "aws_secretsmanager_secret" "blog_api" {
  name                    = "cpondoc/blog/api-database-url"
  description             = "Least-privilege PostgreSQL URL for the cpondoc API."
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "blog_migrator" {
  name                    = "cpondoc/blog/migrator-database-url"
  description             = "PostgreSQL URL used by the one-off Goose migration task."
  recovery_window_in_days = 7
}

locals {
  bootstrap_database_task_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/cpondoc-ecs-db-bootstrap-task"
  bootstrap_database_exec_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/cpondoc-ecs-db-bootstrap-exec"
  migrator_database_exec_role_arn  = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/cpondoc-ecs-db-migrator-exec"
  master_database_secret_arn       = aws_db_instance.blog.master_user_secret[0].secret_arn
}

data "aws_iam_policy_document" "ecs_tasks_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "bootstrap_database_task" {
  name               = "cpondoc-ecs-db-bootstrap-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_assume_role.json
}

resource "aws_iam_role" "bootstrap_database_execution" {
  name               = "cpondoc-ecs-db-bootstrap-exec"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_assume_role.json
}

resource "aws_iam_role" "migrator_database_execution" {
  name               = "cpondoc-ecs-db-migrator-exec"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_assume_role.json
}

data "aws_iam_policy_document" "bootstrap_database_execution" {
  source_policy_documents = [data.aws_iam_policy_document.backend_common_execution.json]
  statement {
    sid       = "ReadRDSManagedMasterSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [local.master_database_secret_arn]
  }
}

resource "aws_iam_role_policy" "bootstrap_database_execution" {
  name   = "cpondoc-ecs-db-bootstrap-exec"
  role   = aws_iam_role.bootstrap_database_execution.id
  policy = data.aws_iam_policy_document.bootstrap_database_execution.json
}

resource "aws_iam_role_policy" "migrator_database_execution" {
  name   = "cpondoc-ecs-db-migrator-exec"
  role   = aws_iam_role.migrator_database_execution.id
  policy = data.aws_iam_policy_document.backend_common_execution.json
}

data "aws_iam_policy_document" "bootstrap_database_task" {
  statement {
    sid       = "ManageApplicationDatabaseSecrets"
    actions   = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue", "secretsmanager:PutSecretValue"]
    resources = [aws_secretsmanager_secret.blog_api.arn, aws_secretsmanager_secret.blog_migrator.arn]
  }
}

resource "aws_iam_role_policy" "bootstrap_database_task" {
  name   = "cpondoc-ecs-db-bootstrap-task"
  role   = aws_iam_role.bootstrap_database_task.id
  policy = data.aws_iam_policy_document.bootstrap_database_task.json
}
resource "aws_cloudwatch_log_group" "database_tasks" {
  name              = "/ecs/cpondoc-database-tasks"
  retention_in_days = 14
}

locals {
  database_task_log_configuration = {
    logDriver = "awslogs"
    options = {
      "awslogs-group"         = aws_cloudwatch_log_group.database_tasks.name
      "awslogs-region"        = var.aws_region
      "awslogs-stream-prefix" = "ecs"
    }
  }
}

resource "aws_ecs_task_definition" "database_bootstrap" {
  family                   = "cpondoc-db-bootstrap"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.bootstrap_database_execution.arn
  task_role_arn            = aws_iam_role.bootstrap_database_task.arn
  container_definitions = jsonencode([{
    name       = "bootstrap-db"
    image      = "${aws_ecr_repository.backend.repository_url}:${var.backend_image_tag}"
    essential  = true
    entryPoint = ["/bootstrap-db"]
    environment = [
      { name = "BLOG_API_SECRET_ARN", value = aws_secretsmanager_secret.blog_api.arn },
      { name = "BLOG_MIGRATOR_SECRET_ARN", value = aws_secretsmanager_secret.blog_migrator.arn },
    ]
    secrets = [
      { name = "MASTER_DB_HOST", valueFrom = "${local.master_database_secret_arn}:host::" },
      { name = "MASTER_DB_PORT", valueFrom = "${local.master_database_secret_arn}:port::" },
      { name = "MASTER_DB_NAME", valueFrom = "${local.master_database_secret_arn}:dbname::" },
      { name = "MASTER_DB_USERNAME", valueFrom = "${local.master_database_secret_arn}:username::" },
      { name = "MASTER_DB_PASSWORD", valueFrom = "${local.master_database_secret_arn}:password::" },
    ]
    logConfiguration = local.database_task_log_configuration
  }])
}

resource "aws_ecs_task_definition" "database_migrate" {
  family                   = "cpondoc-db-migrate"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.migrator_database_execution.arn
  container_definitions = jsonencode([{
    name       = "migrate"
    image      = "${aws_ecr_repository.backend.repository_url}:${var.backend_image_tag}"
    essential  = true
    entryPoint = ["/migrate"]
    secrets = [{
      name      = "DATABASE_URL"
      valueFrom = aws_secretsmanager_secret.blog_migrator.arn
    }]
    logConfiguration = local.database_task_log_configuration
  }])
}

