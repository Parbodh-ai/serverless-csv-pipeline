import html
import json
import os
import socket
from decimal import Decimal

import boto3
import psycopg
from fastapi import FastAPI
from fastapi.responses import HTMLResponse

# same trick as the lambdas: endpoint only set locally, real AWS leaves it empty
ENDPOINT = os.environ.get("LOCAL_ENDPOINT") or None
TABLE_NAME = os.environ.get("TABLE_NAME", "file_reports")

table = boto3.resource("dynamodb", endpoint_url=ENDPOINT).Table(TABLE_NAME)
secrets = boto3.client("secretsmanager", endpoint_url=ENDPOINT)
DB_SECRET_ID = os.environ.get("DB_SECRET_ID")
_db_conf = None  # cached after first read, like the admin token in the api lambda


def db_conf():
    global _db_conf
    if _db_conf is None:
        _db_conf = json.loads(secrets.get_secret_value(SecretId=DB_SECRET_ID)["SecretString"])
    return _db_conf
app = FastAPI(title="csv dashboard")


def to_num(o):
    if isinstance(o, Decimal):
        return int(o) if o == int(o) else float(o)
    return str(o)


def get_reports():
    # scan reads the whole table - fine for a small demo, slow + costly on big tables
    items = table.scan(Limit=100).get("Items", [])
    items.sort(key=lambda i: i.get("processed_at", ""), reverse=True)
    return items


@app.get("/health")
def health():
    # the load balancer will call this every few seconds to check the container is alive
    return {"status": "ok"}


@app.get("/db")
def db_check():
    c = db_conf()
    with psycopg.connect(
        host=c["host"], port=c["port"], dbname=c["dbname"],
        user=c["username"], password=c["password"], connect_timeout=5,
    ) as conn:
        version, db_time = conn.execute("select version(), now()").fetchone()
    return {"connected": True, "postgres": version, "db_time": str(db_time)}

@app.get("/api/reports")
def api_reports():
    items = get_reports()
    for item in items:
        item["columns"] = json.loads(item.get("columns", "{}"))
    return json.loads(json.dumps(items, default=to_num))


@app.get("/", response_class=HTMLResponse)
def home():
    rows = ""
    for item in get_reports():
        cols = json.loads(item.get("columns", "{}"))
        missing = sum(c.get("missing", 0) for c in cols.values())
        # html.escape: file names come from users - never put user text in a page raw (XSS)
        rows += (
            f"<tr><td>{html.escape(str(item['file_name']))}</td>"
            f"<td>{int(item['row_count'])}</td>"
            f"<td>{int(item['column_count'])}</td>"
            f"<td>{missing}</td>"
            f"<td>{html.escape(str(item.get('processed_at', '')))}</td></tr>"
        )
    return f"""<!doctype html>
<html><head><title>CSV reports</title>
<style>
  body {{ font-family: sans-serif; margin: 40px; }}
  table {{ border-collapse: collapse; }}
  td, th {{ border: 1px solid #ccc; padding: 6px 12px; }}
  th {{ background: #f3f3f3; }}
  .foot {{ color: #888; margin-top: 20px; font-size: 13px; }}
</style></head>
<body>
  <h1>CSV data quality reports</h1>
  <table>
    <tr><th>File</th><th>Rows</th><th>Columns</th><th>Missing values</th><th>Processed at</th></tr>
    {rows or '<tr><td colspan="5">no reports yet</td></tr>'}
  </table>
  <p class="foot">served by container: {html.escape(socket.gethostname())}</p>
</body></html>"""