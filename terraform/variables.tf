variable "confluent_cloud_api_key" {
  description = "Confluent Cloud API Key"
  type        = string
  sensitive   = true
}

variable "confluent_cloud_api_secret" {
  description = "Confluent Cloud API Secret"
  type        = string
  sensitive   = true
}

variable "environment_name" {
  description = "Name of the Confluent Cloud environment"
  type        = string
  default     = "production"
}

variable "stream_governance_package" {
  description = "Stream Governance package (ESSENTIALS or ADVANCED)"
  type        = string
  default     = "ESSENTIALS"
  validation {
    condition     = contains(["ESSENTIALS", "ADVANCED"], var.stream_governance_package)
    error_message = "Stream governance package must be either ESSENTIALS or ADVANCED."
  }
}

variable "network_name" {
  description = "Name of the PrivateLink network"
  type        = string
  default     = "aws-privatelink-milan"
}

variable "cluster_name" {
  description = "Name of the Kafka cluster"
  type        = string
  default     = "dedicated-kafka-milan"
}

variable "cluster_availability" {
  description = "Cluster availability (SINGLE_ZONE or MULTI_ZONE)"
  type        = string
  default     = "MULTI_ZONE"
  validation {
    condition     = contains(["SINGLE_ZONE", "MULTI_ZONE"], var.cluster_availability)
    error_message = "Cluster availability must be either SINGLE_ZONE or MULTI_ZONE."
  }
}

variable "cluster_cku" {
  description = "Number of Confluent Kafka Units (CKUs) for the dedicated cluster"
  type        = number
  default     = 2
  validation {
    condition     = var.cluster_cku >= 1
    error_message = "CKU must be at least 1."
  }
}

variable "aws_region" {
  description = "AWS region (Milan)"
  type        = string
  default     = "eu-south-1"
}

variable "availability_zones" {
  description = "List of availability zones for the cluster"
  type        = list(string)
  default     = ["eu-south-1a", "eu-south-1b", "eu-south-1c"]
}

variable "aws_account_id" {
  description = "AWS Account ID that will be allowed to connect via PrivateLink"
  type        = string
}

variable "aws_vpc_id" {
  description = "AWS VPC ID where the PrivateLink endpoint will be created"
  type        = string
}

variable "aws_subnet_ids" {
  description = "List of AWS subnet IDs for the VPC endpoint"
  type        = list(string)
}

variable "tags" {
  description = "Common tags to apply to AWS resources"
  type        = map(string)
  default = {
    Environment = "production"
    ManagedBy   = "terraform"
    Project     = "confluent-kafka"
  }
}

variable "create_test_instance" {
  description = "Whether to create an EC2 test instance for connectivity testing"
  type        = bool
  default     = true
}

variable "ec2_key_name" {
  description = "Name of the EC2 key pair for SSH access to the test instance"
  type        = string
  default     = ""
}

variable "ec2_instance_type" {
  description = "EC2 instance type for the test instance"
  type        = string
  default     = "t3.micro"
}

variable "allowed_ssh_cidr" {
  description = "CIDR block allowed to SSH into the test instance (your IP)"
  type        = string
  default     = "0.0.0.0/0"
}