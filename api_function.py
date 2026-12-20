import base64
import hmac
import json
import os
import urllib.parse
from decimal import Decimal

import boto3
from botocore.config import Config

ENDPOINT = os.environ.get("LOCAL_ENDPOINT") or None
PUBLIC_ENDPOINT = os.environ.get("PUBLIC_ENDPOINT") or ENDPOINT
ADMIN_SECRET_ID = os.environ.get("ADMIN_SECRET_ID")
BUCKET = os.environ.get("BUCKET", "uploads")

# s3_public = for making upload links that work from MY laptop
# s3 = for the lambda's own calls (like delete) from inside docker
s3_public = boto3.client("s3", endpoint_url=PUBLIC_ENDPOINT,
                         config=Config(signature_version="s3v4", s3={"addressing_style": "path"}))
s3 = boto3.client("s3", endpoint_url=ENDPOINT, config=Config(s3={"addressing_style": "path"}))
table = boto3.resource("dynamodb", endpoint_url=ENDPOINT).Table("file_reports")
secrets = boto3.client("secretsmanager", endpoint_url=ENDPOINT)

# cache the token after the first fetch, so we don't call secrets manager on every request
_admin_token = None


def get_admin_token():
    global _admin_token
    if _admin_token is None:
        resp = secrets.get_secret_value(SecretId=ADMIN_SECRET_ID)
        _admin_token = json.loads(resp["SecretString"])["token"]
        print("loaded admin token from secrets manager")  # never print the token itself
    return _admin_token


def to_json(obj):
    if isinstance(obj, Decimal):
        return int(obj) if obj == int(obj) else float(obj)
    return str(obj)


def respond(status, body):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body, default=to_json),
    }


def lambda_handler(event, context):
    method = event.get("requestContext", {}).get("http", {}).get("method", "")
    path = event.get("rawPath", "")
    print(f"{method} {path}")

    # POST /upload -> temporary upload link
    if method == "POST" and path.endswith("/upload"):
        raw = event.get("body") or "{}"
        if event.get("isBase64Encoded"):
            raw = base64.b64decode(raw).decode("utf-8")
        file_name = json.loads(raw).get("file_name", "")
        if not file_name.endswith(".csv"):
            return respond(400, {"error": "file_name must end with .csv"})
        url = s3_public.generate_presigned_url(
            "put_object", Params={"Bucket": BUCKET, "Key": file_name}, ExpiresIn=300
        )
        return respond(200, {"upload_url": url, "expires_in_seconds": 300})

    # DELETE /reports/<file> -> admin only
    if method == "DELETE" and "/reports/" in path:
        headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
        given = headers.get("x-admin-token", "")
        # compare_digest = safe comparison that doesn't leak timing info
        if not hmac.compare_digest(given, get_admin_token()):
            return respond(403, {"error": "admin token missing or wrong"})
        file_name = urllib.parse.unquote(path.split("/reports/", 1)[1])
        table.delete_item(Key={"file_name": file_name})
        s3.delete_object(Bucket=BUCKET, Key=file_name)
        return respond(200, {"deleted": file_name})

    # GET /reports/<file> -> the report
    if method == "GET" and "/reports/" in path:
        file_name = urllib.parse.unquote(path.split("/reports/", 1)[1])
        item = table.get_item(Key={"file_name": file_name}).get("Item")
        if not item:
            return respond(404, {"error": f"no report for {file_name} yet"})
        item["columns"] = json.loads(item["columns"])
        return respond(200, item)

    return respond(404, {"error": "route not found"})