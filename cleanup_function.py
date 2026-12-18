import os
from datetime import datetime, timezone, timedelta

import boto3
from botocore.config import Config

ENDPOINT = os.environ.get("LOCAL_ENDPOINT")
BUCKET = os.environ.get("BUCKET", "uploads")
DEFAULT_MAX_AGE_HOURS = float(os.environ.get("MAX_AGE_HOURS", "168"))  # 168h = 7 days

s3 = boto3.client("s3", endpoint_url=ENDPOINT, config=Config(s3={"addressing_style": "path"}))
table = boto3.resource("dynamodb", endpoint_url=ENDPOINT).Table("file_reports")


def lambda_handler(event, context):
    # the nightly schedule sends its own event with no max_age_hours -> use the default (7 days)
    # for testing we can invoke it by hand with {"max_age_hours": 0.05} (= 3 minutes)
    max_age_hours = DEFAULT_MAX_AGE_HOURS
    if isinstance(event, dict) and "max_age_hours" in event:
        max_age_hours = float(event["max_age_hours"])

    cutoff = datetime.now(timezone.utc) - timedelta(hours=max_age_hours)
    print(f"cleanup started: deleting files older than {max_age_hours}h (before {cutoff.isoformat()})")

    deleted, kept = 0, 0
    # paginator = handles buckets with thousands of files (list_objects only returns 1000 at a time)
    for page in s3.get_paginator("list_objects_v2").paginate(Bucket=BUCKET):
        for obj in page.get("Contents", []):
            if obj["LastModified"] < cutoff:
                s3.delete_object(Bucket=BUCKET, Key=obj["Key"])
                table.delete_item(Key={"file_name": obj["Key"]})
                print(f"deleted {obj['Key']}")
                deleted += 1
            else:
                kept += 1

    print(f"cleanup done: deleted={deleted} kept={kept}")
    return {"deleted": deleted, "kept": kept}