"""
FitZone HN - Validación del modelo de deserción en Python (réplica del workflow de KNIME).

Lee las tablas modelo_entrenamiento y miembros_evaluar de MySQL (base fitzone_dw),
entrena una regresión logística y un Random Forest con la misma partición fija
(columna `conjunto`) y muestra las métricas en el conjunto de prueba con umbral 0.35.

Uso:
    pip install -r requirements.txt
    python validar_modelo.py
"""
import warnings

import pandas as pd
import pymysql
from sklearn.ensemble import RandomForestClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (accuracy_score, confusion_matrix, f1_score,
                             precision_score, recall_score, roc_auc_score)

CONEXION = dict(host="localhost", port=3306, user="root", password="", database="fitzone_dw", charset="utf8mb4")
warnings.filterwarnings("ignore")
UMBRAL = 0.35
NUMERICAS = ["antiguedad_dias", "visitas_30d", "cambio_visitas", "visitas_semana",
             "dias_sin_visita", "pct_clase_grupal", "pct_pagos_atrasados"]
CATEGORICAS = ["nombre_plan", "canal_registro"]


def preparar(df):
    x = pd.get_dummies(df[NUMERICAS + CATEGORICAS], columns=CATEGORICAS, dtype=float)
    x[NUMERICAS] = x[NUMERICAS].astype(float)
    return x.drop(columns=["nombre_plan_Anual", "canal_registro_App"])


def reportar(nombre, y, prob):
    pred = (prob >= UMBRAL).astype(int)
    tn, fp, fn, tp = confusion_matrix(y, pred).ravel()
    print(f"\n{nombre} (umbral {UMBRAL})")
    print(f"  AUC        {roc_auc_score(y, prob):.3f}")
    print(f"  Recall     {recall_score(y, pred):.3f}")
    print(f"  Precisión  {precision_score(y, pred):.3f}")
    print(f"  F1         {f1_score(y, pred):.3f}")
    print(f"  Exactitud  {accuracy_score(y, pred):.3f}")
    print(f"  TP={tp} FP={fp} FN={fn} TN={tn}")


def main():
    con = pymysql.connect(**CONEXION)
    datos = pd.read_sql("SELECT * FROM modelo_entrenamiento", con)
    activos = pd.read_sql("SELECT * FROM miembros_evaluar", con)
    con.close()

    ent = datos[datos.conjunto == "entrenamiento"]
    pru = datos[datos.conjunto == "prueba"]
    x_ent, x_pru = preparar(ent), preparar(pru)

    logistica = LogisticRegression(C=float("inf"), max_iter=20000, tol=1e-10).fit(x_ent, ent.churn)
    reportar("Regresión logística", pru.churn, logistica.predict_proba(x_pru)[:, 1])

    bosque = RandomForestClassifier(n_estimators=100, min_samples_leaf=5, random_state=1).fit(x_ent, ent.churn)
    reportar("Random Forest", pru.churn, bosque.predict_proba(x_pru)[:, 1])

    print("\nCoeficientes de la regresión logística:")
    print(pd.Series(logistica.coef_[0], index=x_ent.columns).round(4).to_string())

    prob = logistica.predict_proba(preparar(activos)[x_ent.columns])[:, 1]
    activos["nivel_riesgo"] = pd.cut(prob, [-1, 0.40, 0.50, 2], right=False, labels=["Bajo", "Medio", "Alto"])
    activos["prob_desercion"] = prob.round(3)
    print("\nMiembros activos por nivel de riesgo:")
    print(activos.nivel_riesgo.value_counts().to_string())


if __name__ == "__main__":
    main()
