# Confluent Cloud Dedicated Cluster with AWS PrivateLink (Milan Region)

This Terraform configuration creates a Confluent Cloud dedicated Kafka cluster in the AWS Milan region (eu-south-1) with private connectivity using AWS PrivateLink.

## Architecture Overview

The infrastructure includes:

- **Confluent Cloud Environment** with Stream Governance
- **PrivateLink Network** in AWS Milan region with private DNS resolution
- **Dedicated Kafka Cluster** with configurable CKUs and multi-zone availability
- **PrivateLink Access** configuration for your AWS account
- **AWS VPC Endpoint** for secure, private connectivity
- **Route53 Private Hosted Zone** with DNS records for cluster access
- **Security Group** with appropriate ingress/egress rules
- **Service Account** with cluster admin permissions and API keys
- **EC2 Test Instance** (optional) with pre-installed testing tools (kcat, nc, jq)

## EC2 Test Instance

The configuration optionally creates an EC2 test instance within your VPC for connectivity testing:

- **Purpose**: Provides a ready-to-use environment for testing Kafka connectivity via PrivateLink
- **AMI**: Latest Amazon Linux 2
- **Pre-installed tools**: kcat (kafkacat), netcat, jq, telnet, curl
- **Helper script**: `/home/ec2-user/test-kafka.sh` for quick connectivity tests
- **Access**: Public IP with SSH access (configurable CIDR)

To disable the test instance, set `create_test_instance = false` in your `terraform.tfvars`.

## Prerequisites

Before applying this configuration, ensure you have:

1. **Confluent Cloud Account**
   - Sign up at https://confluent.cloud
   - Create Cloud API Keys at https://confluent.cloud/settings/api-keys
   - Note: You need OrganizationAdmin role to create environments

2. **AWS Account and VPC**
   - A VPC in the eu-south-1 (Milan) region
   - At least 2-3 subnets across different availability zones (for MULTI_ZONE)
   - Outbound internet access from your VPC for Schema Registry, ksqlDB, and CLI operations
   - Your AWS Account ID

3. **Terraform**
   - Terraform >= 1.0
   - AWS credentials configured (via AWS CLI, environment variables, or IAM role)

4. **EC2 Key Pair (for test instance)**
   - Create an EC2 key pair in the eu-south-1 region (only needed if `create_test_instance = true`)
   - Download and save the `.pem` file securely
   - Set permissions: `chmod 400 ~/.ssh/your-key-pair.pem`

5. **Supported Availability Zones**
   - Ensure your VPC subnets are in supported availability zones
   - Note: AWS `us-east-1`'s `use1-az3` is not supported by Confluent

## Important Limitations

- **No Conversion**: Existing Confluent Cloud networks cannot be converted to use AWS PrivateLink
- **DNS Resolution**: Cannot be modified after network provisioning
- **Region Restriction**: Cross-region connections are not supported
- **One-Way Connection**: PrivateLink provides one-way connectivity from your VPC to Confluent Cloud

## Setup Instructions

### 1. Clone and Configure

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
```

### 2. Update Variables

Edit `terraform.tfvars` with your actual values:

```hcl
# Confluent Cloud API credentials
confluent_cloud_api_key    = "YOUR_CONFLUENT_API_KEY"
confluent_cloud_api_secret = "YOUR_CONFLUENT_API_SECRET"

# AWS configuration
aws_account_id = "123456789012"
aws_vpc_id     = "vpc-abc123"
aws_subnet_ids = ["subnet-123", "subnet-456", "subnet-789"]

# EC2 test instance (optional but recommended)
create_test_instance = true
ec2_key_name         = "your-key-pair-name"  # Your existing EC2 key pair
allowed_ssh_cidr     = "YOUR_IP/32"          # Your public IP for SSH access
```

### 3. Initialize Terraform

```bash
terraform init
```

### 4. Review the Plan

```bash
terraform plan
```

### 5. Apply the Configuration

```bash
terraform apply
```

The provisioning process typically takes 15-30 minutes for a dedicated cluster.

## Configuration Details

### Cluster Specifications

- **Type**: Dedicated
- **Default CKUs**: 2 (configurable via `cluster_cku` variable)
- **Availability**: Multi-zone by default (configurable)
- **Region**: AWS Milan (eu-south-1)

### Network Configuration

- **Type**: PrivateLink
- **DNS Resolution**: Private
- **Connection**: One-way from your VPC to Confluent Cloud

### Security

- Service account with CloudClusterAdmin role
- Security group restricting access to ports 9092 (Kafka), 443 (HTTPS), 80 (HTTP)
- Traffic limited to your VPC CIDR block
- Private DNS resolution within your VPC

## Post-Deployment

### Retrieve Credentials

After successful deployment, retrieve the cluster credentials:

```bash
# View cluster admin API key
terraform output cluster_admin_api_key

# View cluster admin API secret (sensitive)
terraform output -raw cluster_admin_api_secret
```

### Test Connectivity

If you enabled `create_test_instance = true`, an EC2 instance is automatically created for testing:

**Step 1: SSH into the test instance**

```bash
# Get the SSH command from Terraform output
terraform output ssh_connection_command

# Or manually SSH using the public IP
ssh -i ~/.ssh/your-key-pair.pem ec2-user@<test-instance-public-ip>
```

**Step 2: Run the pre-installed test script**

```bash
# The instance includes a helper script for testing
~/test-kafka.sh <bootstrap-endpoint> <api-key> <api-secret>

# Or get the command from Terraform output
terraform output -raw cluster_admin_api_secret  # Get the secret first
# Then use it in the test script
```

**Step 3: Manual connectivity tests**

```bash
# Test DNS resolution
nslookup <bootstrap-endpoint>

# Test TCP connectivity
nc -zv <bootstrap-host> 9092

# Test with kcat (pre-installed)
kcat -b <bootstrap-endpoint>:9092 \
  -X security.protocol=SASL_SSL \
  -X sasl.mechanisms=PLAIN \
  -X sasl.username=<api-key> \
  -X sasl.password=<api-secret> \
  -L
```

**Note:** If you didn't create a test instance, you can test from any EC2 instance or resource within your VPC using the manual connectivity tests above.

### Access Endpoints

```bash
# Kafka bootstrap endpoint
terraform output cluster_bootstrap_endpoint

# REST endpoint
terraform output cluster_rest_endpoint

# EC2 test instance details (if enabled)
terraform output test_instance_public_ip
terraform output ssh_connection_command
```

## Customization

### Adjust Cluster Size

Modify `cluster_cku` in `terraform.tfvars`:

```hcl
cluster_cku = 4  # Increase to 4 CKUs
```

### Change Availability

For single-zone deployment (lower cost):

```hcl
cluster_availability = "SINGLE_ZONE"
```

### Advanced Stream Governance

For enhanced features like client-side field-level encryption:

```hcl
stream_governance_package = "ADVANCED"
```

### EC2 Test Instance Options

Disable the test instance:

```hcl
create_test_instance = false
```

Use a larger instance type:

```hcl
ec2_instance_type = "t3.small"
```

Restrict SSH access to your IP only:

```hcl
allowed_ssh_cidr = "203.0.113.25/32"  # Replace with your public IP
```

## Troubleshooting

### DNS Resolution Issues

If DNS resolution fails:

1. Verify `private_dns_enabled = false` on VPC endpoint
2. Check Route53 hosted zone is associated with your VPC
3. Ensure wildcard CNAME record exists and points to VPC endpoint DNS

### Connectivity Issues

1. Verify security group allows traffic on ports 9092, 443, 80
2. Check that VPC endpoint status is "available"
3. Ensure your AWS account ID is correctly configured in PrivateLink access
4. Verify subnets have route tables configured for internet access (for Schema Registry)

### Terraform State

To view full state:

```bash
terraform show
```

To refresh outputs:

```bash
terraform refresh
terraform output
```

## Cost Considerations

- **Dedicated Cluster**: Billed per CKU per hour
- **PrivateLink**: AWS charges for VPC endpoint hours and data transfer
- **Stream Governance**: Additional cost based on package (ESSENTIALS or ADVANCED)

Refer to [Confluent Cloud Pricing](https://www.confluent.io/confluent-cloud/pricing/) for current rates.

## Complete Example Workflow

Here's a complete example of deploying and testing the infrastructure:

```bash
# 1. Initialize and apply
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your values
terraform init
terraform apply

# 2. Get the test instance IP and credentials
TEST_IP=$(terraform output -raw test_instance_public_ip)
BOOTSTRAP=$(terraform output -raw cluster_bootstrap_endpoint)
API_KEY=$(terraform output -raw cluster_admin_api_key)
API_SECRET=$(terraform output -raw cluster_admin_api_secret)

# 3. SSH into the test instance
ssh -i ~/.ssh/your-key-pair.pem ec2-user@$TEST_IP

# 4. Inside the EC2 instance, test connectivity
~/test-kafka.sh $BOOTSTRAP $API_KEY $API_SECRET

# 5. Create a test topic (from the EC2 instance)
# Note: You'll need to install Confluent CLI or use the Cloud UI for topic management

# 6. When done, destroy everything
terraform destroy
```

## Cleanup

To destroy all resources:

```bash
terraform destroy
```

**Warning**: This will permanently delete your Kafka cluster and all associated data.

## Additional Resources

- [Confluent Cloud Documentation](https://docs.confluent.io/cloud/current/)
- [AWS PrivateLink Setup Guide](https://docs.confluent.io/cloud/current/networking/private-links/aws-privatelink.html)
- [Terraform Confluent Provider](https://registry.terraform.io/providers/confluentinc/confluent/latest/docs)
- [Confluent Cloud API](https://docs.confluent.io/cloud/current/api.html)

## Support

For issues with:
- **Terraform Configuration**: Check [provider documentation](https://registry.terraform.io/providers/confluentinc/confluent/latest/docs)
- **Confluent Cloud**: Contact [Confluent Support](https://support.confluent.io/)
- **AWS Resources**: Refer to [AWS Documentation](https://docs.aws.amazon.com/)