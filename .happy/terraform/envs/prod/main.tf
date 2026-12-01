module "stack" {
  source              = "./modules/ecs-stack"
  aws_account_id      = var.aws_account_id
  aws_role            = var.aws_role
  happymeta_          = var.happymeta_
  happy_config_secret = var.happy_config_secret
  image_tag           = local.image_tag
  image_tags          = { pangolin = "sha-729a64a", "lineage-qc" = "sha-729a64a" }
  priority            = var.priority
  stack_name          = var.stack_name
  deployment_stage    = "geprod"
  delete_protected    = false
  require_okta        = false
  sql_import_file     = "db_snapshots/dev_backup.sql"
  frontend_url        = "https://theiagenepi.org"
  backend_url         = "https://api.theiagenepi.org"
  stack_prefix        = ""

  wait_for_steady_state = var.wait_for_steady_state
}
