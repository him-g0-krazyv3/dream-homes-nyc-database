"""Creates our 3 Metabase dashboards through the Metabase API.
Run from the final folder after Metabase is running and the database is loaded:
    pip install requests
    MB_EMAIL=you@example.com MB_PASSWORD=yourMetabasePassword DB_PASSWORD=metabase_app_password python3 tools/build_metabase.py
Settings (environment variables): MB_URL (default http://localhost:3000), MB_EMAIL, MB_PASSWORD
(your Metabase admin login), DB_HOST (localhost; use host.docker.internal if Metabase runs in Docker),
DB_PORT (5432), DB_NAME (dream_homes), DB_USER (metabase_app), DB_PASSWORD."""
import re, json, uuid, os, requests

HERE = os.path.dirname(os.path.abspath(__file__))
FINAL = os.path.dirname(HERE)
ROOT = os.path.dirname(FINAL)
E = os.environ.get
MB = E("MB_URL", "http://localhost:3000")
S = requests.Session()
props = S.get(MB + "/api/session/properties").json()
if props.get("setup-token") and not props.get("has-user-setup"):
    S.post(MB + "/api/setup", json={
        "token": props["setup-token"],
        "user": {"first_name": "Dream", "last_name": "Homes", "email": E("MB_EMAIL"),
                 "password": E("MB_PASSWORD"), "site_name": "Dream Homes NYC"},
        "prefs": {"site_name": "Dream Homes NYC", "allow_tracking": False},
    }).raise_for_status()
r = S.post(MB + "/api/session", json={"username": E("MB_EMAIL"), "password": E("MB_PASSWORD")})
r.raise_for_status()
S.headers["X-Metabase-Session"] = r.json()["id"]

dbs = S.get(MB + "/api/database").json()["data"]
db = next((d for d in dbs if d["name"] == "Dream Homes (PostgreSQL)"), None)
if not db:
    db = S.post(MB + "/api/database", json={
        "engine": "postgres", "name": "Dream Homes (PostgreSQL)",
        "details": {"host": E("DB_HOST", "localhost"), "port": int(E("DB_PORT", "5432")),
                    "dbname": E("DB_NAME", "dream_homes"), "user": E("DB_USER", "metabase_app"),
                    "password": E("DB_PASSWORD"), "ssl": False}}).json()
DB = db["id"]

tiles = open(os.path.join(ROOT, "cp5", "dashboard_tiles.sql")).read()
an = open(os.path.join(FINAL, "sql", "dream_homes_analytics.sql")).read()

def tile(name):
    m = re.search(r"-- @tile %s:.*?\n(.*?)(?=\n-- @tile|\Z)" % name, tiles, re.S)
    return m.group(1).strip().rstrip(";")

def q(n):
    m = re.search(r"-- Q%d:.*?\n(.*?)(?=\n-- Q\d+:|\Z)" % n, an, re.S)
    body = m.group(1)
    body = "\n".join(l for l in body.splitlines() if not l.startswith("-- ")).strip()
    return body.rstrip(";")

def with_office(sql):
    # make the dashboard Office filter drive the p.office param
    return sql.replace("NULL::varchar AS office", "COALESCE([[{{office}},]] NULL)::varchar AS office"), {
        "office": {"id": str(uuid.uuid4()), "name": "office", "display-name": "Office", "type": "text"}}

def card(name, sql, display, viz=None, office=False):
    tags = {}
    if office:
        sql, tags = with_office(sql)
    c = S.post(MB + "/api/card", json={
        "name": name, "display": display, "visualization_settings": viz or {},
        "dataset_query": {"type": "native", "database": DB,
                          "native": {"query": sql, "template-tags": tags}}})
    if c.status_code >= 300:
        raise SystemExit(c.text)
    return c.json()["id"], office

def dashboard(name, desc, layout, office_filter=False):
    d = S.post(MB + "/api/dashboard", json={"name": name, "description": desc}).json()
    params = []
    if office_filter:
        params = [{"id": "p_office", "name": "Office", "slug": "office", "type": "category",
                   "values_source_type": "static-list",
                   "values_source_config": {"values": ["Dream Homes Midtown", "Dream Homes Brooklyn",
                                                       "Dream Homes Queens", "Dream Homes Jersey City",
                                                       "Dream Homes Stamford"]}}]
    dcs = []
    for i, (cid_off, row, col, w, h) in enumerate(layout):
        cid, off = cid_off
        pm = []
        if off and office_filter:
            pm = [{"parameter_id": "p_office", "card_id": cid,
                   "target": ["variable", ["template-tag", "office"]]}]
        dcs.append({"id": -(i + 1), "card_id": cid, "row": row, "col": col,
                    "size_x": w, "size_y": h, "parameter_mappings": pm})
    r = S.put(MB + "/api/dashboard/%d" % d["id"], json={"parameters": params, "dashcards": dcs})
    if r.status_code >= 300:
        raise SystemExit(r.text)
    return d["id"]

money = {"column_settings": {}}
bar = lambda dims, mets, extra=None: {"graph.dimensions": dims, "graph.metrics": mets, **(extra or {})}

# ---- Dashboard 1: Executive overview (reads the nightly materialized views)
k1 = card("Closed deals", tile("kpi_closed_deals"), "scalar", office=True)
k2 = card("Gross commission", tile("kpi_commission"), "scalar",
          {"column_settings": {'["name","total_commission"]': {"number_style": "currency", "currency": "USD", "scale": 1, "compact": True}}}, office=True)
k3 = card("Active listings", tile("kpi_active_listings"), "scalar", office=True)
k4 = card("Avg days on market", tile("kpi_days_on_market"), "scalar", office=True)
pl = card("Profit and loss by office (last 12 months)", tile("pl_by_office"), "bar",
          bar(["office_name"], ["income", "expenses", "net_profit"]), office=True)
tr = card("Closed deals per month by office", tile("trend_12m"), "line",
          bar(["month", "office_name"], ["closed_deals"]), office=True)
lb = card("Agent leaderboard (top 10 by commission)", tile("leaderboard"), "table", office=True)
rt = card("Client rating by office (1 to 5)", tile("ratings"), "bar",
          bar(["office_name"], ["avg_rating"], {"graph.y_axis.max": 5, "graph.y_axis.auto_range": False}), office=True)
d1 = dashboard("1. Executive overview",
               "Board view for the CEO and office managers. Reads the materialized views refreshed nightly at 2 AM. Office filter at the top.",
               [(k1, 0, 0, 6, 3), (k2, 0, 6, 6, 3), (k3, 0, 12, 6, 3), (k4, 0, 18, 6, 3),
                (pl, 3, 0, 12, 6), (tr, 3, 12, 12, 6),
                (lb, 9, 0, 14, 7), (rt, 9, 14, 10, 7)], office_filter=True)

# ---- Dashboard 2: Offices and market (analytical procedures Q1, Q3, Q4, Q11)
c1 = card("Q1. Office profit ranking, Dec 2025 to Nov 2026", q(1), "table")
c3 = card("Q3. Company commission per month with 3-month moving average", q(3), "combo",
          bar(["month"], ["commission", "moving_avg_3m"],
              {"series_settings": {"commission": {"display": "bar"}, "moving_avg_3m": {"display": "line"}}}))
c4 = card("Q4. Median days on market by neighborhood (5+ sales)", q(4), "bar",
          bar(["neighborhood_name"], ["median_dom"]))
c11 = card("Q11. Gross rental yield by neighborhood (yearly rent / sale price per sq ft)", q(11), "bar",
           bar(["neighborhood_name"], ["gross_yield_pct"]))
d2 = dashboard("2. Offices and market",
               "For office managers and the CFO: which offices make money, how the year is trending, and where homes sell slowly or rent well.",
               [(c1, 0, 0, 24, 7), (c3, 7, 0, 24, 6), (c4, 13, 0, 12, 9), (c11, 13, 12, 12, 9)])

# ---- Dashboard 3: Agents, leads and clients (Q2, Q6, Q8, Q12)
c2 = card("Q2. Top 3 agents in each office", q(2), "table")
c6 = card("Q6. Lead source funnel: leads, showings, closed deals", q(6), "bar",
          bar(["source_name"], ["leads", "went_to_showing", "closed_deal"]))
c8 = card("Q8. Marketing cost per lead by channel", q(8), "bar",
          bar(["channel"], ["cost_per_lead"]))
c12 = card("Q12. Agent client ratings (adjusted for review count)", q(12), "table")
d3 = dashboard("3. Agents, leads and clients",
               "For the sales director: who the top agents are, which lead sources and ad channels bring in deals, and how clients rate agents.",
               [(c2, 0, 0, 12, 9), (c12, 0, 12, 12, 9), (c6, 9, 0, 12, 7), (c8, 9, 12, 12, 7)])


print("Dashboards created:", MB + "/dashboard/%d" % d1, MB + "/dashboard/%d" % d2, MB + "/dashboard/%d" % d3)
