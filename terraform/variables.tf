variable "aws_region" { type = string }
variable "environment" {
  type = string
  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production."
  }
}
variable "subnet_id" { type = string }
variable "allowed_cidr" {
  type        = string
  description = "Reviewer IP CIDR allowed to reach port 8080."
}
variable "image" {
  type        = string
  description = "Public GHCR image including immutable sha-<full commit> tag."
  validation {
    condition     = can(regex("^ghcr\\.io/[a-z0-9._/-]+:sha-[a-f0-9]{40}$", var.image))
    error_message = "Use a public GHCR image with a full sha-<commit> tag."
  }
}
variable "instance_type" {
  type    = string
  default = "t3.micro"
}
