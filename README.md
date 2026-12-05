# AWS EventBridge Terraform Module

## Descripción

Este módulo de Terraform proporciona una solución completa para la gestión de Amazon EventBridge, permitiendo la creación y configuración de buses de eventos personalizados, reglas de eventos basadas en patrones, reglas programadas (scheduled), targets de **Lambda y/o SQS**, cifrado del bus con CMK propia, y colas de mensajes fallidos (Dead Letter Queue). El módulo está diseñado para facilitar la implementación de arquitecturas event-driven en AWS, siguiendo las mejores prácticas de seguridad y nomenclatura estándar.

> **Novedades v1.5.0:** overrides opcionales por regla (`name_override`, `target_id`, `lambda_permission_statement_id`) para adoptar reglas EventBridge existentes con bloques `moved`, sin recrear la regla, su target ni el permiso de Lambda. Sin overrides los nombres e identificadores son idénticos a `v1.4.0`. Ver [CHANGELOG.md](./CHANGELOG.md).
>
> **Novedades v1.4.0:** target **Step Functions** por regla de eventos (`target_type = "sfn"`): EventBridge inicia una ejecución de la state machine asumiendo un rol recibido por variable (`sfn_role_arn`), con input transformer, retry policy (`sfn_maximum_*`) y DLQ opcional (`sfn_dead_letter_arn`). Retrocompatible. Ver [CHANGELOG.md](./CHANGELOG.md).
>
> **Novedades v1.3.0:** **archive** del bus para replay (`archive_config`, cifrado con la misma CMK del bus) y **schema registry** de EventBridge (`schema_registry`), ambos opcionales. `environment` acepta `staging` y `poc`. Requiere AWS Provider `>= 6.2.0`. Ver [CHANGELOG.md](./CHANGELOG.md).
>
> **Novedades v1.2.0:** target **SQS** por regla (patrón bus → regla → cola SQS + DLQ, además del target Lambda original) y cifrado del bus custom con **CMK propia** (`kms_key_arn`). Cambios retrocompatibles a nivel de recursos; el único ajuste de interfaz es que ahora cada regla debe declarar `target_type` (`"lambda"` | `"sqs"`). Ver [CHANGELOG.md](./CHANGELOG.md).

## Características

- **Bus de eventos personalizado**: Creación opcional de un bus de eventos personalizado o uso del bus por defecto
- **Cifrado del bus con CMK propia**: `kms_key_arn` cifra el bus custom; vacío = cifrado por defecto de EventBridge (el módulo no crea la clave, la recibe)
- **Reglas basadas en eventos**: Configuración de reglas que responden a patrones específicos de eventos
- **Reglas programadas**: Soporte para eventos programados usando expresiones cron o rate
- **Target Lambda, SQS o Step Functions por regla**: `target_type` selecciona el destino; el target SQS lleva su propia DLQ y retry policy por regla (`sqs_dead_letter_arn`, `sqs_maximum_*`); el target Step Functions (solo reglas de eventos) recibe el rol de invocación por variable (`sfn_role_arn`) y lleva retry policy y DLQ opcional (`sfn_maximum_*`, `sfn_dead_letter_arn`)
- **Dead Letter Queue**: Cola opcional para targets Lambda (`create_dlq`); los targets SQS declaran su DLQ por regla
- **Transformación de entrada**: Soporte para transformar datos de entrada usando input transformers
- **Nomenclatura estándar**: Convención de nombres consistente basada en cliente, proyecto y entorno
- **Validaciones**: Validaciones de entrada para garantizar configuraciones correctas
- **Etiquetado**: Soporte completo para etiquetado de recursos

### Ejemplo — target SQS con cifrado KMS del bus (patrón EventBridge → SQS)

```hcl
module "eventbridge" {
  source = "github.com/somospragma/cloudops-ref-repo-aws-eventbridge-terraform?ref=v1.2.0"

  providers = { aws.project = aws.principal }

  client      = "pragma"
  project     = "sopp"
  environment = "dev"

  create_custom_bus = true
  kms_key_arn       = module.kms.kms_info["eda"].key_arn

  event_rules = {
    "object-created" = {
      description    = "Enruta s3:ObjectCreated a la cola del consumidor"
      target_type    = "sqs"
      sqs_target_arn = module.sqs.queue_arns["consumer"]
      event_pattern = {
        source      = ["aws.s3"]
        detail-type = ["Object Created"]
      }
      # DLQ y retry propios de esta regla (independientes de create_dlq)
      sqs_dead_letter_arn        = module.sqs.dlq_arns["consumer"]
      sqs_maximum_retry_attempts = 5
    }
  }
}
```

### Ejemplo — target Step Functions en el bus `default` (patrón S3 → EventBridge → Step Functions)

```hcl
module "eventbridge" {
  source = "github.com/somospragma/cloudops-ref-repo-aws-eventbridge-terraform?ref=v1.4.0"

  providers = { aws.project = aws.principal }

  client      = "pragma"
  project     = "sopp"
  environment = "prod"

  create_custom_bus = false # los eventos de S3 llegan al bus default

  event_rules = {
    "manifest-created" = {
      description    = "Inicia la state machine cuando llega un manifest"
      target_type    = "sfn"
      sfn_target_arn = module.sfn.state_machine_arns["pipeline"]
      sfn_role_arn   = module.iam.role_arns["events"] # rol con states:StartExecution
      event_pattern = {
        source      = ["aws.s3"]
        detail-type = ["Object Created"]
        detail = {
          bucket = { name = ["mi-bucket"] }
          object = { key = [{ wildcard = "metadata/*-Manifest.json" }] }
        }
      }
      input_transformer = {
        input_paths    = { bucket = "$.detail.bucket.name", key = "$.detail.object.key" }
        input_template = "{\"manifest_path\": \"s3://<bucket>/<key>\"}"
      }
      sfn_maximum_retry_attempts    = 3
      sfn_maximum_event_age_seconds = 3600
    }
  }
}
```

## Estructura del Módulo

```
.
├── main.tf              # Recursos principales de EventBridge
├── variables.tf         # Definición de variables de entrada
├── outputs.tf          # Valores de salida del módulo
├── locals.tf           # Variables locales y nomenclatura
├── providers.tf        # Configuración de providers y versiones
└── examples/           # Ejemplos de uso
    ├── main.tf         # Ejemplo completo con eventos y programación
    └── scheduled_events.tf  # Ejemplo específico de eventos programados
```

## Implementación y Configuración

### Requisitos Previos

- Terraform >= 1.0.0
- AWS Provider >= 6.2.0
- Funciones Lambda existentes para usar como targets
- Permisos IAM apropiados para crear recursos de EventBridge

### Configuración Básica

```hcl
module "eventbridge" {
  source = "path/to/module"

  # Configuración básica
  environment = "dev"
  client      = "mi-cliente"
  project     = "mi-proyecto"

  # Bus personalizado (opcional)
  create_custom_bus = true

  # Reglas basadas en eventos
  event_rules = {
    "user-signup" = {
      description          = "Procesar registros de usuarios"
      lambda_function_arn  = aws_lambda_function.user_handler.arn
      lambda_function_name = aws_lambda_function.user_handler.function_name
      event_pattern = {
        source      = ["myapp.users"]
        detail-type = ["User Signup"]
      }
    }
  }

  # Reglas programadas
  scheduled_rules = {
    "daily-report" = {
      description          = "Reporte diario a las 9 AM"
      schedule_expression  = "cron(0 9 * * ? *)"
      lambda_function_arn  = aws_lambda_function.report_handler.arn
      lambda_function_name = aws_lambda_function.report_handler.function_name
    }
  }

  # Dead Letter Queue
  create_dlq = true
}
```

## Tabla de Parámetros

### Variables Requeridas

| Variable | Tipo | Descripción | Validación |
|----------|------|-------------|------------|
| `environment` | `string` | Entorno de despliegue | Debe ser: dev, qa, staging, pdn, prod, poc |
| `client` | `string` | Nombre del cliente | No puede estar vacío |
| `project` | `string` | Nombre del proyecto | No puede estar vacío |

### Variables Opcionales

| Variable | Tipo | Valor por Defecto | Descripción |
|----------|------|-------------------|-------------|
| `create_custom_bus` | `bool` | `false` | Crear bus personalizado o usar el por defecto |
| `event_rules` | `map(object)` | `{}` | Configuración de reglas basadas en eventos |
| `scheduled_rules` | `map(object)` | `{}` | Configuración de reglas programadas |
| `create_dlq` | `bool` | `false` | Crear Dead Letter Queue |
| `dlq_message_retention_seconds` | `number` | `1209600` | Retención de mensajes en DLQ (14 días) |
| `maximum_event_age_in_seconds` | `number` | `21600` | Edad máxima de eventos (6 horas) |
| `maximum_retry_attempts` | `number` | `2` | Intentos máximos de reintento |
| `kms_key_arn` | `string` | `""` | CMK que cifra el bus custom y su archive. Vacío = cifrado por defecto de EventBridge |
| `archive_config` | `object` | `null` | Archive del bus para replay. Requiere `create_custom_bus = true` |
| `schema_registry` | `object` | `null` | Schema registry de EventBridge para los contratos de evento |

### Estructura de archive_config y schema_registry

```hcl
archive_config = {
  retention_days = 365                                   # Opcional: 0 = indefinido (default)
  event_pattern  = { "detail-type" = [{ prefix = "co.pragma.banco.pagos." }] }  # Opcional: null = todo el bus
  description    = "Archive para replay"                 # Opcional
}

schema_registry = {
  description = "Contratos de evento del subdominio"     # Opcional
}
```

Nombres generados: `{client}-{project}-{environment}-event-bus-archive` (máximo 48 caracteres) y
`{client}-{project}-{environment}-schema-registry` (máximo 64). Si se exceden, el `plan` falla con
una precondición.

### Estructura de event_rules

```hcl
event_rules = {
  "rule-name" = {
    description          = string           # Descripción de la regla
    event_pattern        = any             # Patrón de eventos (JSON)
    target_type          = string          # "lambda" | "sqs" | "sfn"
    lambda_function_arn  = string          # ARN de la función Lambda (target_type = "lambda")
    lambda_function_name = string          # Nombre de la función Lambda
    sqs_target_arn       = string          # ARN de la cola (target_type = "sqs")
    sfn_target_arn       = string          # ARN de la state machine (target_type = "sfn")
    sfn_role_arn         = string          # Rol que asume EventBridge para states:StartExecution (target_type = "sfn")
    sfn_dead_letter_arn           = string # Opcional: DLQ SQS del target sfn
    sfn_maximum_event_age_seconds = number # Opcional: 3600 por defecto (60-86400)
    sfn_maximum_retry_attempts    = number # Opcional: 5 por defecto (0-185)
    enabled              = bool            # Opcional: true por defecto
    additional_tags      = map(string)     # Opcional: etiquetas adicionales
    name_override        = string          # Opcional: nombre físico exacto de la regla (por defecto {client}-{project}-{environment}-rule-<clave>)
    target_id            = string          # Opcional: target_id del target (por defecto <clave>-lambda-target | <clave>-sqs-target | <clave>-sfn-target)
    lambda_permission_statement_id = string # Opcional: statement_id del permiso de Lambda (por defecto AllowExecutionFromEventBridge-<clave>)
  }
}
```

### Estructura de scheduled_rules

```hcl
scheduled_rules = {
  "rule-name" = {
    description          = string           # Descripción de la regla
    schedule_expression  = string          # Expresión cron o rate
    lambda_function_arn  = string          # ARN de la función Lambda
    lambda_function_name = string          # Nombre de la función Lambda
    enabled              = bool            # Opcional: true por defecto
    input                = string          # Opcional: entrada JSON
    input_transformer    = object({        # Opcional: transformador de entrada
      input_paths    = map(string)
      input_template = string
    })
    additional_tags      = map(string)     # Opcional: etiquetas adicionales
    name_override        = string          # Opcional: nombre físico exacto de la regla (por defecto {client}-{project}-{environment}-sch-rule-<clave>)
    target_id            = string          # Opcional: target_id del target (por defecto <clave>-lambda-scheduled-target | <clave>-sqs-scheduled-target)
    lambda_permission_statement_id = string # Opcional: statement_id del permiso de Lambda (por defecto AllowExecutionFromEventBridge-<clave>)
  }
}
```

### Overrides para adoptar reglas existentes

`name_override`, `target_id` y `lambda_permission_statement_id` valen `null` por defecto: el módulo genera
exactamente los mismos nombres e identificadores que en `v1.4.0`. Al definirlos se usan tal cual:

| Campo | Aplica a | Formato validado |
|-------|----------|------------------|
| `name_override` | Nombre de la regla y tag `Name` | `[A-Za-z0-9._-]`, 1 a 64 caracteres |
| `target_id` | Target de la regla (`lambda`, `sqs` o `sfn`) | `[A-Za-z0-9._-]`, 1 a 64 caracteres |
| `lambda_permission_statement_id` | `aws_lambda_permission` (solo `target_type = "lambda"`) | `[A-Za-z0-9_-]`, 1 a 100 caracteres |

Esto permite importar o mover (`moved`) la regla, el target y el permiso existentes sin ventana sin regla.
El `source_arn` del permiso sigue apuntando a la regla con el nombre sobrescrito. Ver
[`examples/adopt-existing`](./examples/adopt-existing/main.tf).

Validaciones adicionales: `lambda_permission_statement_id` solo se admite con `target_type = "lambda"`, y los nombres
de regla (`name_override` o generados) deben ser únicos entre `event_rules` y `scheduled_rules`, porque comparten el bus.
Los nombres generados por el módulo nunca colisionan entre sí, de modo que solo puede fallar quien use `name_override`.

Para que la adopción no recree recursos, además de los overrides deben coincidir con lo que está en el estado:

- `lambda_function_name` con el mismo formato que usaba el permiso suelto (nombre o ARN, sin alias distinto):
  `function_name` de `aws_lambda_permission` fuerza reemplazo (ForceNew), igual que `source_arn` y `event_bus_name`.
- `lambda_function_arn`, `sqs_target_arn` o `sfn_target_arn`, y `input`, `input_path` o `input_transformer`.
- El bus (`create_custom_bus`) y la DLQ (`create_dlq`): con `create_dlq = true` el target Lambda agrega
  `dead_letter_config` y `retry_policy`.

El módulo agrega el tag `Name` y los `tags` del consumidor a la regla adoptada (cambio in-place). Revise el plan:
debe mostrar solo `has moved` y cambios in-place, sin `destroy` ni `create`.

## Outputs

| Output | Descripción |
|--------|-------------|
| `event_bus_name` | Nombre del bus de eventos |
| `event_bus_arn` | ARN del bus de eventos (si es personalizado) |
| `event_rules` | Mapa de reglas basadas en eventos creadas |
| `scheduled_rules` | Mapa de reglas programadas creadas |
| `dlq_url` | URL de la Dead Letter Queue (si está habilitada) |
| `dlq_arn` | ARN de la Dead Letter Queue (si está habilitada) |
| `archive_arn` | ARN del archive (si `archive_config` está definido) |
| `archive_name` | Nombre del archive (si `archive_config` está definido) |
| `schema_registry_arn` | ARN del schema registry (si `schema_registry` está definido) |
| `schema_registry_name` | Nombre del schema registry (si `schema_registry` está definido) |

## Ejemplos de Uso

### Ejemplo 1: Configuración Básica con Eventos

```hcl
module "eventbridge_basic" {
  source = "./modules/eventbridge"

  environment = "dev"
  client      = "acme"
  project     = "ecommerce"

  event_rules = {
    "order-created" = {
      description          = "Procesar órdenes creadas"
      lambda_function_arn  = aws_lambda_function.order_processor.arn
      lambda_function_name = aws_lambda_function.order_processor.function_name
      event_pattern = {
        source      = ["ecommerce.orders"]
        detail-type = ["Order Created"]
        detail = {
          status = ["pending"]
        }
      }
    }
  }
}
```

### Ejemplo 2: Eventos Programados con Transformación

```hcl
module "eventbridge_scheduled" {
  source = "./modules/eventbridge"

  environment = "pdn"
  client      = "acme"
  project     = "reporting"

  create_custom_bus = true

  scheduled_rules = {
    "weekly-report" = {
      description         = "Reporte semanal los lunes"
      schedule_expression = "cron(0 8 ? * MON *)"
      lambda_function_arn = aws_lambda_function.report_generator.arn
      lambda_function_name = aws_lambda_function.report_generator.function_name
      input_transformer = {
        input_paths = {
          timestamp = "$.time"
        }
        input_template = jsonencode({
          report_type = "weekly"
          timestamp   = "<timestamp>"
          format      = "pdf"
        })
      }
    }
  }

  create_dlq = true
}
```

### Ejemplo 3: Configuración Completa con DLQ

```hcl
module "eventbridge_complete" {
  source = "./modules/eventbridge"

  environment = "pdn"
  client      = "acme"
  project     = "platform"

  create_custom_bus = true

  event_rules = {
    "user-events" = {
      description          = "Eventos de usuario"
      lambda_function_arn  = aws_lambda_function.user_handler.arn
      lambda_function_name = aws_lambda_function.user_handler.function_name
      event_pattern = {
        source = ["platform.users"]
        detail-type = ["User Created", "User Updated", "User Deleted"]
      }
      additional_tags = {
        Team = "backend"
        Critical = "true"
      }
    }
  }

  scheduled_rules = {
    "maintenance" = {
      description         = "Mantenimiento nocturno"
      schedule_expression = "cron(0 2 * * ? *)"
      lambda_function_arn = aws_lambda_function.maintenance.arn
      lambda_function_name = aws_lambda_function.maintenance.function_name
      input = jsonencode({
        task_type = "cleanup"
        dry_run   = false
      })
    }
  }

  create_dlq                    = true
  dlq_message_retention_seconds = 604800  # 7 días
  maximum_retry_attempts        = 3
  maximum_event_age_in_seconds  = 43200   # 12 horas
}
```

## Escenarios de Uso Comunes

### 1. Arquitectura de Microservicios
- **Comunicación asíncrona**: Desacoplar servicios mediante eventos
- **Procesamiento de órdenes**: Manejar flujos de trabajo complejos
- **Notificaciones**: Enviar alertas basadas en eventos del sistema

### 2. Automatización y Programación
- **Reportes automáticos**: Generar reportes periódicos
- **Mantenimiento programado**: Ejecutar tareas de limpieza y optimización
- **Monitoreo de salud**: Verificaciones regulares del sistema

### 3. Integración de Sistemas
- **ETL programado**: Extracción, transformación y carga de datos
- **Sincronización de datos**: Mantener consistencia entre sistemas
- **Backup automático**: Respaldos programados de datos críticos

### 4. Procesamiento de Eventos en Tiempo Real
- **Análisis de logs**: Procesar eventos de aplicaciones
- **Detección de fraude**: Análisis en tiempo real de transacciones
- **Personalización**: Responder a comportamientos de usuarios

## Seguridad y Cumplimiento

### Mejores Prácticas de Seguridad

1. **Principio de Menor Privilegio**
   - Las funciones Lambda solo reciben permisos específicos de EventBridge
   - Permisos granulares por función y regla

2. **Cifrado en Tránsito**
   - Todas las comunicaciones utilizan HTTPS/TLS
   - EventBridge cifra automáticamente los datos en tránsito

3. **Gestión de Errores**
   - Dead Letter Queue para eventos fallidos
   - Políticas de reintento configurables
   - Monitoreo de eventos no procesados

4. **Auditoría y Logging**
   - CloudTrail registra todas las operaciones de EventBridge
   - CloudWatch Logs para debugging y monitoreo
   - Métricas detalladas de rendimiento

### Configuraciones de Seguridad

```hcl
# Ejemplo de configuración segura
module "eventbridge_secure" {
  source = "./modules/eventbridge"

  environment = "pdn"
  client      = "secure-client"
  project     = "critical-app"

  # Habilitar DLQ para manejo de errores
  create_dlq = true
  
  # Configuración conservadora de reintentos
  maximum_retry_attempts        = 1
  maximum_event_age_in_seconds  = 3600  # 1 hora
  
  # Retención corta en DLQ para datos sensibles
  dlq_message_retention_seconds = 86400  # 1 día
}
```

### Cumplimiento Normativo

- **GDPR**: Configuración de retención de datos apropiada
- **SOX**: Auditoría completa de eventos y cambios
- **HIPAA**: Cifrado y controles de acceso estrictos
- **PCI DSS**: Monitoreo y logging de transacciones

## Observaciones

### Limitaciones Conocidas

1. **Límites de AWS EventBridge**
   - Máximo 300 reglas por bus de eventos
   - Tamaño máximo de evento: 256 KB
   - Límite de rate: 10,000 eventos por segundo por región

2. **Consideraciones de Costos**
   - Costo por evento procesado
   - Costos adicionales de DLQ (SQS)
   - Costos de invocación de Lambda

3. **Latencia**
   - EventBridge no garantiza orden de eventos
   - Latencia típica: pocos segundos
   - Para casos de uso de baja latencia, considerar alternativas

### Recomendaciones de Uso

1. **Monitoreo**
   - Configurar alarmas de CloudWatch para eventos fallidos
   - Monitorear métricas de DLQ
   - Establecer dashboards de observabilidad

2. **Testing**
   - Probar patrones de eventos en entornos de desarrollo
   - Validar expresiones cron antes del despliegue
   - Implementar tests de integración

3. **Mantenimiento**
   - Revisar regularmente reglas no utilizadas
   - Optimizar patrones de eventos para rendimiento
   - Actualizar funciones Lambda target regularmente

### Troubleshooting Común

1. **Eventos no se procesan**
   - Verificar permisos de Lambda
   - Validar patrones de eventos
   - Revisar logs de CloudWatch

2. **Funciones Lambda no se ejecutan**
   - Confirmar ARN de función correcta
   - Verificar que la función existe en la región
   - Revisar políticas de IAM

3. **Problemas con DLQ**
   - Verificar configuración de retry policy
   - Revisar permisos de SQS
   - Monitorear métricas de DLQ

### Roadmap y Mejoras Futuras

- Soporte para targets adicionales (SNS, SQS, Step Functions)
- Integración con AWS X-Ray para tracing
- Soporte para EventBridge Schema Registry
- Plantillas de patrones de eventos comunes
- Integración con AWS Config para compliance

---

**Versión del Módulo**: 1.2.0  
**Mantenido por**: CloudOps Team
