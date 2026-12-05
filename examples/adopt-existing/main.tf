# Ejemplo: adoptar reglas EventBridge existentes sin recrearlas
#
# Las reglas ya existen en AWS (creadas con recursos sueltos). Con los overrides
# el módulo usa sus nombres, target_id y statement_id originales, y los bloques
# `moved` trasladan el estado: el plan no recrea la regla, el target ni el
# permiso de Lambda.
#
# Para que no se recree nada, el resto de atributos debe coincidir con el estado:
# `lambda_function_name` en el mismo formato (nombre o ARN; `function_name` del
# permiso es ForceNew), el ARN del target, `input`, el bus y la DLQ. El módulo
# agrega el tag `Name` y los `tags` a la regla (cambio in-place). El plan debe
# mostrar solo `has moved` y cambios in-place.

provider "aws" {
  alias  = "project"
  region = "us-east-1"
}

variable "sweeper_lambda_arn" {
  type = string
}

variable "sweeper_lambda_name" {
  type = string
}

module "eventbridge" {
  source = "../../"

  providers = {
    aws.project = aws.project
  }

  environment = "dev"
  client      = "acme"
  project     = "demo"

  scheduled_rules = {
    "sweeper-every-minute" = {
      description          = "Barrido cada minuto"
      schedule_expression  = "rate(1 minute)"
      target_type          = "lambda"
      lambda_function_arn  = var.sweeper_lambda_arn
      lambda_function_name = var.sweeper_lambda_name
      input                = jsonencode({ mode = "fast" })

      # Identificadores de los recursos existentes
      name_override                  = "acme-demo-dev-events-sweeper-fast"
      target_id                      = "sweeper-fast-target"
      lambda_permission_statement_id = "AllowInvokeFromEventBridge-sweeper-fast"
    }
  }
}

# Recursos sueltos originales -> módulo (se eliminan del código los recursos
# aws_cloudwatch_event_rule / aws_cloudwatch_event_target / aws_lambda_permission).
moved {
  from = aws_cloudwatch_event_rule.sweeper_fast
  to   = module.eventbridge.aws_cloudwatch_event_rule.scheduled["sweeper-every-minute"]
}

moved {
  from = aws_cloudwatch_event_target.sweeper_fast
  to   = module.eventbridge.aws_cloudwatch_event_target.lambda_scheduled["sweeper-every-minute"]
}

moved {
  from = aws_lambda_permission.sweeper_fast
  to   = module.eventbridge.aws_lambda_permission.allow_eventbridge_scheduled["sweeper-every-minute"]
}
