"""Macht aus der offiziellen BLS-4.0-Tabelle (blsdb.de, CC BY 4.0, Max Rubner-Institut) die kompakte Datei der App.
Aufruf: python3 tools/bls_convert.py BLS_4_0_Daten_2025_DE.xlsx Sources/Resources/bls.tsv"""
import sys, openpyxl

# id in der App: (BLS-Spalten, Faktor in die Einheit der App)
MAP = [("kcal", ["ENERCC"], 1), ("protein", ["PROT625"], 1), ("carbs", ["CHO"], 1), ("fat", ["FAT"], 1),
       ("a", ["VITAA"], 1), ("b1", ["THIA"], 1), ("b2", ["RIBF"], 1), ("b3", ["NIAEQ"], 1), ("b5", ["PANTAC"], 1), ("b6", ["VITB6"], .001),
       ("b7", ["BIOT"], 1), ("b9", ["FOL"], 1), ("b12", ["VITB12"], 1), ("c", ["VITC"], 1), ("d", ["VITD"], 1), ("e", ["VITE"], 1), ("k", ["VITK"], 1),
       ("ca", ["CA"], 1), ("mg", ["MG"], 1), ("ka", ["K"], 1), ("na", ["NA"], 1), ("p", ["P"], 1), ("cl", ["CLD"], 1),
       ("fe", ["FE"], 1), ("zn", ["ZN"], 1), ("mn", ["MN"], .001), ("cu", ["CU"], .001), ("i", ["ID"], 1), ("cr", ["CR"], 1), ("mo", ["MO"], 1), ("fl", ["FD"], .001),
       ("fiber", ["FIBT"], 1), ("epadha", ["F20:5CN3", "F22:6CN3"], 1000), ("ala", ["F18:3CN3"], 1), ("satfat", ["FASAT"], 1), ("sugar", ["SUGAR"], 1), ("alc", ["ALC"], 1)]

def num(v):
    # Spuren und Werte unter der Nachweisgrenze zählen als 0.
    return float(v) if isinstance(v, (int, float)) else 0.0

ws = openpyxl.load_workbook(sys.argv[1], read_only=True).worksheets[0]
rows = ws.iter_rows(values_only=True)
head = {}
for i, h in enumerate(next(rows)):
    if i >= 3 and h and "[" in h: head[h.split()[0]] = i
n = 0
with open(sys.argv[2], "w", encoding="utf-8") as f:
    f.write("code\tname\t" + "\t".join(m[0] for m in MAP) + "\n")
    for r in rows:
        if not r[0]: continue
        vals = []
        for _, cols, k in MAP:
            v = sum(num(r[head[c]]) for c in cols) * k
            vals.append("" if v == 0 else f"{v:.4g}")
        f.write(f"{r[0]}\t{' '.join(str(r[1]).split())}\t" + "\t".join(vals) + "\n"); n += 1
print(n, "Lebensmittel")
