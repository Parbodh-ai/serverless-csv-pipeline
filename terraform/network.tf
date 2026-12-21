locals {
  # cidrsubnet(base, extra_bits, number) carves smaller /24 subnets out of the /16
  public_subnets  = { for i, az in var.azs : az => cidrsubnet(var.vpc_cidr, 8, i + 1) }  # 10.0.1.0/24, 10.0.2.0/24
  private_subnets = { for i, az in var.azs : az => cidrsubnet(var.vpc_cidr, 8, i + 11) } # 10.0.11.0/24, 10.0.12.0/24

  # AWS services our lambdas call that need an "interface" endpoint (private tunnel)
  interface_endpoints = ["sqs", "secretsmanager", "kms", "logs", "ecr.api", "ecr.dkr"]
}

# ---------- the gated society ----------
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true # needed for interface endpoints' private DNS
  tags                 = { Name = "csv-vpc" }
}

# ---------- shops facing the road (public) ----------
resource "aws_subnet" "public" {
  for_each                = local.public_subnets
  vpc_id                  = aws_vpc.main.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = true
  tags                    = { Name = "csv-public-${each.key}", Tier = "public" }
}

# ---------- inner residential blocks (private) ----------
resource "aws_subnet" "private" {
  for_each                = local.private_subnets
  vpc_id                  = aws_vpc.main.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = false
  tags                    = { Name = "csv-private-${each.key}", Tier = "private" }
}

# ---------- main gate to the internet ----------
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "csv-igw" }
}

# public signboard: "anything not local -> go out the main gate"
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
  tags = { Name = "csv-public-rt" }
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# private signboard: NO internet route on purpose (only local + endpoints)
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "csv-private-rt" }
}

resource "aws_route_table_association" "private" {
  for_each       = aws_subnet.private
  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}

# ---------- optional one-way exit (NAT), off by default ----------
resource "aws_eip" "nat" {
  count  = var.enable_nat ? 1 : 0
  domain = "vpc"
}

resource "aws_nat_gateway" "main" {
  count         = var.enable_nat ? 1 : 0
  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.public[var.azs[0]].id # NAT lives in a PUBLIC subnet
  tags          = { Name = "csv-nat" }
}

resource "aws_route" "private_to_nat" {
  count                  = var.enable_nat ? 1 : 0
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.main[0].id
}

# ---------- private tunnels to AWS services ----------
# gateway endpoints: FREE, work by adding a route to the private route table
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]
  tags              = { Name = "csv-s3-endpoint" }
}

resource "aws_vpc_endpoint" "dynamodb" {
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.region}.dynamodb"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]
  tags              = { Name = "csv-dynamodb-endpoint" }
}

# ---------- door guards (security groups) ----------
resource "aws_security_group" "lambda" {
  name        = "csv-lambda-sg"
  description = "lambdas: no inbound at all, outbound only HTTPS"
  vpc_id      = aws_vpc.main.id

  egress {
    description = "HTTPS out (to AWS services via endpoints)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "csv-lambda-sg" }
}

resource "aws_security_group" "endpoints" {
  name        = "csv-endpoints-sg"
  description = "interface endpoints: only accept HTTPS from our lambdas"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "HTTPS from lambdas and dashboard tasks"
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [aws_security_group.lambda.id, aws_security_group.dashboard.id] # refers to a GROUP, not IPs
  }
  tags = { Name = "csv-endpoints-sg" }
}

# interface endpoints: a private network card in each private subnet
resource "aws_vpc_endpoint" "interface" {
  for_each            = toset(local.interface_endpoints)
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [for s in aws_subnet.private : s.id]
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = true
  tags                = { Name = "csv-${each.key}-endpoint" }
}