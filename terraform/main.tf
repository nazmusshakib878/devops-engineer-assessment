data "aws_subnet" "selected" { id = var.subnet_id }
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023*-kernel-6.1-x86_64"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
}
data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}
resource "aws_cloudwatch_log_group" "app" {
  name              = "/devops-assessment/${var.environment}/app"
  retention_in_days = 14
}
resource "aws_iam_role" "instance" {
  name               = "devops-assessment-${var.environment}-instance"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}
resource "aws_iam_role_policy" "logs" {
  role   = aws_iam_role.instance.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"], Resource = "${aws_cloudwatch_log_group.app.arn}:*" }] })
}
resource "aws_iam_instance_profile" "app" {
  name = "devops-assessment-${var.environment}"
  role = aws_iam_role.instance.name
}
resource "aws_security_group" "app" {
  name        = "devops-assessment-${var.environment}"
  description = "Application access from explicitly allowed CIDR"
  vpc_id      = data.aws_subnet.selected.vpc_id
  ingress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
resource "aws_instance" "app" {
  depends_on                  = [aws_iam_role_policy_attachment.ssm, aws_iam_role_policy.logs]
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.app.id]
  iam_instance_profile        = aws_iam_instance_profile.app.name
  user_data                   = templatefile("${path.module}/user-data.sh.tftpl", { image = var.image, region = var.aws_region, log_group = aws_cloudwatch_log_group.app.name, environment = var.environment })
  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    encrypted   = true
    volume_size = 12
    volume_type = "gp3"
  }
  tags = { Name = "devops-assessment-${var.environment}" }
}
output "instance_id" { value = aws_instance.app.id }
output "public_ip" { value = aws_instance.app.public_ip }
output "log_group" { value = aws_cloudwatch_log_group.app.name }
