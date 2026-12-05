# EventBridge Custom Bus
resource "aws_cloudwatch_event_bus" "this" {
  provider = aws.project
  count    = var.create_custom_bus ? 1 : 0
  name     = local.event_bus_name

  # Cifrado con CMK propia (extensión). Si kms_key_arn = "" (default), el
  # atributo se omite y EventBridge usa su cifrado por defecto — mismo
  # comportamiento que el módulo tenía antes de esta extensión. El módulo NO
  # crea la CMK, la recibe como variable (igual patrón que el resto del
  # catálogo: el módulo consume, no crea, las claves KMS).
  kms_key_identifier = var.kms_key_arn != "" ? var.kms_key_arn : null

  tags = merge(var.tags, {
    Name = local.event_bus_name
  })
}

# EventBridge Rules (Event-based)
resource "aws_cloudwatch_event_rule" "this" {
  provider = aws.project
  for_each = var.event_rules

  name           = local.event_rule_names[each.key]
  description    = each.value.description
  event_bus_name = var.create_custom_bus ? aws_cloudwatch_event_bus.this[0].name : "default"
  event_pattern  = jsonencode(each.value.event_pattern)
  state          = each.value.enabled ? "ENABLED" : "DISABLED"

  tags = merge(var.tags, {
    Name = local.event_rule_names[each.key]
  }, each.value.additional_tags)

  lifecycle {
    precondition {
      condition     = local.rule_names_unique
      error_message = "Los nombres de regla (name_override o generados) deben ser únicos entre event_rules y scheduled_rules."
    }
  }
}

# EventBridge Rules (Scheduled)
resource "aws_cloudwatch_event_rule" "scheduled" {
  provider = aws.project
  for_each = var.scheduled_rules

  name                = local.schedule_rule_names[each.key]
  description         = each.value.description
  event_bus_name      = var.create_custom_bus ? aws_cloudwatch_event_bus.this[0].name : "default"
  schedule_expression = each.value.schedule_expression
  state               = each.value.enabled ? "ENABLED" : "DISABLED"

  tags = merge(var.tags, {
    Name = local.schedule_rule_names[each.key]
  }, each.value.additional_tags)

  lifecycle {
    precondition {
      condition     = local.rule_names_unique
      error_message = "Los nombres de regla (name_override o generados) deben ser únicos entre event_rules y scheduled_rules."
    }
  }
}

# EventBridge Targets (Lambda Functions for Event-based rules)
resource "aws_cloudwatch_event_target" "lambda" {
  provider = aws.project
  for_each = local.event_rules_with_lambda

  rule           = aws_cloudwatch_event_rule.this[each.key].name
  event_bus_name = var.create_custom_bus ? aws_cloudwatch_event_bus.this[0].name : "default"
  target_id      = coalesce(each.value.target_id, "${each.key}-lambda-target")
  arn            = each.value.lambda_function_arn
  input          = each.value.input
  input_path     = each.value.input_path

  dynamic "input_transformer" {
    for_each = each.value.input_transformer != null ? [each.value.input_transformer] : []
    content {
      input_paths    = input_transformer.value.input_paths
      input_template = input_transformer.value.input_template
    }
  }

  dynamic "dead_letter_config" {
    for_each = var.create_dlq ? [1] : []
    content {
      arn = aws_sqs_queue.dlq[0].arn
    }
  }

  dynamic "retry_policy" {
    for_each = var.create_dlq ? [1] : []
    content {
      maximum_event_age_in_seconds = var.maximum_event_age_in_seconds
      maximum_retry_attempts       = var.maximum_retry_attempts
    }
  }

  depends_on = [aws_lambda_permission.allow_eventbridge]
}

# EventBridge Targets (SQS Queues for Event-based rules) — extensión
resource "aws_cloudwatch_event_target" "sqs" {
  provider = aws.project
  for_each = local.event_rules_with_sqs

  rule           = aws_cloudwatch_event_rule.this[each.key].name
  event_bus_name = var.create_custom_bus ? aws_cloudwatch_event_bus.this[0].name : "default"
  target_id      = coalesce(each.value.target_id, "${each.key}-sqs-target")
  arn            = each.value.sqs_target_arn
  input          = each.value.input
  input_path     = each.value.input_path

  dynamic "input_transformer" {
    for_each = each.value.input_transformer != null ? [each.value.input_transformer] : []
    content {
      input_paths    = input_transformer.value.input_paths
      input_template = input_transformer.value.input_template
    }
  }

  dynamic "dead_letter_config" {
    for_each = each.value.sqs_dead_letter_arn != "" ? [1] : []
    content {
      arn = each.value.sqs_dead_letter_arn
    }
  }

  dynamic "retry_policy" {
    for_each = each.value.sqs_dead_letter_arn != "" ? [1] : []
    content {
      maximum_event_age_in_seconds = each.value.sqs_maximum_event_age_seconds
      maximum_retry_attempts       = each.value.sqs_maximum_retry_attempts
    }
  }

  dynamic "sqs_target" {
    for_each = each.value.sqs_message_group_id != "" ? [1] : []
    content {
      message_group_id = each.value.sqs_message_group_id
    }
  }
}

# EventBridge Targets (Step Functions state machines for Event-based rules) — extensión v1.4.0
resource "aws_cloudwatch_event_target" "sfn" {
  provider = aws.project
  for_each = local.event_rules_with_sfn

  rule           = aws_cloudwatch_event_rule.this[each.key].name
  event_bus_name = var.create_custom_bus ? aws_cloudwatch_event_bus.this[0].name : "default"
  target_id      = coalesce(each.value.target_id, "${each.key}-sfn-target")
  arn            = each.value.sfn_target_arn
  role_arn       = each.value.sfn_role_arn
  input          = each.value.input
  input_path     = each.value.input_path

  dynamic "input_transformer" {
    for_each = each.value.input_transformer != null ? [each.value.input_transformer] : []
    content {
      input_paths    = input_transformer.value.input_paths
      input_template = input_transformer.value.input_template
    }
  }

  dynamic "dead_letter_config" {
    for_each = each.value.sfn_dead_letter_arn != "" ? [1] : []
    content {
      arn = each.value.sfn_dead_letter_arn
    }
  }

  retry_policy {
    maximum_event_age_in_seconds = each.value.sfn_maximum_event_age_seconds
    maximum_retry_attempts       = each.value.sfn_maximum_retry_attempts
  }
}

# EventBridge Targets (Lambda Functions for Scheduled rules)
resource "aws_cloudwatch_event_target" "lambda_scheduled" {
  provider = aws.project
  for_each = local.scheduled_rules_with_lambda

  rule           = aws_cloudwatch_event_rule.scheduled[each.key].name
  event_bus_name = var.create_custom_bus ? aws_cloudwatch_event_bus.this[0].name : "default"
  target_id      = coalesce(each.value.target_id, "${each.key}-lambda-scheduled-target")
  arn            = each.value.lambda_function_arn
  input          = each.value.input
  input_path     = each.value.input_path

  dynamic "input_transformer" {
    for_each = each.value.input_transformer != null ? [each.value.input_transformer] : []
    content {
      input_paths    = input_transformer.value.input_paths
      input_template = input_transformer.value.input_template
    }
  }

  dynamic "dead_letter_config" {
    for_each = var.create_dlq ? [1] : []
    content {
      arn = aws_sqs_queue.dlq[0].arn
    }
  }

  dynamic "retry_policy" {
    for_each = var.create_dlq ? [1] : []
    content {
      maximum_event_age_in_seconds = var.maximum_event_age_in_seconds
      maximum_retry_attempts       = var.maximum_retry_attempts
    }
  }

  depends_on = [aws_lambda_permission.allow_eventbridge_scheduled]
}

# EventBridge Targets (SQS Queues for Scheduled rules) — extensión
resource "aws_cloudwatch_event_target" "sqs_scheduled" {
  provider = aws.project
  for_each = local.scheduled_rules_with_sqs

  rule           = aws_cloudwatch_event_rule.scheduled[each.key].name
  event_bus_name = var.create_custom_bus ? aws_cloudwatch_event_bus.this[0].name : "default"
  target_id      = coalesce(each.value.target_id, "${each.key}-sqs-scheduled-target")
  arn            = each.value.sqs_target_arn
  input          = each.value.input
  input_path     = each.value.input_path

  dynamic "input_transformer" {
    for_each = each.value.input_transformer != null ? [each.value.input_transformer] : []
    content {
      input_paths    = input_transformer.value.input_paths
      input_template = input_transformer.value.input_template
    }
  }

  dynamic "dead_letter_config" {
    for_each = each.value.sqs_dead_letter_arn != "" ? [1] : []
    content {
      arn = each.value.sqs_dead_letter_arn
    }
  }

  dynamic "retry_policy" {
    for_each = each.value.sqs_dead_letter_arn != "" ? [1] : []
    content {
      maximum_event_age_in_seconds = each.value.sqs_maximum_event_age_seconds
      maximum_retry_attempts       = each.value.sqs_maximum_retry_attempts
    }
  }

  dynamic "sqs_target" {
    for_each = each.value.sqs_message_group_id != "" ? [1] : []
    content {
      message_group_id = each.value.sqs_message_group_id
    }
  }
}

# Lambda Permissions for EventBridge (Event-based rules)
resource "aws_lambda_permission" "allow_eventbridge" {
  provider = aws.project
  for_each = local.event_rules_with_lambda

  statement_id  = coalesce(each.value.lambda_permission_statement_id, "AllowExecutionFromEventBridge-${each.key}")
  action        = "lambda:InvokeFunction"
  function_name = each.value.lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.this[each.key].arn
}

# Lambda Permissions for EventBridge (Scheduled rules)
resource "aws_lambda_permission" "allow_eventbridge_scheduled" {
  provider = aws.project
  for_each = local.scheduled_rules_with_lambda

  statement_id  = coalesce(each.value.lambda_permission_statement_id, "AllowExecutionFromEventBridge-${each.key}")
  action        = "lambda:InvokeFunction"
  function_name = each.value.lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.scheduled[each.key].arn
}

# Dead Letter Queue (Optional) — usada por los targets Lambda (var.create_dlq).
# Los targets SQS declaran su propia DLQ por regla vía sqs_dead_letter_arn.
resource "aws_sqs_queue" "dlq" {
  provider = aws.project
  count    = var.create_dlq ? 1 : 0

  name                      = local.dlq_name
  message_retention_seconds = var.dlq_message_retention_seconds

  tags = merge(var.tags, {
    Name = local.dlq_name
  })
}

# Archive del bus custom (extensión) — historial para replay. Se cifra con la
# misma CMK del bus cuando kms_key_arn está definido.
resource "aws_cloudwatch_event_archive" "this" {
  provider = aws.project
  count    = var.archive_config != null ? 1 : 0

  name               = local.archive_name
  event_source_arn   = one(aws_cloudwatch_event_bus.this[*].arn)
  retention_days     = var.archive_config.retention_days
  description        = var.archive_config.description
  kms_key_identifier = var.kms_key_arn != "" ? var.kms_key_arn : null
  event_pattern      = var.archive_config.event_pattern != null ? jsonencode(var.archive_config.event_pattern) : null

  lifecycle {
    precondition {
      condition     = var.create_custom_bus
      error_message = "archive_config requiere create_custom_bus = true."
    }
    precondition {
      condition     = length(local.archive_name) <= 48
      error_message = "El nombre del archive (${local.archive_name}) excede el límite de 48 caracteres de AWS."
    }
  }
}

# Schema registry de EventBridge (extensión) — contratos de evento.
resource "aws_schemas_registry" "this" {
  provider = aws.project
  count    = var.schema_registry != null ? 1 : 0

  name        = local.schema_registry_name
  description = var.schema_registry.description

  tags = merge(var.tags, {
    Name = local.schema_registry_name
  })

  lifecycle {
    precondition {
      condition     = length(local.schema_registry_name) <= 64
      error_message = "El nombre del schema registry (${local.schema_registry_name}) excede el límite de 64 caracteres de AWS."
    }
  }
}
