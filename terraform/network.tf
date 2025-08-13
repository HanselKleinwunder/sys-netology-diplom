#-------------------------------Сеть (VPC, Подсети, Security Groups, Bastion Host)----------------------------------

# Создание VPC
resource "yandex_vpc_network" "main" {
  name = "main-vpc"
}

# Cоздаем NAT для выхода в интернет
resource "yandex_vpc_gateway" "nat_gateway" {
  name = "main-nat-gateway"
  shared_egress_gateway {}
}

# Таблица маршрутизации
resource "yandex_vpc_route_table" "route_table" {
  network_id = yandex_vpc_network.main.id

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.nat_gateway.id
  }
}

# Публичная подсеть в зоне А (для Kibana, Zabbix, ALB, Bastion)
resource "yandex_vpc_subnet" "public_subnet" {
  name           = "public-subnet"
  zone           = var.yc_default_zone
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [var.public_subnet_cidr]
  route_table_id = yandex_vpc_route_table.route_table.id
}

# Публичная подсеть в зоне В
resource "yandex_vpc_subnet" "public_subnet_b" {
  name           = "public-subnet-b"
  zone           = var.yc_default_zone_b
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [var.public_subnet_cidr_b]
  route_table_id = yandex_vpc_route_table.route_table.id
}

# Приватная подсеть в зоне A (для Web Server 1, Elasticsearch)
resource "yandex_vpc_subnet" "private_subnet_a" {
  name           = "private-subnet-a"
  zone           = var.yc_default_zone
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [var.private_subnet_cidr_a]
  route_table_id = yandex_vpc_route_table.route_table.id
}

# Приватная подсеть в зоне B (для Web Server 2)
resource "yandex_vpc_subnet" "private_subnet_b" {
  name           = "private-subnet-b"
  zone           = var.yc_default_zone_b
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [var.private_subnet_cidr_b]
  depends_on     = [yandex_vpc_subnet.private_subnet_a]
  route_table_id = yandex_vpc_route_table.route_table.id
}

# Security Group для Bastion Host
resource "yandex_vpc_security_group" "bastion_sg" {
  name        = "bastion-sg"
  description = "Security group for Bastion Host"
  network_id  = yandex_vpc_network.main.id

  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from anywhere"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    port              = 22
  }
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}

# Security Group для Application Load Balancer (ALB).
resource "yandex_vpc_security_group" "alb_sg" {
  name        = "alb-security-group"
  description = "Security group for Application Load Balancer"
  network_id  = yandex_vpc_network.main.id

  # Входящий трафик на ALB: разрешаем HTTP/HTTPS из интернета
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTP from internet"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    port              = 80
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTPS from internet"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    port              = 443
  }
  # Специальное правило, чтобы Yandex Cloud выполнял внутренние проверки работоспособности самого балансировщика.
  ingress {
    protocol          = "ANY"
    description       = "Health checks"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    predefined_target = "load_balancer_healthchecks"
  }
  # Исходящий HTTP-трафик от ALB к бэкендам (VM) на подсеть A
  egress {
    protocol          = "TCP"
    description       = "Allow HTTP to web-server-1 subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0]]
    from_port         = 80
    to_port           = 80
  }
  # Исходящий HTTP-трафик от ALB к бэкендам (VM) на подсеть B
  egress {
    protocol          = "TCP"
    description       = "Allow HTTP to web-server-2 subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_b.v4_cidr_blocks[0]]
    from_port         = 80
    to_port           = 80
  }
  # Исходящий HTTPS-трафик от ALB к бэкендам (VM) на подсеть A
  egress {
    protocol          = "TCP"
    description       = "Allow HTTPS to web-server-1 subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0]]
    from_port         = 443
    to_port           = 443
  }
  # Исходящий HTTPS-трафик от ALB к бэкендам (VM) на подсеть A
  egress {
    protocol          = "TCP"
    description       = "Allow HTTPS to web-server-2 subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_b.v4_cidr_blocks[0]]
    from_port         = 443
    to_port           = 443
  }
}

# Security Group для Web Servers
resource "yandex_vpc_security_group" "web_sg" {
  name        = "web-sg"
  description = "Security group for Web Servers"
  network_id  = yandex_vpc_network.main.id

  # Разрешаем входящий SSH с Bastion Host
  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from Bastion Host"
    security_group_id = yandex_vpc_security_group.bastion_sg.id
    port              = 22
  }
  # Разрешаем входящий HTTP-трафик с ALB
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTP from ALB"
    security_group_id = yandex_vpc_security_group.alb_sg.id
    port              = 80
  }
  # Разрешаем входящий HTTPS-трафик с ALB
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTPS from ALB"
    security_group_id = yandex_vpc_security_group.alb_sg.id
    port              = 443
  }
  # Входящий трафик от Zabbix Server для сбора метрик
  ingress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics"
    security_group_id = yandex_vpc_security_group.zabbix_sg.id
    port              = 10050
  }
  egress {
    protocol          = "TCP"
    description       = "Send Filebeat logs to Elasticsearch subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0]]
    port              = 5044
  }
  # Исходящий трафик для установки пакетов
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}

# Security Group для Zabbix
resource "yandex_vpc_security_group" "zabbix_sg" {
  name        = "zabbix-sg"
  description = "Security group for Zabbix VM"
  network_id  = yandex_vpc_network.main.id

  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from Bastion Host"
    security_group_id = yandex_vpc_security_group.bastion_sg.id
    port              = 22
  }
  ingress {
    protocol       = "TCP"
    description       = "Allow HTTP access for Zabbix UI"
    v4_cidr_blocks = ["0.0.0.0/0"]
    port           = 8080
  }
  # Входящий трафик от агентов (активные проверки)
  ingress {
    protocol          = "TCP"
    description       = "Allow Zabbix Agents for Active Checks"
    v4_cidr_blocks    = [
      yandex_vpc_subnet.public_subnet.v4_cidr_blocks[0],
      yandex_vpc_subnet.public_subnet_b.v4_cidr_blocks[0],
      yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0],
      yandex_vpc_subnet.private_subnet_b.v4_cidr_blocks[0]
    ]
    port              = 10051
  }
  # Исходящий трафик от Zabbix Server к агентам (пассивные проверки)
  egress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics from web"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0], yandex_vpc_subnet.private_subnet_b.v4_cidr_blocks[0]]
    port              = 10050
  }
  egress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics from elasticsearch"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0]]
    port              = 10050
  }
  egress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics from kibana"
    v4_cidr_blocks    = [yandex_vpc_subnet.public_subnet.v4_cidr_blocks[0], yandex_vpc_subnet.public_subnet_b.v4_cidr_blocks[0]]
    port              = 10050
  }
  # Исходящий трафик для установки пакетов
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}

# Security Group для Elasticsearch
resource "yandex_vpc_security_group" "elasticsearch_sg" {
  name        = "elasticsearch-sg"
  description = "Security group for Elasticsearch VM"
  network_id  = yandex_vpc_network.main.id

  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from Bastion Host"
    security_group_id = yandex_vpc_security_group.bastion_sg.id
    port              = 22
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow Kibana to access Elasticsearch"
    security_group_id = yandex_vpc_security_group.kibana_sg.id
    port              = 9200
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow Web to access Elasticsearch"
    security_group_id = yandex_vpc_security_group.web_sg.id
    port              = 9200
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow Filebeat to send logs to Elasticsearch"
    security_group_id = yandex_vpc_security_group.web_sg.id
    port              = 5044
  }
  # Входящий трафик от Zabbix Server для сбора метрик
  ingress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics"
    security_group_id = yandex_vpc_security_group.zabbix_sg.id
    port              = 10050
  }
  # Исходящий трафик для установки пакетов
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}

# Security Group для Kibana
resource "yandex_vpc_security_group" "kibana_sg" {
  name        = "kibana-sg"
  description = "Security group for Kibana VM"
  network_id  = yandex_vpc_network.main.id

  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from Bastion Host"
    security_group_id = yandex_vpc_security_group.bastion_sg.id
    port              = 22
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTP access to Kibana from anywhere"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    port              = 5601
  }
  # Входящий трафик от Zabbix Server для сбора метрик
  ingress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics"
    security_group_id = yandex_vpc_security_group.zabbix_sg.id
    port              = 10050
  }
  # Исходящий трафик для установки пакетов
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}
