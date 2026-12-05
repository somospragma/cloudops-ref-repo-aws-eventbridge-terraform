locals {
  # Generar nombres de recursos siguiendo la convención de nomenclatura estándar
  event_bus_name = "${var.client}-${var.project}-${var.environment}-event-bus"

  # name_override (opcional por regla, v1.5.0): nombre físico exacto de la regla.
  # null (default) = nombre generado, idéntico al de versiones anteriores.
  event_rule_names = {
    for k, v in var.event_rules : k => coalesce(v.name_override, "${var.client}-${var.project}-${var.environment}-rule-${k}")
  }

  schedule_rule_names = {
    for k, v in var.scheduled_rules : k => coalesce(v.name_override, "${var.client}-${var.project}-${var.environment}-sch-rule-${k}")
  }

  # Los nombres de regla (eventos y programadas) comparten el bus: deben ser
  # únicos entre ambos mapas. Los nombres generados nunca colisionan entre sí
  # (prefijos "rule-" y "sch-rule-"), así que solo puede fallar con name_override.
  rule_names_unique = length(distinct(concat(values(local.event_rule_names), values(local.schedule_rule_names)))) == length(local.event_rule_names) + length(local.schedule_rule_names)

  dlq_name = "${var.client}-${var.project}-${var.environment}-event-bus-dlq"

  # Archive y schema registry (extensión). Límites de AWS: archive 48
  # caracteres, registry 64.
  archive_name         = "${var.client}-${var.project}-${var.environment}-event-bus-archive"
  schema_registry_name = "${var.client}-${var.project}-${var.environment}-schema-registry"

  # --- Extensión target SQS -------------------------------------------------
  # Filtra las reglas (event-based y scheduled) que declaran target Lambda vs
  # target SQS, para crear los recursos condicionalmente sin romper el
  # comportamiento original del módulo (que asumía siempre Lambda).
  #
  # Filtra por target_type (string estático) y NO por lambda_function_arn/
  # sqs_target_arn != "" — esos ARNs suelen venir de otro módulo en la misma
  # composición (ej. module.sqs.queue_arns[...]) y son "known after apply"
  # en el primer plan; un for_each cuyas keys dependen de un filtro sobre un
  # valor así rompe con "Invalid for_each argument". target_type sí se
  # conoce en tiempo de plan porque el usuario lo declara como literal.
  event_rules_with_lambda = {
    for k, v in var.event_rules : k => v if v.target_type == "lambda"
  }
  event_rules_with_sqs = {
    for k, v in var.event_rules : k => v if v.target_type == "sqs"
  }
  event_rules_with_sfn = {
    for k, v in var.event_rules : k => v if v.target_type == "sfn"
  }

  scheduled_rules_with_lambda = {
    for k, v in var.scheduled_rules : k => v if v.target_type == "lambda"
  }
  scheduled_rules_with_sqs = {
    for k, v in var.scheduled_rules : k => v if v.target_type == "sqs"
  }
}
