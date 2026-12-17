"""Charts for the README.

Reads from the database with psql (connection via the usual PGHOST/PGPORT/PGUSER env vars)
and saves PNGs to images/.  Usage:  python scripts/make_charts.py
"""
import io
import os
import subprocess

import matplotlib.pyplot as plt
import pandas as pd

DB = os.environ.get("PGDATABASE", "pharmacy_portfolio")
OUT = os.path.join(os.path.dirname(__file__), "..", "images")

BLUE, ORANGE = "#257de0", "#f47230"
INK, INK2, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"


def query(sql):
    env = dict(os.environ, PGOPTIONS="-c search_path=pharmacy")
    res = subprocess.run(["psql", "-d", DB, "--csv", "-c", sql],
                         capture_output=True, text=True, check=True, env=env)
    return pd.read_csv(io.StringIO(res.stdout))


def style(ax, title, subtitle):
    ax.set_title(title, loc="left", fontsize=13, color=INK, pad=22, fontweight="bold")
    ax.text(0, 1.02, subtitle, transform=ax.transAxes, fontsize=9.5, color=INK2)
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color(AXIS)
    ax.tick_params(colors=INK2, labelsize=9, length=0)
    ax.grid(axis="y", color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)


def save(fig, name):
    os.makedirs(OUT, exist_ok=True)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, name), dpi=150, facecolor="white")
    plt.close(fig)
    print("saved", name)


# 1. monthly revenue, 2024 vs 2025
df = query("""
    select extract(year from order_date)::int as yr, extract(month from order_date)::int as m,
           sum(revenue) as revenue
    from pharmacy.v_order_lines group by 1, 2 order by 1, 2""")
fig, ax = plt.subplots(figsize=(8, 4))
months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
for yr, color in ((2024, BLUE), (2025, ORANGE)):
    d = df[df.yr == yr]
    ax.plot(d.m, d.revenue / 1000, color=color, linewidth=2, marker="o", markersize=4)
    ax.text(12.25, d.revenue.iloc[-1] / 1000, str(yr), color=INK, va="center", fontsize=10)
ax.set_xticks(range(1, 13), months)
ax.set_xlim(0.7, 12.9)
ax.set_ylim(0, None)
ax.set_ylabel("revenue, EUR thousands", color=INK2, fontsize=9)
style(ax, "Monthly revenue", "Peaks in December-January (flu season) and July-August (coastal stores)")
save(fig, "monthly_revenue.png")

# 2. seasonality of respiratory + antibiotics
df = query("""
    select extract(month from order_date)::int as m,
           100 * sum(revenue) filter (where category_name in ('Respiratory system','Anti-infectives (systemic)'))
               / sum(revenue) as share
    from pharmacy.v_order_lines group by 1 order by 1""")
fig, ax = plt.subplots(figsize=(8, 3.6))
ax.bar(df.m, df.share, color=BLUE, width=0.7)
for m, s in zip(df.m, df.share):
    if m in (1, 7):
        ax.text(m, s + 1, f"{s:.0f}%", ha="center", fontsize=9, color=INK)
ax.set_xticks(range(1, 13), months)
ax.set_ylim(0, 52)
ax.set_ylabel("% of monthly revenue", color=INK2, fontsize=9)
style(ax, "Respiratory and antibiotic products, share of sales",
      "Three times higher in winter than in summer - matters for stock planning")
save(fig, "seasonality.png")

# 3. adherence (PDC) by medicine
with open(os.path.join(os.path.dirname(__file__), "pdc_by_product.sql")) as f:
    df = query(f.read())
df = df.sort_values("avg_pdc")
fig, ax = plt.subplots(figsize=(8, 4))
ax.barh(df["product_name"], df["avg_pdc"], color=BLUE, height=0.6)
ax.axvline(80, color=INK2, linestyle="--", linewidth=1)
ax.text(81, 0, "80% target", color=INK2, fontsize=9, va="center")
for i, (v, n) in enumerate(zip(df["avg_pdc"], df["patients"])):
    ax.text(v - 1, i, f"{v:.0f}%  (n={n})", va="center", ha="right", color="white", fontsize=8.5)
ax.set_xlim(0, 100)
ax.set_xlabel("average PDC, %", color=INK2, fontsize=9)
style(ax, "Medication adherence by chronic medicine",
      "Average proportion of days covered - every medicine is below the 80% target")
ax.grid(axis="y", visible=False)
ax.grid(axis="x", color=GRID, linewidth=0.8)
save(fig, "adherence.png")
