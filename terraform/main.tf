terraform {
  required_version = ">= 1.0"
  required_providers {
    confluent = {
      source  = "confluentinc/confluent"
      version = ">= 2.62.0"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.9"
    }
  }
}

provider "confluent" {
  cloud_api_key    = var.confluent_cloud_api_key
  cloud_api_secret = var.confluent_cloud_api_secret
}

provider "aws" {
  region = var.aws_region
}

# Confluent Cloud Environment
resource "confluent_environment" "main" {
  display_name = var.environment_name

  stream_governance {
    package = var.stream_governance_package
  }
}

# PrivateLink Network
resource "confluent_network" "privatelink" {
  display_name     = var.network_name
  cloud            = "AWS"
  region           = var.aws_region
  connection_types = ["PRIVATELINK"]
  zones            = var.availability_zones

  environment {
    id = confluent_environment.main.id
  }

  dns_config {
    resolution = "PRIVATE"
  }
}

# Dedicated Kafka Cluster
resource "confluent_kafka_cluster" "dedicated" {
  display_name = var.cluster_name
  availability = var.cluster_availability
  cloud        = "AWS"
  region       = var.aws_region

  dedicated {
    cku = var.cluster_cku
  }

  environment {
    id = confluent_environment.main.id
  }

  network {
    id = confluent_network.privatelink.id
  }
}

# PrivateLink Access - Allow AWS Account to connect
resource "confluent_private_link_access" "aws" {
  display_name = "${var.cluster_name}-privatelink-access"

  aws {
    account = var.aws_account_id
  }

  environment {
    id = confluent_environment.main.id
  }

  network {
    id = confluent_network.privatelink.id
  }
}

# Wait for PrivateLink service to be ready in AWS
resource "time_sleep" "wait_for_privatelink" {
  depends_on = [
    confluent_private_link_access.aws,
    confluent_kafka_cluster.dedicated
  ]

  create_duration = "120s"
}

# Service Account for Cluster Management
resource "confluent_service_account" "cluster_admin" {
  display_name = "${var.cluster_name}-admin"
  description  = "Service account for ${var.cluster_name} cluster administration"
}

# Role binding for cluster admin
resource "confluent_role_binding" "cluster_admin" {
  principal   = "User:${confluent_service_account.cluster_admin.id}"
  role_name   = "CloudClusterAdmin"
  crn_pattern = confluent_kafka_cluster.dedicated.rbac_crn
}

# API Key for cluster admin
resource "confluent_api_key" "cluster_admin_key" {
  display_name = "${var.cluster_name}-admin-api-key"
  description  = "API Key for ${var.cluster_name} cluster admin"

  owner {
    id          = confluent_service_account.cluster_admin.id
    api_version = confluent_service_account.cluster_admin.api_version
    kind        = confluent_service_account.cluster_admin.kind
  }

  managed_resource {
    id          = confluent_kafka_cluster.dedicated.id
    api_version = confluent_kafka_cluster.dedicated.api_version
    kind        = confluent_kafka_cluster.dedicated.kind

    environment {
      id = confluent_environment.main.id
    }
  }

  lifecycle {
    # Skip waiting for API key to sync since cluster is only accessible via PrivateLink
    # and Terraform is running outside the VPC
    prevent_destroy = false
  }

  disable_wait_for_ready = true

  depends_on = [
    confluent_role_binding.cluster_admin,
    confluent_private_link_access.aws
  ]
}

# AWS Security Group for VPC Endpoint
resource "aws_security_group" "privatelink" {
  name        = "${var.cluster_name}-privatelink-sg"
  description = "Security group for Confluent Cloud PrivateLink endpoint"
  vpc_id      = var.aws_vpc_id

  ingress {
    description = "Kafka protocol"
    from_port   = 9092
    to_port     = 9092
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.selected.cidr_block]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.selected.cidr_block]
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.selected.cidr_block]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(
    var.tags,
    {
      Name = "${var.cluster_name}-privatelink-sg"
    }
  )
}

# AWS VPC Endpoint for PrivateLink
resource "aws_vpc_endpoint" "privatelink" {
  vpc_id              = var.aws_vpc_id
  service_name        = confluent_network.privatelink.aws[0].private_link_endpoint_service
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.aws_subnet_ids
  security_group_ids  = [aws_security_group.privatelink.id]
  private_dns_enabled = false

  tags = merge(
    var.tags,
    {
      Name = "${var.cluster_name}-privatelink-endpoint"
    }
  )

  depends_on = [
    time_sleep.wait_for_privatelink
  ]
}

# Route53 Private Hosted Zone
resource "aws_route53_zone" "privatelink" {
  name = confluent_network.privatelink.dns_domain

  vpc {
    vpc_id = var.aws_vpc_id
  }

  tags = merge(
    var.tags,
    {
      Name = "${var.cluster_name}-privatelink-zone"
    }
  )
}

# Route53 Record for wildcard domain
resource "aws_route53_record" "privatelink" {
  zone_id = aws_route53_zone.privatelink.zone_id
  name    = "*.${confluent_network.privatelink.dns_domain}"
  type    = "CNAME"
  ttl     = 60
  records = [aws_vpc_endpoint.privatelink.dns_entry[0].dns_name]
}

# Data source for VPC information
data "aws_vpc" "selected" {
  id = var.aws_vpc_id
}

# Data source for latest Amazon Linux 2 AMI
data "aws_ami" "amazon_linux_2" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Security Group for EC2 Test Instance
resource "aws_security_group" "test_instance" {
  count       = var.create_test_instance ? 1 : 0
  name        = "${var.cluster_name}-test-instance-sg"
  description = "Security group for EC2 test instance"
  vpc_id      = var.aws_vpc_id

  ingress {
    description = "SSH from allowed CIDR"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(
    var.tags,
    {
      Name = "${var.cluster_name}-test-instance-sg"
    }
  )
}

# EC2 Test Instance
resource "aws_instance" "test" {
  count                  = var.create_test_instance ? 1 : 0
  ami                    = data.aws_ami.amazon_linux_2.id
  instance_type          = var.ec2_instance_type
  key_name               = var.ec2_key_name != "" ? var.ec2_key_name : null
  subnet_id              = var.aws_subnet_ids[0]
  vpc_security_group_ids = [aws_security_group.test_instance[0].id]

  associate_public_ip_address = true

  user_data = <<-EOF
              #!/bin/bash
              # Update system
              yum update -y

              # Install required tools
              yum install -y wget curl telnet nc jq

              # Install kcat (kafkacat)
              curl -L https://github.com/edenhill/kcat/archive/refs/tags/1.7.1.tar.gz -o /tmp/kcat.tar.gz
              yum install -y gcc gcc-c++ make librdkafka-devel yajl-devel avro-c-devel
              cd /tmp
              tar -xzf kcat.tar.gz
              cd kcat-1.7.1
              ./configure
              make
              make install

              # Create helper script for Kafka connection testing
              cat > /home/ec2-user/test-kafka.sh << 'SCRIPT'
              #!/bin/bash
              # Kafka Connection Test Script
              # Usage: ./test-kafka.sh <bootstrap-endpoint> <api-key> <api-secret>

              if [ "$#" -ne 3 ]; then
                  echo "Usage: $0 <bootstrap-endpoint> <api-key> <api-secret>"
                  echo "Example: $0 pkc-xxxxx.eu-south-1.aws.confluent.cloud:9092 API_KEY API_SECRET"
                  exit 1
              fi

              BOOTSTRAP="$1"
              API_KEY="$2"
              API_SECRET="$3"

              echo "Testing DNS resolution..."
              host_part=$(echo "$BOOTSTRAP" | cut -d':' -f1)
              nslookup "$host_part"

              echo ""
              echo "Testing TCP connectivity..."
              nc -zv "$host_part" 9092

              echo ""
              echo "Testing Kafka connection with kcat..."
              kcat -b "$BOOTSTRAP" \
                -X security.protocol=SASL_SSL \
                -X sasl.mechanisms=PLAIN \
                -X sasl.username="$API_KEY" \
                -X sasl.password="$API_SECRET" \
                -L
              SCRIPT

              chmod +x /home/ec2-user/test-kafka.sh
              chown ec2-user:ec2-user /home/ec2-user/test-kafka.sh

              # Create configuration file template
              cat > /home/ec2-user/kafka.properties.template << 'TEMPLATE'
              bootstrap.servers=REPLACE_WITH_BOOTSTRAP_ENDPOINT
              security.protocol=SASL_SSL
              sasl.mechanisms=PLAIN
              sasl.username=REPLACE_WITH_API_KEY
              sasl.password=REPLACE_WITH_API_SECRET
              TEMPLATE

              chown ec2-user:ec2-user /home/ec2-user/kafka.properties.template

              # Add completion message
              echo "Setup complete! Use /home/ec2-user/test-kafka.sh to test connectivity" > /home/ec2-user/README.txt
              chown ec2-user:ec2-user /home/ec2-user/README.txt
              EOF

  tags = merge(
    var.tags,
    {
      Name = "${var.cluster_name}-test-instance"
    }
  )

  depends_on = [
    aws_vpc_endpoint.privatelink,
    aws_route53_record.privatelink
  ]
}