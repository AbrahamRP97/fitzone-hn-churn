FitZone HN - Alerta temprana de deserción de miembros

Proyecto Final de Ciencia de Datos II, Ing. Naomy Ríos. Abraham Rivera, 61911005.

FitZone HN es una cadena ficticia de gimnasios con una app móvil. El proyecto predice qué miembros van a cancelar su membresía con 30 días de anticipación, para contactarlos antes de que se vayan. Todos los datos son simulados.

Proceso: los datos crudos se cargan y se limpian con SQL en MySQL. El análisis exploratorio y el modelo se hacen en KNIME. Se compararon regresión logística y Random Forest; se eligió la regresión logística (AUC 0.741, recall 62.3%). El riesgo de cada miembro activo se guarda en la tabla riesgo_churn de MySQL.

Contenido del repositorio:

data: dataset crudo en Excel y script que lo generó.

sql: scripts 01 a 04 (carga de datos crudos, ETL y limpieza, consultas de verificación y EDA, dataset del modelo).

knime: workflow FitZoneHN_Final.knwf.

python: script opcional para validar el modelo con scikit-learn.

resultados: métricas, curva de captura, escenarios de valor y riesgo actual.

docs: documento final en PDF.

Cómo ejecutarlo: con MySQL encendido, cargar en orden los scripts 01, 02 y 04 de la carpeta sql (por ejemplo: mysql -u root < sql/01_fitzone_raw.sql). Luego importar knime/FitZoneHN_Final.knwf en KNIME, hacer Reset al nodo MySQL Connector y ejecutar todo con Shift + F7.