resource "aws_iam_role" "ec2_ssm" {
  name        = "DevOps-EC2-SSM-Role"
  description = "Allows EC2 instances to communicate with AWS Systems Manager for automated DevOps deployments."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ec2_ssm" {
  role       = aws_iam_role.ec2_ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ec2_ssm" {
  name = "DevOps-EC2-SSM-Role"
  role = aws_iam_role.ec2_ssm.name
}

resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = [
    "sts.amazonaws.com"
  ]

  thumbprint_list = [
    "ab9d0263244dd0326eb67015705a667e79cfe998"
  ]
}

resource "aws_iam_role" "github_actions" {
  name        = "DevOps-GitHub-Actions-Role"
  description = "Allows GitHub Actions to deploy the DevOps application to EC2 using OIDC and AWS Systems Manager."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = aws_iam_openid_connect_provider.github.arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:vladc04/devops-project:environment:stage"
          "token.actions.githubusercontent.com:ref" = "refs/heads/main"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "github_ssm_deploy" {
  name = "DevOps-SSM-Deploy-Policy"
  role = aws_iam_role.github_actions.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowStageDeployment"
        Effect = "Allow"
        Action = "ssm:SendCommand"
        Resource = [
          "arn:aws:ssm:eu-central-1::document/AWS-RunShellScript",
          aws_instance.devops.arn
        ]
      },
      {
        Sid      = "AllowCommandStatus"
        Effect   = "Allow"
        Action   = "ssm:GetCommandInvocation"
        Resource = "*"
      }
    ]
  })
}
resource "aws_iam_role" "github_actions_prod" {
  name        = "DevOps-GitHub-Actions-PROD-Role"
  description = "Allows GitHub Actions to deploy to PROD using OIDC and AWS Systems Manager."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = aws_iam_openid_connect_provider.github.arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:vladc04/devops-project:environment:prod"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "github_ssm_deploy_prod" {
  name = "DevOps-SSM-PROD-Deploy-Policy"
  role = aws_iam_role.github_actions_prod.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowProdDeployment"
        Effect = "Allow"
        Action = "ssm:SendCommand"
        Resource = [
          "arn:aws:ssm:eu-central-1::document/AWS-RunShellScript",
          aws_instance.prod.arn
        ]
      },
      {
        Sid      = "AllowCommandStatus"
        Effect   = "Allow"
        Action   = "ssm:GetCommandInvocation"
        Resource = "*"
      }
    ]
  })
}
