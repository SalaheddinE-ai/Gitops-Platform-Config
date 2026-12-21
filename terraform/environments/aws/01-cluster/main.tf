# Kubernetes on AWS within the AWS Academy sandbox limits:
#   - no EKS, no IAM role creation, t3.small at most
#   => k3s on EC2: 1 server + N agents, in a dedicated VPC.
# Nodes are administered through SSM Session Manager (LabInstanceProfile);
# no SSH port is opened. Only the Kubernetes API is reachable, from your IP.

data "http" "my_ip" {
  count = var.admin_cidr == null ? 1 : 0
  url   = "https://checkip.amazonaws.com"
}

locals {
  admin_cidr = var.admin_cidr != null ? var.admin_cidr : "${chomp(data.http.my_ip[0].response_body)}/32"
  server_ip  = "10.20.1.10"
}

# Amazon Linux 2023, resolved through the public SSM parameter
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_availability_zones" "available" {
  state = "available"
}

# ---------------------------------------------------------------- network
resource "aws_vpc" "this" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = var.cluster_name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.cluster_name }
}

# One public subnet: nodes need outbound internet (images, SSM) and no NAT
# Gateway keeps the cost at zero. Inbound traffic is closed by the security group.
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = "10.20.1.0/24"
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true
  tags                    = { Name = "${var.cluster_name}-public" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.cluster_name}-public" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "nodes" {
  name        = "${var.cluster_name}-nodes"
  description = "k3s nodes: free traffic between nodes, API from the admin IP only"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "All traffic between cluster nodes"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    self        = true
  }

  ingress {
    description = "Kubernetes API from the administrator"
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = [local.admin_cidr]
  }

  egress {
    description = "Images, packages, SSM"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.cluster_name}-nodes" }
}

# Fixed public IP for the API server, known before boot so it can be put in
# the TLS certificate (--tls-san).
resource "aws_eip" "server" {
  domain = "vpc"
  tags   = { Name = "${var.cluster_name}-server" }
}

resource "random_password" "k3s_token" {
  length  = 48
  special = false
}

# ---------------------------------------------------------------- nodes
locals {
  server_user_data = <<-EOT
    #!/bin/bash
    set -euo pipefail
    curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION='${var.k3s_version}' K3S_TOKEN='${random_password.k3s_token.result}' sh -s - server \
      --node-ip ${local.server_ip} \
      --tls-san ${aws_eip.server.public_ip} \
      --disable traefik --disable servicelb \
      --write-kubeconfig-mode 600
  EOT
  agent_user_data = <<-EOT
    #!/bin/bash
    set -euo pipefail
    until curl -sk https://${local.server_ip}:6443/ping >/dev/null; do sleep 5; done
    curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION='${var.k3s_version}' K3S_TOKEN='${random_password.k3s_token.result}' \
      K3S_URL='https://${local.server_ip}:6443' sh -s - agent
  EOT
}

resource "aws_instance" "server" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  private_ip             = local.server_ip
  vpc_security_group_ids = [aws_security_group.nodes.id]
  iam_instance_profile   = var.instance_profile
  user_data              = local.server_user_data

  metadata_options {
    http_tokens = "required" # IMDSv2 only
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "${var.cluster_name}-server", Role = "k3s-server" }
}

resource "aws_eip_association" "server" {
  instance_id   = aws_instance.server.id
  allocation_id = aws_eip.server.id
}

resource "aws_instance" "agent" {
  count                  = var.agent_count
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.nodes.id]
  iam_instance_profile   = var.instance_profile
  user_data              = local.agent_user_data

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "${var.cluster_name}-agent-${count.index}", Role = "k3s-agent" }

  depends_on = [aws_instance.server]
}

# ---------------------------------------------------------------- kubeconfig
# Read through SSM (no SSH): wait for k3s, fetch /etc/rancher/k3s/k3s.yaml,
# point it at the Elastic IP and keep it outside the repository.
resource "terraform_data" "kubeconfig" {
  triggers_replace = [aws_instance.server.id, aws_eip_association.server.id]

  input = {
    path = pathexpand(var.kubeconfig_path)
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    environment = {
      AWS_REGION  = var.region
      INSTANCE_ID = aws_instance.server.id
      PUBLIC_IP   = aws_eip.server.public_ip
      CONTEXT     = var.cluster_name
      KUBECONFIG_OUT = pathexpand(var.kubeconfig_path)
    }
    command = "${path.module}/fetch-kubeconfig.sh"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "rm -f '${self.input.path}'"
  }
}
