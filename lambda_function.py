import csv
import io
import json
import os
import urllib.parse
from datetime import datetime, timezone

import boto3

# when running on floci we pass LOCAL_ENDPOINT, on real AWS it's not set
# so boto3 just uses the normal AWS endpoints. same code works for both
ENDPOINT = os.environ.get("LOCAL_ENDPOINT")

s3 = boto3.client("s3", endpoint_url=ENDPOINT)
dynamodb = boto3.resource("dynamodb", endpoint_url=ENDPOINT)
table = dynamodb.Table("file_reports")


def summarize_column(values):
    non_empty = [v for v in values if v.strip() != ""]
    summary = {"non_empty": len(non_empty), "missing": len(values) - len(non_empty)}

    # check if the whole column is numbers
    nums = []
    for v in non_empty:
        try:
            nums.append(float(v))
        except ValueError:
            break

    if non_empty and len(nums) == len(non_empty):
        summary["type"] = "numeric"
        summary["min"] = min(nums)
        summary["max"] = max(nums)
        summary["mean"] = round(sum(nums) / len(nums), 2)
    else:
        summary["type"] = "text"
        summary["unique"] = len(set(non_empty))
    return summary

def process_s3_record(record):
    bucket = record["s3"]["bucket"]["name"]
    key = urllib.parse.unquote_plus(record["s3"]["object"]["key"])
    print(f"processing s3://{bucket}/{key}")

    obj = s3.get_object(Bucket=bucket, Key=key)
    text = obj["Body"].read().decode("utf-8-sig")
    rows = list(csv.DictReader(io.StringIO(text)))

    # bad file -> raise an error on purpose so SQS retries it, then sends it to the DLQ
    if not rows:
        raise ValueError(f"{key} has no data rows")

    columns = list(rows[0].keys())
    column_summary = {
        col: summarize_column([row.get(col) or "" for row in rows])
        for col in columns
    }

    table.put_item(Item={
        "file_name": key,
        "row_count": len(rows),
        "column_count": len(columns),
        "columns": json.dumps(column_summary),
        "processed_at": datetime.now(timezone.utc).isoformat(),
    })
    print(f"saved report for {key}: {len(rows)} rows")


def lambda_handler(event, context):
    # each SQS message body is the original S3 event, as a json string
    for sqs_record in event["Records"]:
        body = json.loads(sqs_record["body"])

        # S3 sends a test message when you set up the notification, skip it
        if body.get("Event") == "s3:TestEvent":
            print("skipping s3 test event")
            continue

        for record in body.get("Records", []):
            process_s3_record(record)

    return {"status": "ok"}