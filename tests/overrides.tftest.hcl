# Overrides opcionales de v1.5.0: name_override, target_id y
# lambda_permission_statement_id, para adoptar reglas existentes sin recrearlas.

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
}

# Caso real: dos reglas programadas y una por patrón de evento, todas con
# target Lambda, adoptadas con nombres/ids originales.
run "all_three_overrides_are_applied" {
  command = apply

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "on-state-change" = {
        description          = "Lambda target"
        event_pattern        = { source = ["aws.states"] }
        target_type          = "lambda"
        lambda_function_arn  = "arn:aws:lambda:us-east-1:123456789012:function:handler"
        lambda_function_name = "handler"

        name_override                  = "legacy-events-on-state-change"
        target_id                      = "legacy-state-change-target"
        lambda_permission_statement_id = "AllowInvokeFromEventBridge-state-change"
      }
    }
    scheduled_rules = {
      "every-minute" = {
        description          = "Cada minuto"
        schedule_expression  = "rate(1 minute)"
        target_type          = "lambda"
        lambda_function_arn  = "arn:aws:lambda:us-east-1:123456789012:function:sweeper"
        lambda_function_name = "sweeper"
        input                = "{\"mode\":\"fast\"}"

        name_override                  = "legacy-events-every-minute"
        target_id                      = "legacy-every-minute-target"
        lambda_permission_statement_id = "AllowInvokeFromEventBridge-every-minute"
      }
      "every-10-minutes" = {
        description          = "Cada 10 minutos"
        schedule_expression  = "rate(10 minutes)"
        target_type          = "lambda"
        lambda_function_arn  = "arn:aws:lambda:us-east-1:123456789012:function:sweeper"
        lambda_function_name = "sweeper"
        input                = "{\"mode\":\"slow\"}"
      }
    }
  }

  # Regla de eventos: nombre, tag Name, target_id, statement_id y source_arn
  assert {
    condition     = aws_cloudwatch_event_rule.this["on-state-change"].name == "legacy-events-on-state-change"
    error_message = "name_override no se aplicó a la regla de eventos."
  }
  assert {
    condition     = aws_cloudwatch_event_rule.this["on-state-change"].tags["Name"] == "legacy-events-on-state-change"
    error_message = "El tag Name no sigue a name_override (eventos)."
  }
  assert {
    condition     = aws_cloudwatch_event_target.lambda["on-state-change"].target_id == "legacy-state-change-target"
    error_message = "target_id no se aplicó al target lambda (eventos)."
  }
  assert {
    condition     = aws_cloudwatch_event_target.lambda["on-state-change"].rule == "legacy-events-on-state-change"
    error_message = "El target debe apuntar a la regla con el nombre sobrescrito."
  }
  assert {
    condition     = aws_lambda_permission.allow_eventbridge["on-state-change"].statement_id == "AllowInvokeFromEventBridge-state-change"
    error_message = "lambda_permission_statement_id no se aplicó (eventos)."
  }
  assert {
    condition     = aws_lambda_permission.allow_eventbridge["on-state-change"].source_arn == aws_cloudwatch_event_rule.this["on-state-change"].arn
    error_message = "source_arn (eventos) no apunta a la regla sobrescrita."
  }
  assert {
    condition     = aws_lambda_permission.allow_eventbridge["on-state-change"].source_arn == "arn:aws:events:us-east-1:123456789012:rule/event-rule"
    error_message = "source_arn (eventos) apunta a otra regla."
  }

  # Regla programada con overrides
  assert {
    condition     = aws_cloudwatch_event_rule.scheduled["every-minute"].name == "legacy-events-every-minute"
    error_message = "name_override no se aplicó a la regla programada."
  }
  assert {
    condition     = aws_cloudwatch_event_rule.scheduled["every-minute"].tags["Name"] == "legacy-events-every-minute"
    error_message = "El tag Name no sigue a name_override (programada)."
  }
  assert {
    condition     = aws_cloudwatch_event_target.lambda_scheduled["every-minute"].target_id == "legacy-every-minute-target"
    error_message = "target_id no se aplicó al target lambda (programada)."
  }
  assert {
    condition     = aws_cloudwatch_event_target.lambda_scheduled["every-minute"].rule == "legacy-events-every-minute"
    error_message = "El target programado debe apuntar a la regla con el nombre sobrescrito."
  }
  assert {
    condition     = aws_lambda_permission.allow_eventbridge_scheduled["every-minute"].statement_id == "AllowInvokeFromEventBridge-every-minute"
    error_message = "lambda_permission_statement_id no se aplicó (programada)."
  }
  assert {
    condition     = aws_lambda_permission.allow_eventbridge_scheduled["every-minute"].source_arn == "arn:aws:events:us-east-1:123456789012:rule/scheduled-rule"
    error_message = "source_arn (programada) no apunta a la regla sobrescrita."
  }

  # Regla sin overrides en la misma configuración: conserva los defaults
  assert {
    condition     = aws_cloudwatch_event_rule.scheduled["every-10-minutes"].name == "acme-demo-dev-sch-rule-every-10-minutes"
    error_message = "Una regla sin overrides debe conservar el nombre por defecto."
  }
  assert {
    condition     = aws_cloudwatch_event_target.lambda_scheduled["every-10-minutes"].target_id == "every-10-minutes-lambda-scheduled-target"
    error_message = "Una regla sin overrides debe conservar el target_id por defecto."
  }
  assert {
    condition     = aws_lambda_permission.allow_eventbridge_scheduled["every-10-minutes"].statement_id == "AllowExecutionFromEventBridge-every-10-minutes"
    error_message = "Una regla sin overrides debe conservar el statement_id por defecto."
  }

  # Las claves de for_each no cambian con los overrides
  assert {
    condition     = tolist(sort(keys(aws_cloudwatch_event_rule.scheduled))) == tolist(["every-10-minutes", "every-minute"])
    error_message = "Los overrides no deben cambiar las claves de for_each."
  }
}

# target_id para los demás tipos de target (sqs y sfn en eventos, sqs en programadas)
run "target_id_override_for_sqs_and_sfn" {
  command = apply

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "to-queue" = {
        description    = "SQS target"
        event_pattern  = { source = ["app.orders"] }
        target_type    = "sqs"
        sqs_target_arn = "arn:aws:sqs:us-east-1:123456789012:orders"
        name_override  = "legacy-orders"
        target_id      = "legacy-orders-target"
      }
      "to-machine" = {
        description    = "Step Functions target"
        event_pattern  = { source = ["aws.s3"] }
        target_type    = "sfn"
        sfn_target_arn = "arn:aws:states:us-east-1:123456789012:stateMachine:flow"
        sfn_role_arn   = "arn:aws:iam::123456789012:role/events-sfn"
        target_id      = "legacy-flow-target"
      }
    }
    scheduled_rules = {
      "to-queue-sch" = {
        description         = "SQS scheduled"
        schedule_expression = "rate(10 minutes)"
        target_type         = "sqs"
        sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:ticks"
        target_id           = "legacy-ticks-target"
      }
    }
  }

  assert {
    condition     = aws_cloudwatch_event_rule.this["to-queue"].name == "legacy-orders"
    error_message = "name_override no se aplicó (sqs)."
  }
  assert {
    condition     = aws_cloudwatch_event_target.sqs["to-queue"].target_id == "legacy-orders-target"
    error_message = "target_id no se aplicó (sqs, eventos)."
  }
  assert {
    condition     = aws_cloudwatch_event_target.sfn["to-machine"].target_id == "legacy-flow-target"
    error_message = "target_id no se aplicó (sfn)."
  }
  assert {
    condition     = aws_cloudwatch_event_rule.this["to-machine"].name == "acme-demo-dev-rule-to-machine"
    error_message = "Sin name_override el nombre debe ser el de por defecto (sfn)."
  }
  assert {
    condition     = aws_cloudwatch_event_target.sqs_scheduled["to-queue-sch"].target_id == "legacy-ticks-target"
    error_message = "target_id no se aplicó (sqs, programada)."
  }
}

# Validaciones de formato (solo aplican cuando el override está definido)
run "statement_id_with_invalid_characters_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "bad" = {
        description                    = "x"
        event_pattern                  = { source = ["a"] }
        target_type                    = "lambda"
        lambda_function_arn            = "arn:aws:lambda:us-east-1:123456789012:function:f"
        lambda_function_name           = "f"
        lambda_permission_statement_id = "not valid!"
      }
    }
  }

  expect_failures = [var.event_rules]
}

run "statement_id_longer_than_100_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    scheduled_rules = {
      "bad" = {
        description                    = "x"
        schedule_expression            = "rate(1 minute)"
        target_type                    = "lambda"
        lambda_function_arn            = "arn:aws:lambda:us-east-1:123456789012:function:f"
        lambda_function_name           = "f"
        lambda_permission_statement_id = join("", [for i in range(101) : "a"])
      }
    }
  }

  expect_failures = [var.scheduled_rules]
}

run "name_override_with_invalid_characters_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    scheduled_rules = {
      "bad" = {
        description         = "x"
        schedule_expression = "rate(1 minute)"
        target_type         = "sqs"
        sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:q"
        name_override       = "has spaces"
      }
    }
  }

  expect_failures = [var.scheduled_rules]
}

run "target_id_longer_than_64_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "bad" = {
        description    = "x"
        event_pattern  = { source = ["a"] }
        target_type    = "sqs"
        sqs_target_arn = "arn:aws:sqs:us-east-1:123456789012:q"
        target_id      = join("", [for i in range(65) : "a"])
      }
    }
  }

  expect_failures = [var.event_rules]
}

run "event_name_override_with_invalid_characters_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "bad" = {
        description    = "x"
        event_pattern  = { source = ["a"] }
        target_type    = "sqs"
        sqs_target_arn = "arn:aws:sqs:us-east-1:123456789012:q"
        name_override  = "has spaces"
      }
    }
  }

  expect_failures = [var.event_rules]
}

run "scheduled_target_id_with_invalid_characters_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    scheduled_rules = {
      "bad" = {
        description         = "x"
        schedule_expression = "rate(1 minute)"
        target_type         = "sqs"
        sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:q"
        target_id           = "has spaces"
      }
    }
  }

  expect_failures = [var.scheduled_rules]
}

run "event_target_id_with_space_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "bad" = {
        description    = "x"
        event_pattern  = { source = ["a"] }
        target_type    = "sqs"
        sqs_target_arn = "arn:aws:sqs:us-east-1:123456789012:q"
        target_id      = "bad id"
      }
    }
  }

  expect_failures = [var.event_rules]
}

run "event_statement_id_with_dot_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "bad" = {
        description                    = "x"
        event_pattern                  = { source = ["a"] }
        target_type                    = "lambda"
        lambda_function_arn            = "arn:aws:lambda:us-east-1:123456789012:function:f"
        lambda_function_name           = "f"
        lambda_permission_statement_id = "not.valid"
      }
    }
  }

  expect_failures = [var.event_rules]
}

run "scheduled_statement_id_with_dot_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    scheduled_rules = {
      "bad" = {
        description                    = "x"
        schedule_expression            = "rate(1 minute)"
        target_type                    = "lambda"
        lambda_function_arn            = "arn:aws:lambda:us-east-1:123456789012:function:f"
        lambda_function_name           = "f"
        lambda_permission_statement_id = "not.valid"
      }
    }
  }

  expect_failures = [var.scheduled_rules]
}

run "event_statement_id_longer_than_100_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "bad" = {
        description                    = "x"
        event_pattern                  = { source = ["a"] }
        target_type                    = "lambda"
        lambda_function_arn            = "arn:aws:lambda:us-east-1:123456789012:function:f"
        lambda_function_name           = "f"
        lambda_permission_statement_id = join("", [for i in range(101) : "a"])
      }
    }
  }

  expect_failures = [var.event_rules]
}

run "scheduled_name_override_longer_than_64_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    scheduled_rules = {
      "bad" = {
        description         = "x"
        schedule_expression = "rate(1 minute)"
        target_type         = "sqs"
        sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:q"
        name_override       = join("", [for i in range(65) : "a"])
      }
    }
  }

  expect_failures = [var.scheduled_rules]
}

run "scheduled_target_id_longer_than_64_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    scheduled_rules = {
      "bad" = {
        description         = "x"
        schedule_expression = "rate(1 minute)"
        target_type         = "sqs"
        sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:q"
        target_id           = join("", [for i in range(65) : "a"])
      }
    }
  }

  expect_failures = [var.scheduled_rules]
}

run "event_name_override_longer_than_64_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "bad" = {
        description    = "x"
        event_pattern  = { source = ["a"] }
        target_type    = "sqs"
        sqs_target_arn = "arn:aws:sqs:us-east-1:123456789012:q"
        name_override  = join("", [for i in range(65) : "a"])
      }
    }
  }

  expect_failures = [var.event_rules]
}

run "event_statement_id_with_sqs_target_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "bad" = {
        description                    = "x"
        event_pattern                  = { source = ["a"] }
        target_type                    = "sqs"
        sqs_target_arn                 = "arn:aws:sqs:us-east-1:123456789012:q"
        lambda_permission_statement_id = "Allow-x"
      }
    }
  }

  expect_failures = [var.event_rules]
}

run "scheduled_statement_id_with_sqs_target_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    scheduled_rules = {
      "bad" = {
        description                    = "x"
        schedule_expression            = "rate(1 minute)"
        target_type                    = "sqs"
        sqs_target_arn                 = "arn:aws:sqs:us-east-1:123456789012:q"
        lambda_permission_statement_id = "Allow-x"
      }
    }
  }

  expect_failures = [var.scheduled_rules]
}

# Bordes válidos: 64 caracteres en name_override/target_id y 100 en statement_id
run "boundary_lengths_are_accepted" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "ok" = {
        description                    = "x"
        event_pattern                  = { source = ["a"] }
        target_type                    = "lambda"
        lambda_function_arn            = "arn:aws:lambda:us-east-1:123456789012:function:f"
        lambda_function_name           = "f"
        name_override                  = join("", [for i in range(64) : "a"])
        target_id                      = join("", [for i in range(64) : "b"])
        lambda_permission_statement_id = join("", [for i in range(100) : "c"])
      }
    }
    scheduled_rules = {
      "ok" = {
        description                    = "x"
        schedule_expression            = "rate(1 minute)"
        target_type                    = "lambda"
        lambda_function_arn            = "arn:aws:lambda:us-east-1:123456789012:function:f"
        lambda_function_name           = "f"
        name_override                  = join("", [for i in range(64) : "d"])
        target_id                      = join("", [for i in range(64) : "e"])
        lambda_permission_statement_id = join("", [for i in range(100) : "f"])
      }
    }
  }

  assert {
    condition     = length(aws_cloudwatch_event_rule.this["ok"].name) == 64 && length(aws_cloudwatch_event_rule.scheduled["ok"].name) == 64
    error_message = "Un name_override de 64 caracteres debe aceptarse."
  }
}

# Unicidad de nombres de regla (eventos y programadas comparten el bus)
run "same_name_override_in_event_and_scheduled_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    event_rules = {
      "a" = {
        description    = "x"
        event_pattern  = { source = ["a"] }
        target_type    = "sqs"
        sqs_target_arn = "arn:aws:sqs:us-east-1:123456789012:q"
        name_override  = "shared-name"
      }
    }
    scheduled_rules = {
      "b" = {
        description         = "x"
        schedule_expression = "rate(1 minute)"
        target_type         = "sqs"
        sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:q"
        name_override       = "shared-name"
      }
    }
  }

  expect_failures = [aws_cloudwatch_event_rule.this, aws_cloudwatch_event_rule.scheduled]
}

run "name_override_equal_to_generated_name_of_another_rule_is_rejected" {
  command = plan

  providers = {
    aws.project = aws.project
  }

  variables {
    scheduled_rules = {
      "a" = {
        description         = "x"
        schedule_expression = "rate(1 minute)"
        target_type         = "sqs"
        sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:q"
      }
      "b" = {
        description         = "x"
        schedule_expression = "rate(1 minute)"
        target_type         = "sqs"
        sqs_target_arn      = "arn:aws:sqs:us-east-1:123456789012:q"
        name_override       = "acme-demo-dev-sch-rule-a"
      }
    }
  }

  expect_failures = [aws_cloudwatch_event_rule.scheduled]
}
