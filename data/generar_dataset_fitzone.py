import numpy as np, pandas as pd, random, os
from datetime import date, timedelta, datetime

rng = np.random.default_rng(7)
random.seed(7)
INI, CORTE = date(2025, 1, 1), date(2026, 10, 31)

suc = pd.DataFrame([
    (1, "FitZone Los Próceres", "Tegucigalpa", date(2023, 3, 1), .26),
    (2, "FitZone Centro", "Tegucigalpa", date(2024, 6, 15), .18),
    (3, "FitZone Circunvalación", "San Pedro Sula", date(2023, 8, 1), .24),
    (4, "FitZone Norte", "San Pedro Sula", date(2024, 11, 1), .17),
    (5, "FitZone La Ceiba", "La Ceiba", date(2025, 2, 1), .15)],
    columns=["id_sucursal", "nombre_sucursal", "ciudad", "fecha_apertura", "peso"])
planes = pd.DataFrame([(1, "Mensual", 900, 1), (2, "Trimestral", 2400, 3), (3, "Anual", 8400, 12), (4, "Estudiante", 650, 1)],
                      columns=["id_plan", "nombre_plan", "precio", "duracion_meses"])
plan_haz = {1: 1.30, 2: 0.90, 3: 0.45, 4: 1.20}

nombres_f = ["María", "Ana", "Gabriela", "Karla", "Sofía", "Daniela", "Lourdes", "Paola", "Claudia", "Andrea", "Fátima", "Alejandra", "Wendy", "Nicole", "Lesly", "Valeria", "Ingrid"]
nombres_m = ["Carlos", "José", "Luis", "Jorge", "Mario", "Ricardo", "Fernando", "Óscar", "Héctor", "Roberto", "Juan", "Miguel", "Francisco", "Kevin", "Edgardo", "Allan", "Josué"]
apellidos = ["López", "Martínez", "Hernández", "Rodríguez", "Mejía", "Flores", "Reyes", "Zelaya", "Castillo", "Murillo", "Fúnez", "Ramírez", "Cruz", "Aguilar", "Ortez", "Banegas", "Pineda", "Euceda", "Sierra", "Andino", "Cálix", "Paz"]

def rdate(a, b): return a + timedelta(days=int(rng.integers(0, (b - a).days + 1)))

N = 2000
M, A, P = [], [], []
aid = pid = 1
for mid in range(1, N + 1):
    s = int(rng.choice(suc.id_sucursal, p=suc.peso))
    apert = suc.loc[suc.id_sucursal == s, "fecha_apertura"].iloc[0]
    reg = rdate(max(INI, apert), date(2026, 8, 31))
    gen = "F" if rng.random() < .47 else "M"
    edad = int(np.clip(rng.normal(30, 9), 16, 66))
    nac = date(reg.year - edad, 1, 1) + timedelta(days=int(rng.integers(0, 365)))
    plan = int(rng.choice([1, 2, 3, 4], p=[.45, .22, .15, .18]))
    if plan == 4 and edad > 25: plan = 1
    canal = rng.choice(["App", "Recepción", "Web"], p=[.5, .35, .15])
    e = rng.beta(2, 2.2)
    pclase = rng.beta(1.6, 3.0)
    lam = 0.4 + 4.0 * e
    haz = (0.012 + 0.10 * (1 - e) ** 2) * plan_haz[plan] * (0.85 if canal == "App" else 1) \
          * (1.15 if edad < 22 else 1) * (1 - 0.45 * pclase)
    # churn mensual
    baja = None
    d = reg
    while d < CORTE:
        if rng.random() < haz:
            baja = min(d + timedelta(days=int(rng.integers(5, 30))), CORTE - timedelta(days=1))
            break
        d += timedelta(days=30)
    fin = baja or CORTE
    # asistencias por semana
    w = reg
    while w < fin:
        weeks_to = (fin - w).days / 7
        l = lam * (1.2 if (w - reg).days < 28 else 1)
        if baja and weeks_to < 6: l *= max(0.05, weeks_to / 6) ** 1.3
        for _ in range(rng.poisson(l)):
            f = w + timedelta(days=int(rng.integers(0, 7)))
            if f >= fin: continue
            h = int(np.clip(rng.choice([6, 7, 12, 17, 18, 19, 20]) + rng.integers(-1, 2), 5, 21))
            act = "Clase grupal" if rng.random() < pclase else ("Pesas" if rng.random() < .62 else "Cardio")
            dur = int(np.clip(rng.normal(55 if act == "Clase grupal" else 68, 18), 15, 180))
            A.append((aid, mid, s, f, f"{h:02d}:{int(rng.integers(0, 60)):02d}", dur, act)); aid += 1
        w += timedelta(days=7)
    # pagos
    pr, dm = planes.loc[planes.id_plan == plan, ["precio", "duracion_meses"]].iloc[0]
    f = reg
    while f < fin:
        near = baja and (baja - f).days < 60
        pa = (0.04 + 0.22 * (1 - e)) * (2.0 if near else 1)
        u = rng.random()
        est = "Rechazado" if u < .02 else ("Atrasado" if u < .02 + pa else "Pagado")
        met = rng.choice(["Tarjeta", "App", "Efectivo", "Transferencia"], p=[.35, .3, .2, .15])
        P.append((pid, mid, f, int(pr), met, est)); pid += 1
        f += timedelta(days=30 * int(dm))
    M.append(dict(id_miembro=mid, nombre=random.choice(nombres_f if gen == "F" else nombres_m),
                  apellido=random.choice(apellidos), genero=gen, fecha_nacimiento=nac,
                  fecha_registro=reg, id_sucursal=s, id_plan=plan, canal_registro=canal,
                  estado="Cancelado" if baja else "Activo", fecha_baja=baja))

Mi = pd.DataFrame(M)
As = pd.DataFrame(A, columns=["id_asistencia", "id_miembro", "id_sucursal", "fecha", "hora_entrada", "duracion_min", "tipo_actividad"])
Pa = pd.DataFrame(P, columns=["id_pago", "id_miembro", "fecha_pago", "monto", "metodo_pago", "estado_pago"])
print("churn", (Mi.estado == "Cancelado").mean(), len(Mi), len(As), len(Pa))

# ================= ERRORES =================
Mi["fecha_nacimiento"] = Mi.fecha_nacimiento.astype(object)
for i in rng.choice(Mi.index, 220, replace=False):
    Mi.at[i, "genero"] = random.choice(["Masculino", "masc", "m", "M "] if Mi.at[i, "genero"] == "M" else ["Femenino", "fem", "f", "F "])
for i in rng.choice(Mi.index, 160, replace=False):
    Mi.at[i, "canal_registro"] = {"App": random.choice(["app", "APP", "App móvil"]), "Recepción": random.choice(["Recepcion", "recepción", "RECEPCION"]), "Web": random.choice(["web", "WEB"])}[Mi.at[i, "canal_registro"]]
for i in rng.choice(Mi.index, 26, replace=False): Mi.at[i, "fecha_nacimiento"] = None
for i in rng.choice(Mi.index, 9, replace=False):
    Mi.at[i, "fecha_nacimiento"] = random.choice([date(1900, 1, 1), date(2019, 5, 10), date(2016, 3, 2), date(1925, 7, 7)])
Mi = pd.concat([Mi, Mi.loc[rng.choice(Mi.index, 35, replace=False)]]).sort_values("id_miembro", kind="stable").reset_index(drop=True)

As = As.astype({"duracion_min": object})
for i in rng.choice(As.index, 25, replace=False): As.at[i, "duracion_min"] = 0
for i in rng.choice(As.index, 18, replace=False): As.at[i, "duracion_min"] = int(rng.integers(400, 900))
# asistencias antes del registro (error de fecha)
reg_map = dict(zip(Mi.id_miembro, Mi.fecha_registro))
for i in rng.choice(As.index, 30, replace=False):
    As.at[i, "fecha"] = reg_map[As.at[i, "id_miembro"]] - timedelta(days=int(rng.integers(20, 200)))
orf = As.sample(20, random_state=1).copy(); orf["id_miembro"] = rng.integers(2500, 2600, 20)
orf["id_asistencia"] = range(As.id_asistencia.max() + 1, As.id_asistencia.max() + 21)
As = pd.concat([As, orf, As.sample(150, random_state=2)]).sort_values("id_asistencia", kind="stable").reset_index(drop=True)

Pa = Pa.astype({"monto": object, "metodo_pago": object})
for i in rng.choice(Pa.index, int(len(Pa) * .05), replace=False):
    v = Pa.at[i, "monto"]; Pa.at[i, "monto"] = random.choice([f"L. {v:,}", f"L {v}", f"{v:,}"])
for i in rng.choice(Pa.index, 300, replace=False):
    Pa.at[i, "estado_pago"] = random.choice([Pa.at[i, "estado_pago"].lower(), Pa.at[i, "estado_pago"].upper(), Pa.at[i, "estado_pago"] + " "])
for i in rng.choice(Pa.index, 90, replace=False): Pa.at[i, "metodo_pago"] = None

S = suc.drop(columns="peso").copy()
S.loc[3, "ciudad"] = "SPS"; S.loc[1, "ciudad"] = "tegucigalpa "

os.makedirs("/home/claude/out", exist_ok=True)
with pd.ExcelWriter("/home/claude/out/FitZone_HN_dataset_crudo.xlsx", engine="openpyxl") as w:
    Mi.to_excel(w, sheet_name="miembros", index=False)
    As.to_excel(w, sheet_name="asistencias", index=False)
    Pa.to_excel(w, sheet_name="pagos", index=False)
    planes.to_excel(w, sheet_name="planes", index=False)
    S.to_excel(w, sheet_name="sucursales", index=False)
print(len(Mi), len(As), len(Pa))
