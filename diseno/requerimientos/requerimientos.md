# Requerimientos

## 4.1 Requerimientos funcionales

| Código | Requerimiento | Componente |
|---|---|---|
| RF-01 | Detectar la caída o degradación de cada servicio en un máximo de 1 a 2 minutos. | Prometheus, blackbox_exporter |
| RF-02 | Enviar cada alerta a Hermes de forma automática. | Alertmanager → webhook de Hermes |
| RF-03 | Consultar estado, recursos y registros de un servicio en cualquier nodo. | ops-mcp |
| RF-04 | Determinar la causa probable de la falla a partir de las señales obtenidas. | Hermes |
| RF-05 | Clasificar la acción según la política de criticidad del servicio. | Hermes, ops-mcp |
| RF-06 | Reparar automáticamente los servicios permitidos (un intento por incidente). | Hermes, ops-mcp |
| RF-07 | Reiniciar bases de datos solo si se cumplen las condiciones de seguridad definidas. | Hermes, ops-mcp |
| RF-08 | Verificar de forma independiente el resultado de cada acción. | OpenClaw, Alertmanager (alerta resuelta) |
| RF-09 | Enviar por Telegram un reporte con causa, acción, resultado y verificación. | Hermes, OpenClaw |
| RF-10 | Escalar al rol responsable cuando no se pueda reparar, haya riesgo para datos o los agentes no coincidan. | Hermes, Telegram |
| RF-11 | Permitir aprobar o rechazar desde Telegram las acciones delicadas. | Telegram, roles |
| RF-12 | Responder consultas de estado de los servidores por Telegram. | Hermes, ops-mcp |
| RF-13 | Registrar cada acción de los agentes en un log de auditoría. | ops-mcp |

## 4.2 Requerimientos no funcionales

Se priorizan dos atributos de calidad, disponibilidad y seguridad, porque responden directamente al problema: la disponibilidad depende de reducir el tiempo de recuperación, y la seguridad es la condición para dejar que un agente actúe solo. Los demás atributos que solicita el formato se tratan como requerimientos complementarios.

### Disponibilidad (prioritario)

- Porcentaje de tiempo en servicio de cada servicio, calculado por Prometheus.
- Tiempo medio de detección (MTTD) menor a 2 minutos.
- Tiempo medio de recuperación (MTTR) de fallas reparables de forma automática menor a 5 minutos, frente al tiempo de recuperación manual medido en las pruebas.
- Recuperación correcta: Hermes identifica la causa y OpenClaw confirma que el servicio volvió.

### Seguridad (prioritario)

- Los agentes solo ejecutan acciones de la lista blanca; nunca tienen terminal libre ni privilegios de root.
- Ninguna acción puede borrar, modificar ni restaurar datos.
- La administración y el monitoreo viajan solo por la red privada; en Internet solo se publican los servicios.
- Solo usuarios registrados por su ID de Telegram pueden consultar o aprobar, según su rol.
- Trazabilidad: cada acción queda registrada con qué falló, qué se hizo, quién lo verificó y el resultado.

### Requerimientos complementarios

| Atributo | Requerimiento |
|---|---|
| Rendimiento | El monitoreo y los exporters no deben superar el 10 % de CPU ni 150 MB de RAM en cada nodo. El diagnóstico y el reporte de Hermes deben completarse en menos de 2 minutos. |
| Escalabilidad | Agregar un nodo debe requerir solo instalar sus exporters, crear el usuario opsbot y registrarlo en Prometheus y ops-mcp, sin cambiar el diseño. |
| Mantenibilidad | Toda la instalación se realiza con scripts versionados en GitHub; la política de criticidad y la lista blanca están en archivos de configuración legibles. |
| Usabilidad | Los reportes y escalamientos usan lenguaje claro en español; las consultas se hacen por Telegram sin necesidad de conocer comandos. |
