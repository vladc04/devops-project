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
