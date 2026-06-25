import json
import os
import subprocess
from pathlib import Path
from urllib.parse import urlparse

import boto3
from opensearchpy import AWSV4SignerAuth, OpenSearch, RequestsHttpConnection


ROOT = Path(__file__).resolve().parents[1]
INFRA_DIR = ROOT / "infrastructure"
MAPPING_FILE = ROOT / "opensearch" / "opensearch-mapping.json"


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
    endpoint = os.environ.get("OPENSEARCH_ENDPOINT") or terraform_output("opensearch_collection_endpoint")
    index_name = os.environ.get("OPENSEARCH_INDEX") or terraform_output("opensearch_index_name")

    session = boto3.Session(profile_name=profile_name, region_name=region)
    auth = AWSV4SignerAuth(session.get_credentials(), region, "aoss")
    client = OpenSearch(
        hosts=[{"host": endpoint_host(endpoint), "port": 443}],
        http_auth=auth,
        use_ssl=True,
        verify_certs=True,
        connection_class=RequestsHttpConnection,
        timeout=30,
    )

    with MAPPING_FILE.open("r", encoding="utf-8") as f:
        mapping = json.load(f)

    if client.indices.exists(index=index_name):
        print(f"Deleting {index_name}")
        print(json.dumps(client.indices.delete(index=index_name), indent=2))
    else:
        print(f"{index_name} does not exist")

    print(f"Creating {index_name}")
    print(json.dumps(client.indices.create(index=index_name, body=mapping), indent=2))

    index_info = client.indices.get(index=index_name)
    print(json.dumps(index_info[index_name]["mappings"], indent=2))


if __name__ == "__main__":
    main()
