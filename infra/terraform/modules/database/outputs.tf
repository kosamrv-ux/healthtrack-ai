output "endpoint" {
  value     = aws_db_instance.main.address
  sensitive = true
}

output "db_secret_arn" {
  value = aws_secretsmanager_secret.db_credentials.arn
}

output "kms_key_arn" {
  value = aws_kms_key.rds.arn
}
