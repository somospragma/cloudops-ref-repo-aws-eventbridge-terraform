# Retrocompatibilidad: configuración que NO usa los overrides de v1.5.0.
# Los valores esperados son literales calculados a partir del código de v1.4.0
# (locals.tf y main.tf): el mismo archivo debe pasar contra upstream/main y
# contra esta rama.

mock_provider "aws" {
  alias = "project"

  mock_resource "aws_cloudwatch_event_rule" {
    defaults = {
      arn = "arn:aws:events:us-east-1:123456789012:rule/mock"
    }
  }
}

# ARN distinto por regla para poder verificar a qué regla apunta cada permiso.
override_resource {
  target = aws_cloudwatch_event_rule.this["on-state-change"]
  values = {
    arn = "arn:aws:events:us-east-1:123456789012:rule/event-rule"
  }
}

override_resource {
  target = aws_cloudwatch_event_rule.scheduled["every-minute"]
  values = {
    arn = "arn:aws:events:us-east-1:123456789012:rule/scheduled-rule"
  }
}

variables {
  environment = "dev"
  client      = "acme"
  project     = "demo"

  event_rules = {
    "on-state-change" = {
      description          = "Lambda target"
      event_pattern        = { source = ["aws.states"] }
      target_type          = "lambda"
      lambda_function_arn  = "arn:aws:lambda:us-east-1:123456789012:function:handler"
      lambda_function_name = "handler"
    }
    "to-queue" = {
      description    = "SQS target"
      event_pattern  = { source = ["app.orders"] }
      target_type    = "sqs"
      sqs_target_arn = "arn:aws:sqs:us-east-1:123456789012:orders"
    }
    "to-machine" = {
      description    = "Step Functions target"
      event_pattern  = { source = ["aws.s3"] }
      target_type    = "sfn"
      sfn_target_arn = "arn:aws:states:us-east-1:123456789012:stateMachine:flow"
      sfn_role_arn   = "arn:aws:iam::123456789012:role/events-sfn"
    }
  }

  scheduled_rules = {
    "every-minute" = {
      description          = "Lambda scheduled"
      schedule_expression  = "rate(1 minute)"
      target_type          = "lambda"
      lambda_function_arn  = "arn:aws:lambda:us-east-1:123456789012:function:sweeper"
      lambda_function_name = "sweeper"
      input                = "{\"mode\":\"fast\"}"
    }
    "to-queue-sch" = {
      description         = "SQS scheduled"
      schedule_expression = "rate(10 minutes)"
      target_type         = "sqs"
      sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:ticks"
    }
  }
}

run "default_names_and_identifiers_are_unchanged" {
  command = apply

  providers = {
    aws.project = aws.project
  }

  # Claves de for_each
  assert {
    condition     = tolist(sort(keys(aws_cloudwatch_event_rule.this))) == tolist(["on-state-change", "to-machine", "to-queue"])
    error_message = "Las claves de aws_cloudwatch_event_rule.this cambiaron."
  }
  assert {
    condition     = tolist(sort(keys(aws_cloudwatch_event_rule.scheduled))) == tolist(["every-minute", "to-queue-sch"])
    error_message = "Las claves de aws_cloudwatch_event_rule.scheduled cambiaron."
  }

  # Nombres de reglas
  assert {
    condition     = aws_cloudwatch_event_rule.this["on-state-change"].name == "acme-demo-dev-rule-on-state-change"
    error_message = "Nombre de regla de eventos (lambda) distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_rule.this["to-queue"].name == "acme-demo-dev-rule-to-queue"
    error_message = "Nombre de regla de eventos (sqs) distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_rule.this["to-machine"].name == "acme-demo-dev-rule-to-machine"
    error_message = "Nombre de regla de eventos (sfn) distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_rule.scheduled["every-minute"].name == "acme-demo-dev-sch-rule-every-minute"
    error_message = "Nombre de regla programada (lambda) distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_rule.scheduled["to-queue-sch"].name == "acme-demo-dev-sch-rule-to-queue-sch"
    error_message = "Nombre de regla programada (sqs) distinto al de v1.4.0."
  }

  # Tag Name
  assert {
    condition     = aws_cloudwatch_event_rule.this["on-state-change"].tags["Name"] == "acme-demo-dev-rule-on-state-change"
    error_message = "Tag Name de regla de eventos distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_rule.scheduled["every-minute"].tags["Name"] == "acme-demo-dev-sch-rule-every-minute"
    error_message = "Tag Name de regla programada distinto al de v1.4.0."
  }

  # target_id
  assert {
    condition     = aws_cloudwatch_event_target.lambda["on-state-change"].target_id == "on-state-change-lambda-target"
    error_message = "target_id lambda (eventos) distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_target.sqs["to-queue"].target_id == "to-queue-sqs-target"
    error_message = "target_id sqs (eventos) distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_target.sfn["to-machine"].target_id == "to-machine-sfn-target"
    error_message = "target_id sfn distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_target.lambda_scheduled["every-minute"].target_id == "every-minute-lambda-scheduled-target"
    error_message = "target_id lambda (programada) distinto al de v1.4.0."
  }
  assert {
    condition     = aws_cloudwatch_event_target.sqs_scheduled["to-queue-sch"].target_id == "to-queue-sch-sqs-scheduled-target"
    error_message = "target_id sqs (programada) distinto al de v1.4.0."
  }

  # statement_id del permiso de Lambda
  assert {
    condition     = aws_lambda_permission.allow_eventbridge["on-state-change"].statement_id == "AllowExecutionFromEventBridge-on-state-change"
    error_message = "statement_id (eventos) distinto al de v1.4.0."
  }
  assert {
    condition     = aws_lambda_permission.allow_eventbridge_scheduled["every-minute"].statement_id == "AllowExecutionFromEventBridge-every-minute"
    error_message = "statement_id (programada) distinto al de v1.4.0."
  }

  # source_arn apunta a la regla
  assert {
    condition     = aws_lambda_permission.allow_eventbridge["on-state-change"].source_arn == "arn:aws:events:us-east-1:123456789012:rule/event-rule"
    error_message = "source_arn (eventos) no apunta a la regla."
  }
  assert {
    condition     = aws_lambda_permission.allow_eventbridge_scheduled["every-minute"].source_arn == "arn:aws:events:us-east-1:123456789012:rule/scheduled-rule"
    error_message = "source_arn (programada) no apunta a la regla."
  }

  # Recursos no creados por defecto
  assert {
    condition     = length(aws_cloudwatch_event_bus.this) == 0 && length(aws_sqs_queue.dlq) == 0
    error_message = "El módulo no debe crear bus ni DLQ por defecto."
  }
}
