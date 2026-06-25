import json
import os
import subprocess
import time
from pathlib import Path
from urllib.parse import urlparse

import boto3
from opensearchpy import AWSV4SignerAuth, OpenSearch, RequestsHttpConnection


ROOT = Path(__file__).resolve().parents[1]
INFRA_DIR = ROOT / "infrastructure"
EXPECTED_IDS = ["CLM1001", "CLM1002", "CLM1003"]


def terraform_output(name):
    result = subprocess.run(
        ["terraform", "output", "-raw", name],
        cwd=INFRA_DIR,
        check=True,
        capture_output=True,
        text=True,
    )
    return result.stdout.strip()


def endpoint_host(endpoint):
    parsed = urlparse(endpoint if endpoint.startswith("https://") else f"https://{endpoint}")
    return parsed.netloc


def main():
    profile_name = os.environ.get("AWS_PROFILE")
    region = os.environ.get("AWS_REGION", "us-east-1")
    wait_seconds = int(os.environ.get("SYNC_WAIT_SECONDS", "60"))

    endpoint = os.environ.get("OPENSEARCH_ENDPOINT") or terraform_output("opensearch_collection_endpoint")
    index_name = os.environ.get("OPENSEARCH_INDEX") or terraform_output("opensearch_index_name")
    pipeline_name = os.environ.get("OSIS_PIPELINE_NAME") or terraform_output("osis_pipeline_name")

    session = boto3.Session(profile_name=profile_name, region_name=region)

    osis = session.client("osis", region_name=region)
    pipeline = osis.get_pipeline(PipelineName=pipeline_name)["Pipeline"]
    print(f"OSIS pipeline: {pipeline_name} -> {pipeline['Status']}")
    if pipeline.get("StatusReason", {}).get("Description"):
        print(f"Status reason: {pipeline['StatusReason']['Description']}")

    if wait_seconds > 0:
        print(f"Waiting {wait_seconds}s for DynamoDB stream sync...")
        time.sleep(wait_seconds)

    auth = AWSV4SignerAuth(session.get_credentials(), region, "aoss")
    client = OpenSearch(
        hosts=[{"host": endpoint_host(endpoint), "port": 443}],
        http_auth=auth,
        use_ssl=True,
        verify_certs=True,
        connection_class=RequestsHttpConnection,
        timeout=30,
    )

    response = client.search(
        index=index_name,
        body={
            "query": {"ids": {"values": EXPECTED_IDS}},
            "_source": ["claimId", "status", "reasonCodes", "serviceCodes", "createdDate"],
            "size": len(EXPECTED_IDS),
        },
    )

    hits = response["hits"]["hits"]
    found_ids = sorted(hit["_source"].get("claimId", hit["_id"]) for hit in hits)
    missing_ids = sorted(set(EXPECTED_IDS) - set(found_ids))

    print(f"OpenSearch index: {index_name}")
    print(f"Found {len(found_ids)}/{len(EXPECTED_IDS)} expected claims: {', '.join(found_ids) or 'none'}")
    if missing_ids:
        print(f"Missing: {', '.join(missing_ids)}")
    else:
        print("Sync verified: all expected claims are indexed.")

    print(json.dumps([hit["_source"] for hit in hits], indent=2))

    if missing_ids or pipeline["Status"] != "ACTIVE":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
