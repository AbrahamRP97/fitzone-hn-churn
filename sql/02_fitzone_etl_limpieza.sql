-- =====================================================================
-- FitZone HN - ETL y limpieza (Ciencia de Datos II)
-- Origen : base fitzone_raw  (datos crudos de la app)
-- Destino: base fitzone_dw   (datos limpios + tabla analítica)
-- Fecha de corte del análisis: 2026-10-31
-- =====================================================================
SET NAMES utf8mb4;
SET SQL_SAFE_UPDATES = 0;          -- permite UPDATE sin llave en el WHERE

DROP DATABASE IF EXISTS fitzone_dw;
CREATE DATABASE fitzone_dw CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE fitzone_dw;

-- ---------------------------------------------------------------------
-- 1. SUCURSALES: estandarizar la ciudad ("SPS", "tegucigalpa ")
-- ---------------------------------------------------------------------
CREATE TABLE sucursales AS
SELECT id_sucursal,
       nombre_sucursal,
       CASE
         WHEN UPPER(TRIM(ciudad)) IN ('SPS', 'S.P.S.', 'SAN PEDRO SULA') THEN 'San Pedro Sula'
         WHEN UPPER(TRIM(ciudad)) IN ('TGU', 'TEGUS', 'TEGUCIGALPA')     THEN 'Tegucigalpa'
         WHEN UPPER(TRIM(ciudad)) = 'LA CEIBA'                           THEN 'La Ceiba'
         ELSE TRIM(ciudad)
       END AS ciudad,
       fecha_apertura
FROM fitzone_raw.sucursales;
ALTER TABLE sucursales ADD PRIMARY KEY (id_sucursal);

-- ---------------------------------------------------------------------
-- 2. PLANES: catálogo sin errores, solo se copia
-- ---------------------------------------------------------------------
CREATE TABLE planes AS SELECT * FROM fitzone_raw.planes;
ALTER TABLE planes ADD PRIMARY KEY (id_plan);

-- ---------------------------------------------------------------------
-- 3. MIEMBROS
--    3.1 quitar duplicados (DISTINCT)
--    3.2 genero -> F / M ; canal_registro -> App / Recepción / Web
-- ---------------------------------------------------------------------
CREATE TABLE miembros AS
SELECT DISTINCT
       id_miembro,
       nombre,
       apellido,
       LEFT(UPPER(TRIM(genero)), 1) AS genero,
       fecha_nacimiento,
       fecha_registro,
       id_sucursal,
       id_plan,
       CASE
         WHEN UPPER(TRIM(canal_registro)) LIKE 'APP%'   THEN 'App'
         WHEN UPPER(TRIM(canal_registro)) LIKE 'RECEP%' THEN 'Recepción'
         WHEN UPPER(TRIM(canal_registro)) LIKE 'WEB%'   THEN 'Web'
         ELSE TRIM(canal_registro)
       END AS canal_registro,
       estado,
       fecha_baja
FROM fitzone_raw.miembros;
ALTER TABLE miembros ADD PRIMARY KEY (id_miembro);

--    3.3 edad a la fecha de corte; vacía o fuera de 14-80 años -> mediana
ALTER TABLE miembros ADD COLUMN edad INT;
UPDATE miembros SET edad = TIMESTAMPDIFF(YEAR, fecha_nacimiento, '2026-10-31');

SET @mediana_edad = (
  SELECT ROUND(AVG(edad))
  FROM (SELECT edad,
               ROW_NUMBER() OVER (ORDER BY edad) AS fila,
               COUNT(*)     OVER ()              AS total
        FROM miembros
        WHERE edad BETWEEN 14 AND 80) t
  WHERE fila IN (FLOOR((total + 1) / 2), CEIL((total + 1) / 2))
);
UPDATE miembros SET edad = @mediana_edad
WHERE edad IS NULL OR edad < 14 OR edad > 80;

--    3.4 columnas derivadas
ALTER TABLE miembros
  ADD COLUMN fecha_referencia DATE,
  ADD COLUMN antiguedad_dias  INT,
  ADD COLUMN churn            TINYINT;
UPDATE miembros
SET fecha_referencia = COALESCE(fecha_baja, '2026-10-31'),
    antiguedad_dias  = DATEDIFF(COALESCE(fecha_baja, '2026-10-31'), fecha_registro),
    churn            = CASE WHEN estado = 'Cancelado' THEN 1 ELSE 0 END;

-- ---------------------------------------------------------------------
-- 4. ASISTENCIAS
--    4.1 quitar duplicados          4.2 quitar check-ins huérfanos (JOIN)
--    4.3 fecha entre registro y referencia
--    4.4 duración válida: 10 a 240 minutos
-- ---------------------------------------------------------------------
CREATE TABLE asistencias AS
SELECT a.id_asistencia,
       a.id_miembro,
       a.id_sucursal,
       a.fecha,
       a.hora_entrada,
       CAST(LEFT(a.hora_entrada, 2) AS UNSIGNED) AS hora,
       a.duracion_min,
       a.tipo_actividad,
       CASE WHEN a.fecha > DATE_SUB(m.fecha_referencia, INTERVAL 30 DAY) THEN 1 ELSE 0 END AS en_ultimos_30d,
       CASE WHEN a.tipo_actividad = 'Clase grupal' THEN 1 ELSE 0 END AS es_clase_grupal
FROM (SELECT DISTINCT * FROM fitzone_raw.asistencias) a
JOIN miembros m ON m.id_miembro = a.id_miembro
WHERE a.fecha >= m.fecha_registro
  AND a.fecha <= m.fecha_referencia
  AND a.duracion_min BETWEEN 10 AND 240;
ALTER TABLE asistencias ADD PRIMARY KEY (id_asistencia);
CREATE INDEX ix_asist_miembro ON asistencias (id_miembro);

-- ---------------------------------------------------------------------
-- 5. PAGOS
--    5.1 monto texto -> número ("L. 2,400" -> 2400)
--    5.2 estado_pago -> Pagado / Atrasado / Rechazado
--    5.3 metodo_pago vacío -> 'No especificado'
-- ---------------------------------------------------------------------
CREATE TABLE pagos AS
SELECT id_pago,
       id_miembro,
       fecha_pago,
       CAST(REPLACE(REPLACE(REPLACE(REPLACE(monto, 'L.', ''), 'L', ''), ',', ''), ' ', '') AS DECIMAL(10,2)) AS monto,
       COALESCE(metodo_pago, 'No especificado') AS metodo_pago,
       CASE UPPER(TRIM(estado_pago))
         WHEN 'PAGADO'    THEN 'Pagado'
         WHEN 'ATRASADO'  THEN 'Atrasado'
         WHEN 'RECHAZADO' THEN 'Rechazado'
       END AS estado_pago
FROM fitzone_raw.pagos;
ALTER TABLE pagos ADD PRIMARY KEY (id_pago);
ALTER TABLE pagos ADD COLUMN pago_con_problema TINYINT;
UPDATE pagos SET pago_con_problema = CASE WHEN estado_pago IN ('Atrasado', 'Rechazado') THEN 1 ELSE 0 END;
CREATE INDEX ix_pagos_miembro ON pagos (id_miembro);

-- ---------------------------------------------------------------------
-- 6. TABLA ANALÍTICA: un registro por miembro (entrada del EDA y del modelo)
-- ---------------------------------------------------------------------
CREATE TABLE miembros_modelo AS
SELECT m.id_miembro,
       m.genero,
       m.edad,
       CASE WHEN m.edad <= 21 THEN '1. 21 o menos'
            WHEN m.edad <= 30 THEN '2. 22-30'
            WHEN m.edad <= 40 THEN '3. 31-40'
            ELSE '4. 41 o más' END                                   AS rango_edad,
       m.canal_registro,
       p.nombre_plan,
       s.nombre_sucursal,
       s.ciudad,
       m.fecha_registro,
       m.fecha_referencia,
       m.antiguedad_dias,
       COALESCE(a.total_visitas, 0)                                   AS total_visitas,
       COALESCE(a.visitas_30d, 0)                                     AS visitas_30d,
       ROUND(COALESCE(a.total_visitas, 0) / (m.antiguedad_dias / 7), 2) AS visitas_semana,
       COALESCE(DATEDIFF(m.fecha_referencia, a.ultima_visita), m.antiguedad_dias) AS dias_sin_visita,
       ROUND(a.duracion_prom, 1)                                      AS duracion_prom,
       CASE WHEN COALESCE(a.total_visitas, 0) = 0 THEN 0
            ELSE ROUND(a.visitas_clase / a.total_visitas, 3) END      AS pct_clase_grupal,
       COALESCE(g.pagos_total, 0)                                     AS pagos_total,
       COALESCE(g.pagos_atrasados, 0)                                 AS pagos_atrasados,
       CASE WHEN COALESCE(g.pagos_total, 0) = 0 THEN 0
            ELSE ROUND(g.pagos_atrasados / g.pagos_total, 3) END      AS pct_pagos_atrasados,
       m.churn
FROM miembros m
JOIN planes p     ON p.id_plan = m.id_plan
JOIN sucursales s ON s.id_sucursal = m.id_sucursal
LEFT JOIN (SELECT id_miembro,
                  COUNT(*)             AS total_visitas,
                  SUM(en_ultimos_30d)  AS visitas_30d,
                  MAX(fecha)           AS ultima_visita,
                  AVG(duracion_min)    AS duracion_prom,
                  SUM(es_clase_grupal) AS visitas_clase
           FROM asistencias GROUP BY id_miembro) a ON a.id_miembro = m.id_miembro
LEFT JOIN (SELECT id_miembro,
                  COUNT(*)               AS pagos_total,
                  SUM(pago_con_problema) AS pagos_atrasados
           FROM pagos GROUP BY id_miembro) g ON g.id_miembro = m.id_miembro;
ALTER TABLE miembros_modelo ADD PRIMARY KEY (id_miembro);

--    rangos para el EDA
ALTER TABLE miembros_modelo
  ADD COLUMN rango_visitas_semana  VARCHAR(20),
  ADD COLUMN rango_dias_sin_visita VARCHAR(20),
  ADD COLUMN rango_pagos_atrasados VARCHAR(20),
  ADD COLUMN rango_clase_grupal    VARCHAR(20);
UPDATE miembros_modelo SET
  rango_visitas_semana  = CASE WHEN visitas_semana < 1 THEN '1. Menos de 1'
                               WHEN visitas_semana < 2 THEN '2. 1 a 2'
                               WHEN visitas_semana < 3 THEN '3. 2 a 3'
                               ELSE '4. 3 o más' END,
  rango_dias_sin_visita = CASE WHEN dias_sin_visita <= 7  THEN '1. 0-7 días'
                               WHEN dias_sin_visita <= 14 THEN '2. 8-14 días'
                               WHEN dias_sin_visita <= 30 THEN '3. 15-30 días'
                               ELSE '4. Más de 30 días' END,
  rango_pagos_atrasados = CASE WHEN pct_pagos_atrasados = 0    THEN '1. 0%'
                               WHEN pct_pagos_atrasados <= 0.25 THEN '2. Hasta 25%'
                               WHEN pct_pagos_atrasados <= 0.5  THEN '3. 25% a 50%'
                               ELSE '4. Más de 50%' END,
  rango_clase_grupal    = CASE WHEN pct_clase_grupal < 0.2 THEN '1. Menos de 20%'
                               WHEN pct_clase_grupal < 0.4 THEN '2. 20% a 40%'
                               ELSE '3. 40% o más' END;

-- ---------------------------------------------------------------------
-- 7. LLAVES FORÁNEAS (para ver las relaciones en el diagrama EER)
-- ---------------------------------------------------------------------
ALTER TABLE miembros        ADD CONSTRAINT fk_miembros_plan      FOREIGN KEY (id_plan)     REFERENCES planes (id_plan);
ALTER TABLE miembros        ADD CONSTRAINT fk_miembros_sucursal  FOREIGN KEY (id_sucursal) REFERENCES sucursales (id_sucursal);
ALTER TABLE asistencias     ADD CONSTRAINT fk_asist_miembro      FOREIGN KEY (id_miembro)  REFERENCES miembros (id_miembro);
ALTER TABLE asistencias     ADD CONSTRAINT fk_asist_sucursal     FOREIGN KEY (id_sucursal) REFERENCES sucursales (id_sucursal);
ALTER TABLE pagos           ADD CONSTRAINT fk_pagos_miembro      FOREIGN KEY (id_miembro)  REFERENCES miembros (id_miembro);
ALTER TABLE miembros_modelo ADD CONSTRAINT fk_modelo_miembro     FOREIGN KEY (id_miembro)  REFERENCES miembros (id_miembro);

SELECT 'ETL terminado' AS mensaje,
       (SELECT COUNT(*) FROM miembros_modelo) AS miembros_modelo,
       (SELECT COUNT(*) FROM asistencias)     AS asistencias,
       (SELECT COUNT(*) FROM pagos)           AS pagos;
