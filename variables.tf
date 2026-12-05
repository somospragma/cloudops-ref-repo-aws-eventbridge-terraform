variable "environment" {
  description = "Entorno de despliegue (dev, qa, staging, pdn, prod, poc)"
  type        = string

  validation {
    condition     = contains(["dev", "qa", "staging", "pdn", "prod", "poc"], var.environment)
    error_message = "El entorno debe ser uno de: dev, qa, staging, pdn, prod, poc."
  }
}

variable "client" {
  description = "Nombre del cliente"
  type        = string

  validation {
    condition     = length(var.client) > 0
    error_message = "El nombre del cliente no puede estar vacío."
  }
}

variable "project" {
  description = "Nombre del proyecto"
  type        = string

  validation {
    condition     = length(var.project) > 0
    error_message = "El nombre del proyecto no puede estar vacío."
  }
}

variable "create_custom_bus" {
  description = "Whether to create a custom EventBridge bus or use the default bus"
  type        = bool
  default     = false
}

# Cifrado en reposo del bus custom con CMK propia. Solo tiene efecto cuando
# create_custom_bus = true. Vacío ("") = cifrado por defecto de EventBridge
# (clave gestionada por AWS), consistente con el comportamiento original del
# módulo antes de esta extensión.
variable "kms_key_arn" {
  description = "ARN de la CMK que cifra el bus custom. Vacío = cifrado por defecto de EventBridge (no aplica si create_custom_bus = false)."
  type        = string
  default     = ""

  validation {
    condition     = var.kms_key_arn == "" || startswith(var.kms_key_arn, "arn:aws:kms:")
    error_message = "kms_key_arn debe ser el ARN de una CMK (arn:aws:kms:...) o una cadena vacía."
  }
}

variable "event_rules" {
  description = "Map of EventBridge event-based rules configuration"
  type = map(object({
    description   = string
    event_pattern = any

    # target_type es un string ESTÁTICO ("lambda" | "sqs") declarado por el
    # usuario — a diferencia de filtrar por lambda_function_arn/sqs_target_arn
    # != "", este campo se conoce en tiempo de plan aunque el ARN del target
    # (típicamente el output de otro módulo, ej. module.sqs.queue_arns[...])
    # solo se conozca tras el apply. Filtrar el for_each interno del módulo
    # por un valor dinámico (el ARN) rompe "terraform plan" con
    # "Invalid for_each argument: ... will be known only after apply" en
    # cualquier composición real donde el target se cree en el mismo plan.
    target_type = string

    # Target Lambda (comportamiento original del módulo). Requerido cuando
    # target_type = "lambda".
    lambda_function_arn  = optional(string, "")
    lambda_function_name = optional(string, "")

    # Target SQS (extensión). Requerido cuando target_type = "sqs".
    sqs_target_arn = optional(string, "")

    # dead_letter_config y retry_policy del target SQS. Solo tienen efecto
    # cuando target_type = "sqs" — el target Lambda sigue usando
    # exclusivamente var.create_dlq (comportamiento original).
    sqs_dead_letter_arn           = optional(string, "")
    sqs_maximum_event_age_seconds = optional(number, 3600)
    sqs_maximum_retry_attempts    = optional(number, 5)
    sqs_message_group_id          = optional(string, "") # solo para colas FIFO

    # Target Step Functions (extensión v1.4.0). Requerido cuando
    # target_type = "sfn". EventBridge inicia una ejecución de la state machine
    # asumiendo sfn_role_arn (rol con states:StartExecution, creado en el Root;
    # el módulo no crea roles IAM, PC-IAC-023). La retry policy se aplica
    # siempre; dead_letter_config solo si sfn_dead_letter_arn != "".
    sfn_target_arn                = optional(string, "")
    sfn_role_arn                  = optional(string, "")
    sfn_dead_letter_arn           = optional(string, "")
    sfn_maximum_event_age_seconds = optional(number, 3600)
    sfn_maximum_retry_attempts    = optional(number, 5)

    enabled    = optional(bool, true)
    input      = optional(string)
    input_path = optional(string)
    input_transformer = optional(object({
      input_paths    = optional(map(string))
      input_template = string
    }))
    additional_tags = optional(map(string), {})

    # Overrides opcionales (v1.5.0) para adoptar reglas EventBridge existentes
    # (p. ej. con bloques `moved`) sin recrearlas. Todos null por defecto = el
    # módulo genera los mismos nombres/identificadores que en versiones
    # anteriores.
    #   name_override: nombre físico exacto de la regla (y de su tag Name).
    #   target_id: target_id del target, para cualquier target_type.
    #   lambda_permission_statement_id: statement_id del aws_lambda_permission
    #     (solo target_type = "lambda").
    name_override                  = optional(string)
    target_id                      = optional(string)
    lambda_permission_statement_id = optional(string)
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.event_rules : contains(["lambda", "sqs", "sfn"], v.target_type)
    ])
    error_message = "target_type debe ser 'lambda', 'sqs' o 'sfn'."
  }

  validation {
    condition = alltrue([
      for k, v in var.event_rules :
      (v.target_type == "lambda" && v.lambda_function_arn != "") ||
      (v.target_type == "sqs" && v.sqs_target_arn != "") ||
      (v.target_type == "sfn" && v.sfn_target_arn != "" && v.sfn_role_arn != "")
    ])
    error_message = "Cada event_rule debe declarar lambda_function_arn (target_type = \"lambda\"), sqs_target_arn (target_type = \"sqs\") o sfn_target_arn y sfn_role_arn (target_type = \"sfn\")."
  }

  validation {
    condition = alltrue([
      for k, v in var.event_rules :
      v.target_type != "sfn" || (
        v.sfn_maximum_event_age_seconds >= 60 && v.sfn_maximum_event_age_seconds <= 86400 &&
        v.sfn_maximum_retry_attempts >= 0 && v.sfn_maximum_retry_attempts <= 185
      )
    ])
    error_message = "sfn_maximum_event_age_seconds debe estar entre 60 y 86400, y sfn_maximum_retry_attempts entre 0 y 185 (límites de EventBridge)."
  }

  validation {
    condition = alltrue([
      for k, v in var.event_rules :
      v.name_override == null ? true : can(regex("^[A-Za-z0-9._-]{1,64}$", v.name_override))
    ])
    error_message = "name_override debe tener entre 1 y 64 caracteres: letras, números, '.', '-' o '_'."
  }

  validation {
    condition = alltrue([
      for k, v in var.event_rules :
      v.target_id == null ? true : can(regex("^[A-Za-z0-9._-]{1,64}$", v.target_id))
    ])
    error_message = "target_id debe tener entre 1 y 64 caracteres: letras, números, '.', '-' o '_'."
  }

  validation {
    condition = alltrue([
      for k, v in var.event_rules :
      v.lambda_permission_statement_id == null ? true : can(regex("^[A-Za-z0-9_-]{1,100}$", v.lambda_permission_statement_id))
    ])
    error_message = "lambda_permission_statement_id debe tener entre 1 y 100 caracteres: letras, números, '-' o '_' (formato que acepta Lambda)."
  }

  validation {
    condition = alltrue([
      for k, v in var.event_rules :
      v.lambda_permission_statement_id == null ? true : v.target_type == "lambda"
    ])
    error_message = "lambda_permission_statement_id solo aplica a target_type = \"lambda\"."
  }
}

variable "scheduled_rules" {
  description = "Map of scheduled EventBridge rules configuration"
  type = map(object({
    description         = string
    schedule_expression = string

    # Ver la nota de target_type en event_rules — mismo motivo (evitar
    # for_each dinámico sobre valores "known after apply").
    target_type = string

    lambda_function_arn  = optional(string, "")
    lambda_function_name = optional(string, "")

    sqs_target_arn = optional(string, "")

    sqs_dead_letter_arn           = optional(string, "")
    sqs_maximum_event_age_seconds = optional(number, 3600)
    sqs_maximum_retry_attempts    = optional(number, 5)
    sqs_message_group_id          = optional(string, "")

    enabled    = optional(bool, true)
    input      = optional(string)
    input_path = optional(string)
    input_transformer = optional(object({
      input_paths    = optional(map(string))
      input_template = string
    }))
    additional_tags = optional(map(string), {})

    # Overrides opcionales (v1.5.0) para adoptar reglas EventBridge existentes
    # (p. ej. con bloques `moved`) sin recrearlas. Todos null por defecto = el
    # módulo genera los mismos nombres/identificadores que en versiones
    # anteriores.
    #   name_override: nombre físico exacto de la regla (y de su tag Name).
    #   target_id: target_id del target, para cualquier target_type.
    #   lambda_permission_statement_id: statement_id del aws_lambda_permission
    #     (solo target_type = "lambda").
    name_override                  = optional(string)
    target_id                      = optional(string)
    lambda_permission_statement_id = optional(string)
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.scheduled_rules : contains(["lambda", "sqs"], v.target_type)
    ])
    error_message = "target_type debe ser 'lambda' o 'sqs'."
  }

  validation {
    condition = alltrue([
      for k, v in var.scheduled_rules :
      (v.target_type == "lambda" && v.lambda_function_arn != "") || (v.target_type == "sqs" && v.sqs_target_arn != "")
    ])
    error_message = "Cada scheduled_rule debe declarar lambda_function_arn (si target_type = \"lambda\") o sqs_target_arn (si target_type = \"sqs\")."
  }

  validation {
    condition = alltrue([
      for k, v in var.scheduled_rules :
      v.name_override == null ? true : can(regex("^[A-Za-z0-9._-]{1,64}$", v.name_override))
    ])
    error_message = "name_override debe tener entre 1 y 64 caracteres: letras, números, '.', '-' o '_'."
  }

  validation {
    condition = alltrue([
      for k, v in var.scheduled_rules :
      v.target_id == null ? true : can(regex("^[A-Za-z0-9._-]{1,64}$", v.target_id))
    ])
    error_message = "target_id debe tener entre 1 y 64 caracteres: letras, números, '.', '-' o '_'."
  }

  validation {
    condition = alltrue([
      for k, v in var.scheduled_rules :
      v.lambda_permission_statement_id == null ? true : can(regex("^[A-Za-z0-9_-]{1,100}$", v.lambda_permission_statement_id))
    ])
    error_message = "lambda_permission_statement_id debe tener entre 1 y 100 caracteres: letras, números, '-' o '_' (formato que acepta Lambda)."
  }

  validation {
    condition = alltrue([
      for k, v in var.scheduled_rules :
      v.lambda_permission_statement_id == null ? true : v.target_type == "lambda"
    ])
    error_message = "lambda_permission_statement_id solo aplica a target_type = \"lambda\"."
  }
}

variable "create_dlq" {
  description = "Whether to create a Dead Letter Queue for failed events (targets Lambda). Los targets SQS usan sus propios campos sqs_dead_letter_arn por regla."
  type        = bool
  default     = false
}

variable "dlq_message_retention_seconds" {
  description = "The number of seconds Amazon SQS retains a message in the DLQ"
  type        = number
  default     = 1209600 # 14 days
}

variable "maximum_event_age_in_seconds" {
  description = "The maximum age of a request that Lambda sends to a function for processing"
  type        = number
  default     = 21600 # 6 hours
}

variable "maximum_retry_attempts" {
  description = "The maximum number of times to retry when the function returns an error"
  type        = number
  default     = 2
}

variable "tags" {
  description = "Tags comunes para aplicar a todos los recursos del módulo"
  type        = map(string)
  default     = {}
}

# Archive del bus custom (extensión). null = no se crea. Requiere
# create_custom_bus = true. Si kms_key_arn está definido, el archive se cifra
# con la misma CMK del bus.
variable "archive_config" {
  description = "Archive del bus custom para replay. null = no se crea. retention_days = 0 es retención indefinida. event_pattern = null archiva todos los eventos del bus."
  type = object({
    retention_days = optional(number, 0)
    event_pattern  = optional(any, null)
    description    = optional(string, "")
  })
  default = null

  validation {
    condition     = var.archive_config == null || try(var.archive_config.retention_days >= 0, false)
    error_message = "archive_config.retention_days debe ser 0 (indefinido) o mayor."
  }
}

# Schema registry (EventBridge Schemas) para los contratos de evento
# (extensión). null = no se crea.
variable "schema_registry" {
  description = "Schema registry de EventBridge para registrar los contratos de evento. null = no se crea."
  type = object({
    description = optional(string, "")
  })
  default = null
}
