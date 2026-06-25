import argparse
import json
import os
import time
from pathlib import Path

import boto3


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_INPUT = ROOT / "data" / "claims-500k.jsonl"


def load_records(input_file, table_name, profile_name, region, limit):
    session = boto3.Session(profile_name=profile_name, region_name=region)
    table = session.resource("dynamodb", region_name=region).Table(table_name)

    loaded = 0
    started = time.time()
    with input_file.open("r", encoding="utf-8") as f, table.batch_writer(overwrite_by_pkeys=["claimId"]) as batch:
        for line in f:
            if not line.strip():
                continue
            batch.put_item(Item=json.loads(line))
            loaded += 1
            if loaded % 10_000 == 0:
                elapsed = max(time.time() - started, 0.001)
                print(f"Loaded {loaded:,} records ({loaded / elapsed:,.0f}/sec)")
            if limit and loaded >= limit:
                break

    elapsed = max(time.time() - started, 0.001)
    print(f"Finished loading {loaded:,} records into {table_name} in {elapsed:,.1f}s")


def main():
    parser = argparse.ArgumentParser(description="Batch-load generated claims JSONL into DynamoDB.")
    parser.add_argument("--input", type=Path, default=DEFAULT_INPUT)
    parser.add_argument("--table-name", default=os.environ.get("TABLE_NAME", "claims-search-poc-poc-claims"))
    parser.add_argument("--profile", default=os.environ.get("AWS_PROFILE"))
    parser.add_argument("--region", default=os.environ.get("AWS_REGION", "us-east-1"))
    parser.add_argument("--limit", type=int, default=0, help="Optional limit for test loads.")
    args = parser.parse_args()

    load_records(args.input, args.table_name, args.profile, args.region, args.limit)


if __name__ == "__main__":
    main()
