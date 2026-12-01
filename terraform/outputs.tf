output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.devops.id
}

output "public_ip" {
  description = "EC2 public IP address"
  value       = aws_instance.devops.public_ip
}

output "application_url" {
  description = "Task Manager URL"
  value       = "http://${aws_instance.devops.public_ip}"
}

output "ssh_command" {
  description = "SSH connection command"
  value       = "ssh -i ~/.ssh/devops-ec2 ubuntu@${aws_instance.devops.public_ip}"
}

output "prod_instance_id" {
  description = "PROD EC2 instance ID"
  value       = aws_instance.prod.id
}

output "prod_public_ip" {
  description = "PROD EC2 public IP address"
  value       = aws_instance.prod.public_ip
}

output "prod_application_url" {
  description = "PROD Task Manager URL"
  value       = "http://${aws_instance.prod.public_ip}"
}

output "prod_ssh_command" {
  description = "PROD SSH connection command"
  value       = "ssh -i ~/.ssh/devops-ec2 ubuntu@${aws_instance.prod.public_ip}"
}

output "prod_github_role_arn" {
  description = "GitHub Actions PROD IAM Role ARN"
  value       = aws_iam_role.github_actions_prod.arn
}
