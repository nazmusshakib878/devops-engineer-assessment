# Mock-provider test: proves the staging configuration plans and applies
# end to end without a real AWS account. Data sources are mocked; every
# resource assertion below runs against Terraform's mock AWS provider.
# This is IaC correctness evidence, not a real AWS deployment.

mock_provider "aws" {
  mock_data "aws_subnet" {
    defaults = {
      id     = "subnet-0123456789abcdef0"
      vpc_id = "vpc-0123456789abcdef0"
    }
  }
  mock_data "aws_ami" {
    defaults = {
      id = "ami-0123456789abcdef0"
    }
  }
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

variables {
  aws_region   = "us-east-1"
  environment  = "staging"
  subnet_id    = "subnet-0123456789abcdef0"
  allowed_cidr = "203.0.113.10/32"
  image        = "ghcr.io/nazmusshakib878/devops-engineer-assessment:sha-9955501a35febe8a3f67b5da779c13060cbce182"
}

run "staging_apply" {
  command = apply

  assert {
    condition     = aws_instance.app.instance_type == "t3.micro"
    error_message = "staging instance must be t3.micro"
  }

  assert {
    condition     = aws_instance.app.associate_public_ip_address == true
    error_message = "instance must get a public IP for the reviewer health check"
  }

  assert {
    condition     = aws_instance.app.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 must be required"
  }

  assert {
    condition     = aws_instance.app.root_block_device[0].encrypted == true
    error_message = "root volume must be encrypted"
  }

  assert {
    condition     = one(aws_security_group.app.ingress).from_port == 8080 && one(aws_security_group.app.ingress).to_port == 8080
    error_message = "security group must expose only port 8080"
  }

  assert {
    condition     = contains(one(aws_security_group.app.ingress).cidr_blocks, "203.0.113.10/32")
    error_message = "security group ingress must be limited to the reviewer CIDR"
  }

  assert {
    condition     = aws_cloudwatch_log_group.app.retention_in_days == 14
    error_message = "CloudWatch log group must keep 14 days of logs"
  }

  assert {
    condition     = aws_iam_role_policy_attachment.ssm.policy_arn == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    error_message = "instance role must carry SSM core policy for deploys"
  }

  assert {
    condition     = output.log_group == "/devops-assessment/staging/app"
    error_message = "log group output must name the staging app log group"
  }
}
