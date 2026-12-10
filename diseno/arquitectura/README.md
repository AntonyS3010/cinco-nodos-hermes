# Arquitectura de la solución

## 5.1 Arquitectura lógica

La arquitectura se organiza en tres capas dentro del servidor central y una capa de nodos administrados. La capa de detección recolecta métricas y genera alertas; la capa de agentes de IA interpreta las alertas, decide y comunica; y la capa de control de acciones es el único punto por el que los agentes pueden actuar sobre los nodos. Los servicios externos (API del modelo de IA y Telegram) se consumen mediante conexiones salientes cifradas. La Figura 1 presenta la arquitectura general.

## 5.2 Arquitectura física

Físicamente, la solución se despliega en seis VPS de Clouding.io con Debian 13. Cada VPS tiene dos interfaces de red: una pública, por la que se publican únicamente los servicios a usuarios, y una privada (eth1) conectada a una red privada virtual (VPC) 10.20.10.0/24, por la que viajan la administración y el monitoreo. El servidor central concentra el monitoreo y los agentes; los cinco nodos ejecutan cada uno un servicio distinto y no tienen ningún agente de IA instalado. El detalle de componentes por servidor se muestra en el diagrama de despliegue (Figura 3).

## 5.3 Componentes principales

| Componente | Ubicación | Función |
|---|---|---|
| Prometheus | servermain | Recolecta métricas de los exporters y evalúa las reglas de alerta. |
| blackbox_exporter | servermain | Comprueba desde fuera que cada servicio responde (HTTP/TCP). |
| Alertmanager | servermain | Agrupa las alertas y las envía al webhook de Hermes. |
| Hermes Agent | servermain | Operador: recibe la alerta, diagnostica, repara según la política, reporta y escala. |
| OpenClaw | servermain | Supervisor: verifica por su cuenta el resultado y el diagnóstico de Hermes (solo lectura). |
| ops-mcp (FastMCP, Python) | servermain | Servidor MCP con lista blanca de acciones, permisos por agente, bloqueo de acciones sobre datos y registro de auditoría. Ejecuta comandos fijos por SSH con el usuario opsbot. |
| Bot de Telegram | Externo | Canal de reportes, consultas, escalamientos y aprobaciones por rol. |
| API del modelo de IA | Externo | Modelo de lenguaje que da capacidad de razonamiento a los agentes (Google Gemini, familia Flash; configurable por proveedor). |
| Exporters (node, apache, nginx, mysqld, postgres, cAdvisor) | Nodos | Exponen métricas de sistema, de cada servicio y de los contenedores. |
| Usuario opsbot + sudoers | Nodos | Cuenta sin contraseña, solo con clave SSH, que puede ver estado, leer registros y reiniciar únicamente su servicio. |

## 5.4 Flujo de información

La Figura 2 describe el flujo de gestión de un incidente desde la falla hasta el reporte o el escalamiento. El flujo garantiza que toda acción automática pase por la política de criticidad y por la verificación independiente de OpenClaw.

- Un servicio falla. Prometheus detecta que no responde durante 1 minuto (regla de alerta) y Alertmanager envía la alerta al webhook de Hermes.
- Hermes consulta a través de ops-mcp el estado del servicio, los recursos del nodo y sus últimos registros, y determina la causa probable.
- Hermes evalúa la política de criticidad: si la acción está permitida y es segura, la ejecuta una sola vez; si no, escala.
- Hermes verifica si el servicio se recuperó. Si no, escala con el diagnóstico y lo que intentó.
- OpenClaw verifica de forma independiente el estado y los registros. Si coincide con Hermes, se envía un reporte informativo; si no coincide, se escala.
- El responsable recibe el escalamiento por Telegram y decide o aprueba la acción delicada.

## Diagramas

![Arquitectura general](../diagramas/d1_arquitectura.png)

![Despliegue](../diagramas/d4_despliegue.png)

![Flujo de un incidente](../diagramas/d5_flujo.png)

Fuentes editables: `../diagramas/*.drawio`. Detalle completo en el documento de diseño de la II Unidad.
