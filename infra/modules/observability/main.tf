data "azurerm_subscription" "current" {}

resource "azurerm_log_analytics_workspace" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = var.retention_in_days
  daily_quota_gb      = var.daily_quota_gb
  tags                = var.tags
}

resource "azurerm_application_insights" "this" {
  name                         = var.name
  location                     = var.location
  resource_group_name          = var.resource_group_name
  workspace_id                 = azurerm_log_analytics_workspace.this.id
  application_type             = "web"
  local_authentication_enabled = false
  tags                         = var.tags
}

resource "azurerm_monitor_workspace" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

# Container Insights: logs, events, and pod and node inventory only, to stay inside the free ingestion allowance.
resource "azurerm_monitor_data_collection_rule" "container_insights" {
  name                = "${var.name}-container-insights"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  destinations {
    log_analytics {
      workspace_resource_id = azurerm_log_analytics_workspace.this.id
      name                  = "workspace"
    }
  }

  data_flow {
    streams      = local.container_insights_streams
    destinations = ["workspace"]
  }

  data_sources {
    extension {
      name           = "ContainerInsightsExtension"
      extension_name = "ContainerInsights"
      streams        = local.container_insights_streams
      extension_json = jsonencode({
        dataCollectionSettings = {
          interval               = "1m"
          namespaceFilteringMode = "Off"
          enableContainerLogV2   = true
        }
      })
    }
  }
}

resource "azurerm_monitor_data_collection_rule_association" "container_insights" {
  name                    = "ContainerInsightsExtension"
  target_resource_id      = var.cluster_id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.container_insights.id
}

resource "azurerm_monitor_data_collection_endpoint" "prometheus" {
  name                = "${var.name}-prometheus"
  location            = var.location
  resource_group_name = var.resource_group_name
  kind                = "Linux"
  tags                = var.tags
}

resource "azurerm_monitor_data_collection_rule" "prometheus" {
  name                        = "${var.name}-prometheus"
  location                    = var.location
  resource_group_name         = var.resource_group_name
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.prometheus.id
  kind                        = "Linux"
  tags                        = var.tags

  destinations {
    monitor_account {
      monitor_account_id = azurerm_monitor_workspace.this.id
      name               = "prometheus"
    }
  }

  data_flow {
    streams      = ["Microsoft-PrometheusMetrics"]
    destinations = ["prometheus"]
  }

  data_sources {
    prometheus_forwarder {
      name    = "PrometheusDataSource"
      streams = ["Microsoft-PrometheusMetrics"]
    }
  }
}

resource "azurerm_monitor_data_collection_rule_association" "prometheus" {
  name                    = "${var.name}-prometheus"
  target_resource_id      = var.cluster_id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.prometheus.id
}

resource "azurerm_monitor_data_collection_rule_association" "prometheus_endpoint" {
  target_resource_id          = var.cluster_id
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.prometheus.id
}

resource "azurerm_monitor_diagnostic_setting" "activity_log" {
  name                       = "${var.name}-activity-log"
  target_resource_id         = data.azurerm_subscription.current.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id

  enabled_log {
    category = "Administrative"
  }

  enabled_log {
    category = "Alert"
  }
}

resource "azurerm_monitor_action_group" "oncall" {
  name                = "${var.name}-oncall"
  resource_group_name = var.resource_group_name
  short_name          = "qacoe-oncall"
  tags                = var.tags

  dynamic "email_receiver" {
    for_each = var.alert_emails
    content {
      name                    = "email-${email_receiver.key}"
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "api_failure_rate" {
  name                 = "${var.name}-api-failure-rate"
  location             = var.location
  resource_group_name  = var.resource_group_name
  scopes               = [azurerm_application_insights.this.id]
  description          = "Sev 1: more than 5% of API requests failed in the last 5 minutes."
  severity             = 1
  evaluation_frequency = "PT5M"
  window_duration      = "PT5M"
  tags                 = var.tags

  criteria {
    query                   = <<-KQL
      requests
      | summarize failed = countif(success == false), total = count()
      | extend failure_rate = iff(total == 0, 0.0, 100.0 * failed / total)
    KQL
    time_aggregation_method = "Maximum"
    metric_measure_column   = "failure_rate"
    operator                = "GreaterThan"
    threshold               = 5

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.oncall.id]
  }
}

resource "azurerm_monitor_metric_alert" "dead_letters" {
  name                = "${var.name}-dead-letters"
  resource_group_name = var.resource_group_name
  scopes              = [var.service_bus_namespace_id]
  description         = "Sev 2: a message moved to the dead-letter queue."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT5M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.ServiceBus/namespaces"
    metric_name      = "DeadletteredMessages"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 0
  }

  action {
    action_group_id = azurerm_monitor_action_group.oncall.id
  }
}

resource "azurerm_monitor_metric_alert" "node_cpu" {
  name                = "${var.name}-node-cpu"
  resource_group_name = var.resource_group_name
  scopes              = [var.cluster_id]
  description         = "Sev 3: node CPU above 80% for 15 minutes."
  severity            = 3
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.ContainerService/managedClusters"
    metric_name      = "node_cpu_usage_percentage"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = azurerm_monitor_action_group.oncall.id
  }
}

resource "azurerm_monitor_alert_prometheus_rule_group" "pod_restarts" {
  name                = "${var.name}-pod-restarts"
  location            = var.location
  resource_group_name = var.resource_group_name
  cluster_name        = var.cluster_name
  scopes              = [azurerm_monitor_workspace.this.id, var.cluster_id]
  rule_group_enabled  = true
  interval            = "PT5M"
  tags                = var.tags

  rule {
    alert      = "AppPodRestarted"
    enabled    = true
    expression = "increase(kube_pod_container_status_restarts_total{namespace=\"${var.app_namespace}\"}[10m]) > 0"
    severity   = 2

    annotations = {
      description = "Sev 2: a pod in ${var.app_namespace} restarted in the last 10 minutes."
    }

    action {
      action_group_id = azurerm_monitor_action_group.oncall.id
    }

    alert_resolution {
      auto_resolved   = true
      time_to_resolve = "PT10M"
    }
  }
}

resource "random_uuid" "workbook" {}

resource "azurerm_application_insights_workbook" "evidence" {
  name                = random_uuid.workbook.result
  location            = var.location
  resource_group_name = var.resource_group_name
  display_name        = "${var.name} observability evidence"
  source_id           = lower(azurerm_log_analytics_workspace.this.id)
  category            = "workbook"
  tags                = var.tags

  data_json = jsonencode({
    version = "Notebook/1.0"
    items = concat(
      [
        {
          type = 1
          name = "intro"
          content = {
            json = "## ${var.name} observability evidence\nLogs (ST-068), monitoring (ST-069), APM (ST-070) and events (ST-071). Paste a correlation ID (the `X-Correlation-ID` response header) to follow one request."
          }
        },
        {
          type = 9
          name = "parameters"
          content = {
            version = "KqlParameterItem/1.0"
            parameters = [{
              id         = "0f6c4a52-6b1e-4a8f-9a57-0d1f2d1f5a01"
              version    = "KqlParameterItem/1.0"
              name       = "CorrelationId"
              label      = "Correlation ID"
              type       = 1
              isRequired = false
              value      = ""
            }]
          }
        },
      ],
      [for q in local.workbook_queries : {
        type = 3
        name = q.name
        content = {
          version       = "KqlItem/1.0"
          title         = q.title
          query         = q.query
          size          = 0
          queryType     = 0
          resourceType  = "microsoft.operationalinsights/workspaces"
          visualization = "table"
        }
      }]
    )
    fallbackResourceIds = [lower(azurerm_log_analytics_workspace.this.id)]
  })
}

locals {
  container_insights_streams = [
    "Microsoft-ContainerLogV2",
    "Microsoft-KubeEvents",
    "Microsoft-KubePodInventory",
    "Microsoft-KubeNodeInventory",
  ]

  workbook_queries = [
    {
      name  = "correlation"
      title = "One request across API, Service Bus and consumer"
      query = <<-KQL
        union AppRequests, AppDependencies, AppTraces, AppExceptions
        | where OperationId == "{CorrelationId}"
        | project TimeGenerated, Type, AppRoleName, Name, Message, DurationMs, Success
        | order by TimeGenerated asc
      KQL
    },
    {
      name  = "logs"
      title = "ST-068: warning and error logs from ${var.app_namespace}"
      query = <<-KQL
        ContainerLogV2
        | where PodNamespace == "${var.app_namespace}"
        | extend Level = tostring(LogMessage.LogLevel), CorrelationId = extract(@'"TraceId":"([0-9a-f]{32})"', 1, tostring(LogMessage))
        | where Level in ("Warning", "Error", "Critical")
        | project TimeGenerated, PodName, Level, Message = tostring(LogMessage.Message), CorrelationId
        | order by TimeGenerated desc
        | take 100
      KQL
    },
    {
      name  = "pods"
      title = "ST-069: pod status and restarts"
      query = <<-KQL
        KubePodInventory
        | where Namespace == "${var.app_namespace}"
        | summarize arg_max(TimeGenerated, PodStatus, ContainerRestartCount) by Name
        | order by Name asc
      KQL
    },
    {
      name  = "requests"
      title = "ST-070: requests, failures and latency"
      query = <<-KQL
        AppRequests
        | summarize Requests = count(), Failed = countif(Success == false), P95Ms = percentile(DurationMs, 95) by AppRoleName, Name
        | order by Requests desc
      KQL
    },
    {
      name  = "exceptions"
      title = "ST-070: exceptions"
      query = <<-KQL
        AppExceptions
        | project TimeGenerated, AppRoleName, OperationId, ExceptionType, OuterMessage
        | order by TimeGenerated desc
        | take 50
      KQL
    },
    {
      name  = "events"
      title = "ST-071: event consumer activity"
      query = <<-KQL
        AppTraces
        | where AppRoleName == "bandhan-qacoe-consumer"
        | project TimeGenerated, OperationId, SeverityLevel, Message
        | order by TimeGenerated desc
        | take 100
      KQL
    },
  ]
}
