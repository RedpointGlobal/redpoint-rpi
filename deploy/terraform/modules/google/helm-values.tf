# ============================================================
# Redpoint RPI — Render Helm Values Override File
# ============================================================

locals {
  secrets_provider = var.enable_secret_manager ? "sdk" : "kubernetes"

  helm_values_content = templatefile("${path.module}/helm-values.tftpl", {
    rpi_image_tag               = var.rpi_image_tag
    sql_instance_ip             = google_sql_database_instance.rpi.public_ip_address
    sql_admin_password          = var.sql_admin_password
    service_account_email       = google_service_account.rpi.email
    project_id                  = var.project_id
    name_prefix                 = var.name_prefix
    secrets_provider            = local.secrets_provider
    ingress_domain              = var.ingress_domain
    enable_luxsci               = var.enable_luxsci
    luxsci_integration_host     = var.luxsci_integration_host
    luxsci_users                = var.luxsci_users
    luxsci_postgres_host        = var.luxsci_postgres_host
    luxsci_postgres_username    = var.luxsci_postgres_username
    luxsci_sftp_host            = var.luxsci_sftp_host
    luxsci_sftp_upload_username = var.luxsci_sftp_upload_username
    luxsci_sftp_access_username = var.luxsci_sftp_access_username
  })
}

resource "local_file" "helm_values" {
  filename        = "${path.module}/generated-values.yaml"
  content         = local.helm_values_content
  file_permission = "0640"
}
