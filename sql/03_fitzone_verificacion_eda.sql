-- =====================================================================
-- FitZone HN - Verificación de la limpieza y consultas de EDA
-- Ejecuta cada consulta por separado (Ctrl + Enter con el cursor encima)
-- y toma captura de la pestaña "Result Grid" para el documento.
-- =====================================================================
SET NAMES utf8mb4;
USE fitzone_dw;

-- A. EVIDENCIA DE LIMPIEZA: problemas en los datos crudos ---------------
-- A1. Filas duplicadas en miembros (crudo vs. limpio)
SELECT (SELECT COUNT(*) FROM fitzone_raw.miembros)                       AS filas_crudo,
       (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM fitzone_raw.miembros) d) AS filas_unicas,
       (SELECT COUNT(*) FROM fitzone_dw.miembros)                        AS filas_limpio;

-- A2. Variantes de género y canal antes de limpiar
--     (los corchetes muestran los espacios sobrantes; CAST ... AS BINARY distingue mayúsculas)
SELECT CONCAT('[', MIN(genero), ']') AS genero_crudo, COUNT(*) AS filas
FROM fitzone_raw.miembros GROUP BY CAST(genero AS BINARY) ORDER BY filas DESC;
SELECT CONCAT('[', MIN(canal_registro), ']') AS canal_crudo, COUNT(*) AS filas
FROM fitzone_raw.miembros GROUP BY CAST(canal_registro AS BINARY) ORDER BY filas DESC;

-- A3. Fechas de nacimiento vacías o imposibles
SELECT SUM(fecha_nacimiento IS NULL)                                            AS vacias,
       SUM(TIMESTAMPDIFF(YEAR, fecha_nacimiento, '2026-10-31') NOT BETWEEN 14 AND 80) AS fuera_de_rango
FROM (SELECT DISTINCT * FROM fitzone_raw.miembros) d;

-- A4. Asistencias: duplicados, huérfanas, fechas y duraciones inválidas
SELECT
  (SELECT COUNT(*) FROM fitzone_raw.asistencias)                                    AS filas_crudo,
  (SELECT COUNT(*) FROM fitzone_raw.asistencias) -
  (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM fitzone_raw.asistencias) d)          AS duplicadas,
  (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM fitzone_raw.asistencias) d
     WHERE d.id_miembro NOT IN (SELECT id_miembro FROM fitzone_dw.miembros))         AS huerfanas,
  (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM fitzone_raw.asistencias) d
     JOIN fitzone_dw.miembros m ON m.id_miembro = d.id_miembro
     WHERE d.fecha < m.fecha_registro)                                               AS antes_del_registro,
  (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM fitzone_raw.asistencias) d
     WHERE d.duracion_min NOT BETWEEN 10 AND 240)                                    AS duracion_invalida,
  (SELECT COUNT(*) FROM fitzone_dw.asistencias)                                     AS filas_limpio;

-- A5. Pagos: montos guardados como texto, estados y métodos vacíos
SELECT monto, COUNT(*) AS filas FROM fitzone_raw.pagos
WHERE monto LIKE '%L%' OR monto LIKE '%,%' GROUP BY monto ORDER BY filas DESC;
SELECT CONCAT('[', MIN(estado_pago), ']') AS estado_crudo, COUNT(*) AS filas
FROM fitzone_raw.pagos GROUP BY CAST(estado_pago AS BINARY) ORDER BY filas DESC;
SELECT CONCAT('[', MIN(ciudad), ']') AS ciudad_cruda, COUNT(*) AS filas
FROM fitzone_raw.sucursales GROUP BY CAST(ciudad AS BINARY);
SELECT COUNT(*) AS metodo_vacio FROM fitzone_raw.pagos WHERE metodo_pago IS NULL;

-- B. EDA ------------------------------------------------------------------
-- B1. Tasa general de deserción
SELECT COUNT(*) AS miembros, SUM(churn) AS cancelados, ROUND(100 * AVG(churn), 1) AS tasa_desercion_pct
FROM miembros_modelo;

-- B2. Estadística descriptiva de las variables numéricas
SELECT 'edad' AS variable, MIN(edad) AS minimo, ROUND(AVG(edad), 2) AS promedio, MAX(edad) AS maximo, ROUND(STDDEV_SAMP(edad), 2) AS desv_est FROM miembros_modelo
UNION ALL SELECT 'antiguedad_dias', MIN(antiguedad_dias), ROUND(AVG(antiguedad_dias), 2), MAX(antiguedad_dias), ROUND(STDDEV_SAMP(antiguedad_dias), 2) FROM miembros_modelo
UNION ALL SELECT 'visitas_semana', MIN(visitas_semana), ROUND(AVG(visitas_semana), 2), MAX(visitas_semana), ROUND(STDDEV_SAMP(visitas_semana), 2) FROM miembros_modelo
UNION ALL SELECT 'visitas_30d', MIN(visitas_30d), ROUND(AVG(visitas_30d), 2), MAX(visitas_30d), ROUND(STDDEV_SAMP(visitas_30d), 2) FROM miembros_modelo
UNION ALL SELECT 'dias_sin_visita', MIN(dias_sin_visita), ROUND(AVG(dias_sin_visita), 2), MAX(dias_sin_visita), ROUND(STDDEV_SAMP(dias_sin_visita), 2) FROM miembros_modelo
UNION ALL SELECT 'pct_pagos_atrasados', MIN(pct_pagos_atrasados), ROUND(AVG(pct_pagos_atrasados), 3), MAX(pct_pagos_atrasados), ROUND(STDDEV_SAMP(pct_pagos_atrasados), 3) FROM miembros_modelo
UNION ALL SELECT 'pct_clase_grupal', MIN(pct_clase_grupal), ROUND(AVG(pct_clase_grupal), 3), MAX(pct_clase_grupal), ROUND(STDDEV_SAMP(pct_clase_grupal), 3) FROM miembros_modelo;

-- B3. Promedios de activos (0) vs. cancelados (1)
SELECT churn, COUNT(*) AS miembros,
       ROUND(AVG(visitas_semana), 2)      AS visitas_semana,
       ROUND(AVG(visitas_30d), 2)         AS visitas_30d,
       ROUND(AVG(dias_sin_visita), 2)     AS dias_sin_visita,
       ROUND(AVG(pct_pagos_atrasados), 3) AS pct_pagos_atrasados,
       ROUND(AVG(pct_clase_grupal), 3)    AS pct_clase_grupal
FROM miembros_modelo GROUP BY churn;

-- B4. Tasa de deserción por variable (cambia la columna del GROUP BY)
SELECT rango_dias_sin_visita, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY rango_dias_sin_visita ORDER BY rango_dias_sin_visita;

SELECT rango_visitas_semana, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY rango_visitas_semana ORDER BY rango_visitas_semana;

SELECT nombre_plan, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY nombre_plan ORDER BY tasa_pct;

SELECT rango_pagos_atrasados, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY rango_pagos_atrasados ORDER BY rango_pagos_atrasados;

SELECT rango_clase_grupal, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY rango_clase_grupal ORDER BY rango_clase_grupal;

SELECT nombre_sucursal, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY nombre_sucursal ORDER BY tasa_pct;

SELECT canal_registro, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY canal_registro ORDER BY tasa_pct;

SELECT genero, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY genero;

SELECT rango_edad, COUNT(*) AS miembros, ROUND(100 * AVG(churn), 1) AS tasa_pct
FROM miembros_modelo GROUP BY rango_edad ORDER BY rango_edad;

-- B5. Operación del gimnasio
SELECT hora, COUNT(*) AS checkins FROM asistencias GROUP BY hora ORDER BY hora;
SELECT tipo_actividad, COUNT(*) AS checkins,
       ROUND(100 * COUNT(*) / (SELECT COUNT(*) FROM asistencias), 1) AS pct
FROM asistencias GROUP BY tipo_actividad ORDER BY checkins DESC;
SELECT estado_pago, COUNT(*) AS pagos,
       ROUND(100 * COUNT(*) / (SELECT COUNT(*) FROM pagos), 1) AS pct
FROM pagos GROUP BY estado_pago;
SELECT SUM(monto) AS ingresos_cobrados FROM pagos WHERE estado_pago <> 'Rechazado';
