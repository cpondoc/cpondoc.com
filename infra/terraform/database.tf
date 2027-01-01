resource "aws_subnet" "backend_database" {
  count = 2

  vpc_id                  = aws_vpc.backend.id
  cidr_block              = "10.20.${count.index + 101}.0/24"
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = false

  tags = {
    Name = "cpondoc-backend-database-${count.index + 1}"
  }
}

resource "aws_route_table" "backend_database" {
  vpc_id = aws_vpc.backend.id

  tags = {
    Name = "cpondoc-backend-database"
  }
}

resource "aws_route_table_association" "backend_database" {
  count = 2

  subnet_id      = aws_subnet.backend_database[count.index].id
  route_table_id = aws_route_table.backend_database.id
}

resource "aws_db_subnet_group" "blog" {
  name        = "cpondoc-blog-postgres"
  description = "Isolated subnets for the cpondoc.com blog database."
  subnet_ids  = aws_subnet.backend_database[*].id

  tags = {
    Name = "cpondoc-blog-postgres"
  }
}

resource "aws_security_group" "backend_database" {
  name        = "cpondoc-backend-database"
  description = "PostgreSQL access from the cpondoc.com backend tasks only."
  vpc_id      = aws_vpc.backend.id

  ingress {
    description     = "PostgreSQL from backend ECS tasks."
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.backend_tasks.id]
  }

  tags = {
    Name = "cpondoc-backend-database"
  }
}

resource "aws_db_instance" "blog" {
  identifier            = "cpondoc-blog-postgres"
  engine                = "postgres"
  instance_class        = var.database_instance_class
  allocated_storage     = 20
  max_allocated_storage = 100
  storage_type          = "gp3"
  storage_encrypted     = true

  db_name  = "cpondoc"
  username = "cpondoc_admin"
  port     = 5432

  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.blog.name
  vpc_security_group_ids = [aws_security_group.backend_database.id]
  publicly_accessible    = false

  multi_az                   = false
  # AWS Free Tier accounts currently allow at most one day of automated backups.
  backup_retention_period    = 1
  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true
  deletion_protection        = true
  skip_final_snapshot        = false
  final_snapshot_identifier  = "cpondoc-blog-postgres-final"

  apply_immediately = false

  tags = {
    Name = "cpondoc-blog-postgres"
  }

  lifecycle {
    prevent_destroy = true
  }
}
