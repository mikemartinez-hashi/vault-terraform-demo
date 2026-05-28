resource "vault_kv_secret_v2" "web_api" {
  mount               = "kv"
  name                = "${var.customer_name}_web_api"
  delete_all_versions = true
  data_json = jsonencode({
    web_api_key = "dummy_web_api_key_for_${var.customer_name}"
  })
}

resource "vault_kv_secret_v2" "backend_api" {
  mount               = "kv"
  name                = "${var.customer_name}_backend_api"
  delete_all_versions = true
  data_json = jsonencode({
    backend_api_key = "dummy_backend_api_key_for_${var.customer_name}"
  })
}
