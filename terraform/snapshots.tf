resource "yandex_compute_snapshot_schedule" "daily_vm_snapshots" {
  name        = "daily-vm-snapshots"
  description = "Daily snapshots for critical VMs"

  schedule_policy {
    expression = "0 15 * * *"
  }

  retention_period = "168h" # Хранить снапшоты 7 дней (168 часов)
  snapshot_count   = 7      # Или хранить последние 7 снапшотов

  snapshot_spec {
    description = "Daily snapshot from schedule"
  }

  # Список ID дисков, которые будут включены в расписание снапшотов
  disk_ids = [
    yandex_compute_instance.bastion.boot_disk[0].disk_id,
    yandex_compute_instance.web_server_1.boot_disk[0].disk_id,
    yandex_compute_instance.web_server_2.boot_disk[0].disk_id,
    yandex_compute_instance.elasticsearch_vm.boot_disk[0].disk_id,
    yandex_compute_instance.kibana_vm.boot_disk[0].disk_id,
	yandex_compute_instance.zabbix_vm.boot_disk[0].disk_id,
  ]
}
