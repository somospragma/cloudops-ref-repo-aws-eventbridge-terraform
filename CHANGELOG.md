# Changelog

Todas las versiones notables de este módulo se documentan en este archivo.
El formato sigue [Keep a Changelog](https://keepachangelog.com/) y el módulo
usa [Semantic Versioning](https://semver.org/).

## [v1.5.0]

### Added
- Overrides opcionales por regla en `event_rules` y `scheduled_rules`, para
  adoptar reglas EventBridge existentes (p. ej. con bloques `moved`) sin
  recrear la regla, su target ni el permiso de Lambda:
  - `name_override`: nombre físico exacto de la regla. El tag `Name` lo sigue.
  - `target_id`: `target_id` del target, para todos los `target_type`
    (`lambda`, `sqs`, `sfn`).
  - `lambda_permission_statement_id`: `statement_id` del
    `aws_lambda_permission` (targets Lambda).
- Validaciones de formato solo cuando el override está definido
  (`name_override` y `target_id`: `[A-Za-z0-9._-]`, 1 a 64 caracteres;
  `lambda_permission_statement_id`: `[A-Za-z0-9_-]`, 1 a 100 caracteres).
- Validaciones: `lambda_permission_statement_id` solo con `target_type = "lambda"`
  y unicidad de nombres de regla entre `event_rules` y `scheduled_rules`
  (`precondition` en las reglas). Los nombres generados no colisionan entre sí,
  por lo que solo pueden fallar configuraciones que usen `name_override`.
- Tests con `terraform test` y `mock_provider` en `tests/`
  (retrocompatibilidad y overrides) y ejemplo `examples/adopt-existing`.

### Compatibilidad
- Retrocompatible: los tres campos valen `null` por defecto y, sin ellos, los
  nombres de regla, `target_id` y `statement_id` son idénticos a `v1.4.0`;
  no cambian recursos, claves de `for_each` ni atributos.
- Sin cambios en `required_version` ni en la versión mínima del provider.
- Fuera de alcance: el nombre del bus, de la DLQ, del archive y del schema
  registry siguen fijos por convención.

## [v1.4.0]

### Added
- **Target Step Functions** para reglas de eventos (`target_type = "sfn"`,
  recurso `aws_cloudwatch_event_target.sfn`). Campos nuevos en `event_rules`:
  - `sfn_target_arn`: ARN de la state machine.
  - `sfn_role_arn`: rol que asume EventBridge para `states:StartExecution`.
    Lo crea el Root; el módulo no crea roles IAM (PC-IAC-023).
  - `sfn_maximum_event_age_seconds` (default `3600`) y
    `sfn_maximum_retry_attempts` (default `5`): retry policy, aplicada siempre.
  - `sfn_dead_letter_arn` (opcional): DLQ SQS del target.
- Soporta `input`, `input_path` e `input_transformer`, igual que los targets
  Lambda y SQS.
- Validaciones: `sfn_target_arn` y `sfn_role_arn` obligatorios con
  `target_type = "sfn"`; límites de EventBridge para la retry policy.

### Compatibilidad
- Retrocompatible: las reglas con `target_type = "lambda"` o `"sqs"` generan
  los mismos recursos que `v1.3.0`.
- El target Step Functions aplica solo a `event_rules`; `scheduled_rules`
  sigue aceptando `lambda` y `sqs`.

## [v1.3.0]

### Added
- **`archive_config`**: archive del bus custom para replay
  (`aws_cloudwatch_event_archive`). Retención, patrón de eventos y descripción
  configurables. Se cifra con la misma CMK del bus cuando `kms_key_arn` está
  definido. Requiere `create_custom_bus = true`.
- **`schema_registry`**: schema registry de EventBridge para los contratos de
  evento (`aws_schemas_registry`).
- Outputs `archive_arn`, `archive_name`, `schema_registry_arn` y
  `schema_registry_name` (`null` cuando no se crean).
- `environment` acepta además `staging` y `poc`.

### Changed
- Versión mínima del provider AWS: `>= 6.2.0`, la primera que soporta
  `kms_key_identifier` en `aws_cloudwatch_event_archive`.

### Compatibilidad
- Retrocompatible a nivel de recursos: sin `archive_config` ni
  `schema_registry` (default `null`), el módulo genera los mismos recursos que
  `v1.2.0`.
- Quien use un provider AWS anterior a `6.2.0` debe actualizarlo o mantenerse
  en `v1.2.0`.

## [v1.2.0]

### Added
- **Target SQS** en `event_rules` y `scheduled_rules`: una regla ahora puede
  enrutar el evento directamente a una cola SQS (`aws_cloudwatch_event_target.sqs`
  y `sqs_scheduled`), con su propia `dead_letter_config` y `retry_policy` por
  regla (`sqs_dead_letter_arn`, `sqs_maximum_event_age_seconds`,
  `sqs_maximum_retry_attempts`, `sqs_message_group_id` para FIFO).
- Nuevo campo obligatorio **`target_type`** (`"lambda"` | `"sqs"`) por regla,
  declarado como string estático para evitar `Invalid for_each argument` cuando
  el ARN del target proviene de otro módulo en la misma composición.
- **`kms_key_arn`**: cifrado del bus custom con una CMK propia. El módulo no crea
  la clave, la recibe como variable. Vacío = cifrado por defecto de EventBridge.
- Validaciones: cada regla debe declarar un `target_type` válido y el ARN del
  target correspondiente.

### Changed
- `lambda_function_arn` / `lambda_function_name` pasan de requeridos a opcionales
  (solo requeridos cuando `target_type = "lambda"`).

### Compatibilidad
- Retrocompatible a nivel de recursos: una regla con `target_type = "lambda"`
  genera exactamente los mismos recursos que `v1.1.0`. El único cambio de
  interfaz es que `target_type` ahora es obligatorio en cada regla.

## [v1.1.0]
- Soporte de input transformation.

## [v1.0.0]
- Versión inicial: bus custom/default, reglas event-based y scheduled, target
  Lambda, DLQ opcional.
