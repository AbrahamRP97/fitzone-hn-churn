-- =====================================================================
-- FitZone HN - Dataset para el modelo de deserción (sin fuga de información)
-- Requiere haber ejecutado antes 01 y 02.
--
-- Idea: el modelo debe AVISAR CON 30 DÍAS DE ANTICIPACIÓN.
-- Por eso las variables se calculan en una "fecha de corte" 30 días antes:
--   * Miembro que canceló: corte = fecha_baja - 30 días  -> churn = 1
--   * Miembro activo:      corte = 2026-10-31 - 30 días  -> churn = 0
-- Nada de lo que pasó después del corte entra en las variables.
--
-- Tablas que crea en fitzone_dw:
--   modelo_entrenamiento : 1 fila por miembro con historia suficiente,
--                          columna "conjunto" = entrenamiento (80%) / prueba (20%)
--   miembros_evaluar     : miembros activos hoy, variables al 2026-10-31,
--                          para calcular su riesgo actual con el modelo
-- =====================================================================
SET NAMES utf8mb4;
SET SQL_SAFE_UPDATES = 0;
USE fitzone_dw;

DROP TABLE IF EXISTS modelo_entrenamiento;
DROP TABLE IF EXISTS miembros_evaluar;

-- ---------------------------------------------------------------------
-- 1. Tabla de entrenamiento
-- ---------------------------------------------------------------------
CREATE TABLE modelo_entrenamiento AS
SELECT c.id_miembro,
       c.fecha_corte,
       m.genero,
       m.edad,
       m.canal_registro,
       p.nombre_plan,
       s.nombre_sucursal,
       DATEDIFF(c.fecha_corte, m.fecha_registro)                         AS antiguedad_dias,
       COALESCE(a.visitas_30d, 0)                                        AS visitas_30d,
       COALESCE(a.visitas_30d, 0) - COALESCE(a.visitas_30d_previas, 0)   AS cambio_visitas,
       ROUND(COALESCE(a.total_visitas, 0)
             / (DATEDIFF(c.fecha_corte, m.fecha_registro) / 7), 2)       AS visitas_semana,
       COALESCE(DATEDIFF(c.fecha_corte, a.ultima_visita),
                DATEDIFF(c.fecha_corte, m.fecha_registro))               AS dias_sin_visita,
       CASE WHEN COALESCE(a.total_visitas, 0) = 0 THEN 0
            ELSE ROUND(a.visitas_clase / a.total_visitas, 3) END         AS pct_clase_grupal,
       CASE WHEN COALESCE(g.pagos_total, 0) = 0 THEN 0
            ELSE ROUND(g.pagos_atrasados / g.pagos_total, 3) END         AS pct_pagos_atrasados,
       m.churn
FROM (SELECT id_miembro, DATE_SUB(fecha_referencia, INTERVAL 30 DAY) AS fecha_corte
      FROM miembros) c
JOIN miembros m   ON m.id_miembro = c.id_miembro
JOIN planes p     ON p.id_plan = m.id_plan
JOIN sucursales s ON s.id_sucursal = m.id_sucursal
LEFT JOIN (SELECT x.id_miembro,
                  COUNT(*)                                                         AS total_visitas,
                  SUM(x.fecha >  DATE_SUB(k.fecha_corte, INTERVAL 30 DAY))         AS visitas_30d,
                  SUM(x.fecha <= DATE_SUB(k.fecha_corte, INTERVAL 30 DAY)
                      AND x.fecha > DATE_SUB(k.fecha_corte, INTERVAL 60 DAY))      AS visitas_30d_previas,
                  MAX(x.fecha)                                                     AS ultima_visita,
                  SUM(x.es_clase_grupal)                                           AS visitas_clase
           FROM asistencias x
           JOIN (SELECT id_miembro, DATE_SUB(fecha_referencia, INTERVAL 30 DAY) AS fecha_corte
                 FROM miembros) k ON k.id_miembro = x.id_miembro
           WHERE x.fecha <= k.fecha_corte
           GROUP BY x.id_miembro) a ON a.id_miembro = c.id_miembro
LEFT JOIN (SELECT y.id_miembro,
                  COUNT(*)                 AS pagos_total,
                  SUM(y.pago_con_problema) AS pagos_atrasados
           FROM pagos y
           JOIN (SELECT id_miembro, DATE_SUB(fecha_referencia, INTERVAL 30 DAY) AS fecha_corte
                 FROM miembros) k ON k.id_miembro = y.id_miembro
           WHERE y.fecha_pago <= k.fecha_corte
           GROUP BY y.id_miembro) g ON g.id_miembro = c.id_miembro
-- solo miembros con al menos 30 días de historia antes del corte
WHERE DATEDIFF(c.fecha_corte, m.fecha_registro) >= 30;

ALTER TABLE modelo_entrenamiento ADD PRIMARY KEY (id_miembro);

-- Partición fija y estratificada: 20% de cada clase (churn 0 y 1) va a prueba.
-- Se hace aquí y no al azar para que cualquiera obtenga exactamente los mismos resultados.
ALTER TABLE modelo_entrenamiento ADD COLUMN conjunto VARCHAR(15);
UPDATE modelo_entrenamiento me
JOIN (SELECT id_miembro,
             ROW_NUMBER() OVER (PARTITION BY churn ORDER BY CRC32(id_miembro), id_miembro) AS fila
      FROM modelo_entrenamiento) r ON r.id_miembro = me.id_miembro
SET me.conjunto = CASE WHEN MOD(r.fila, 5) = 0 THEN 'prueba' ELSE 'entrenamiento' END;

-- ---------------------------------------------------------------------
-- 2. Miembros activos a evaluar hoy (corte = 2026-10-31)
-- ---------------------------------------------------------------------
CREATE TABLE miembros_evaluar AS
SELECT m.id_miembro,
       CONCAT(m.nombre, ' ', m.apellido)                                 AS nombre_completo,
       DATE('2026-10-31')                                                AS fecha_corte,
       m.genero,
       m.edad,
       m.canal_registro,
       p.nombre_plan,
       s.nombre_sucursal,
       DATEDIFF('2026-10-31', m.fecha_registro)                          AS antiguedad_dias,
       COALESCE(a.visitas_30d, 0)                                        AS visitas_30d,
       COALESCE(a.visitas_30d, 0) - COALESCE(a.visitas_30d_previas, 0)   AS cambio_visitas,
       ROUND(COALESCE(a.total_visitas, 0)
             / (DATEDIFF('2026-10-31', m.fecha_registro) / 7), 2)        AS visitas_semana,
       COALESCE(DATEDIFF('2026-10-31', a.ultima_visita),
                DATEDIFF('2026-10-31', m.fecha_registro))                AS dias_sin_visita,
       CASE WHEN COALESCE(a.total_visitas, 0) = 0 THEN 0
            ELSE ROUND(a.visitas_clase / a.total_visitas, 3) END         AS pct_clase_grupal,
       CASE WHEN COALESCE(g.pagos_total, 0) = 0 THEN 0
            ELSE ROUND(g.pagos_atrasados / g.pagos_total, 3) END         AS pct_pagos_atrasados
FROM miembros m
JOIN planes p     ON p.id_plan = m.id_plan
JOIN sucursales s ON s.id_sucursal = m.id_sucursal
LEFT JOIN (SELECT id_miembro,
                  COUNT(*)                                                    AS total_visitas,
                  SUM(fecha >  DATE_SUB('2026-10-31', INTERVAL 30 DAY))       AS visitas_30d,
                  SUM(fecha <= DATE_SUB('2026-10-31', INTERVAL 30 DAY)
                      AND fecha > DATE_SUB('2026-10-31', INTERVAL 60 DAY))    AS visitas_30d_previas,
                  MAX(fecha)                                                  AS ultima_visita,
                  SUM(es_clase_grupal)                                        AS visitas_clase
           FROM asistencias GROUP BY id_miembro) a ON a.id_miembro = m.id_miembro
LEFT JOIN (SELECT id_miembro, COUNT(*) AS pagos_total, SUM(pago_con_problema) AS pagos_atrasados
           FROM pagos GROUP BY id_miembro) g ON g.id_miembro = m.id_miembro
WHERE m.churn = 0
  AND DATEDIFF('2026-10-31', m.fecha_registro) >= 30;

ALTER TABLE miembros_evaluar ADD PRIMARY KEY (id_miembro);

SELECT conjunto, churn, COUNT(*) AS miembros
FROM modelo_entrenamiento GROUP BY conjunto, churn ORDER BY conjunto, churn;
SELECT COUNT(*) AS miembros_activos_a_evaluar FROM miembros_evaluar;
