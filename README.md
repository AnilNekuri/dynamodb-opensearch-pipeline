# DynamoDB OpenSearch POC

Proof of concept for syncing claims data from Amazon DynamoDB into Amazon OpenSearch Serverless using OpenSearch Ingestion. DynamoDB remains the source of truth, while OpenSearch provides flexible search over claim status, reason codes, service codes, dates, names, providers, and free-text descriptions.

## Architecture

```text
Synthetic claims data
        |
        v
DynamoDB table with streams and PITR
        |
        v
OpenSearch Ingestion pipeline
        |
        v
OpenSearch Serverless collection
        |
        v
claims-index
```

The POC provisions the AWS resources with Terraform and uses Python/PowerShell helper scripts to generate data, create the OpenSearch index, load DynamoDB records, and verify that stream updates reach OpenSearch.

## Repository Layout

```text
.
|-- infrastructure/              Terraform resources and OSIS pipeline config
|-- opensearch/                  OpenSearch index mapping and query notes
|-- scripts/                     Data generation, load, index, and sync scripts
|-- data/                        Generated JSONL claims data
|-- POC_PLAN.md                  Execution plan and success criteria
`-- dynamodb-opensearch-zero-etl-poc.md
```

## What It Creates

- DynamoDB table for claims
- DynamoDB Streams with `NEW_AND_OLD_IMAGES`
- DynamoDB point-in-time recovery for initial snapshot support
- S3 bucket for DynamoDB export data
- OpenSearch Serverless search collection
- OpenSearch Serverless security and access policies
- OpenSearch Ingestion pipeline from DynamoDB to OpenSearch
- OpenSearch index mapping for claim search fields

## Prerequisites

- AWS CLI configured with a profile that can create DynamoDB, S3, IAM, OpenSearch Serverless, and OSIS resources
- Terraform `>= 1.6`
- Python `>= 3.10`
- Python packages:

```powershell
pip install boto3 opensearch-py
```

Set your AWS profile and region before running scripts:

```powershell
$env:AWS_PROFILE = "your-profile"
$env:AWS_REGION = "us-east-1"
```

## Deploy Infrastructure

Run Terraform from the `infrastructure` folder:

```powershell
cd infrastructure
terraform init
terraform fmt
terraform validate
terraform plan
terraform apply
```

Useful outputs:

```powershell
terraform output dynamodb_table_name
terraform output opensearch_collection_endpoint
terraform output opensearch_index_name
terraform output osis_pipeline_name
```

## Create The OpenSearch Index

After Terraform creates the OpenSearch Serverless collection, create the index with the mapping in `opensearch/opensearch-mapping.json`:

```powershell
cd ..
.\scripts\create-index.ps1
```

The script reads Terraform outputs from `infrastructure/` unless these variables are set:

```powershell
$env:OPENSEARCH_ENDPOINT = "https://your-collection-endpoint"
$env:OPENSEARCH_INDEX = "claims-index"
```

## Generate Sample Claims Data

Generate a smaller test file:

```powershell
.\scripts\generate-claims-data.ps1 --count 1000
```

Generate the default larger dataset:

```powershell
.\scripts\generate-claims-data.ps1
```

The default output is:

```text
data/claims-500k.jsonl
```

The first three generated records are deterministic demo claims:

- `CLM1001`
- `CLM1002`
- `CLM1003`

## Load Data Into DynamoDB

Load the generated claims into the Terraform-created DynamoDB table:

```powershell
$tableName = terraform -chdir=infrastructure output -raw dynamodb_table_name
.\scripts\load-claims-data.ps1 --table-name $tableName --limit 1000
```

Remove `--limit` to load the full generated file:

```powershell
.\scripts\load-claims-data.ps1 --table-name $tableName
```

## Verify DynamoDB To OpenSearch Sync

The verification script checks the OSIS pipeline status, waits for stream processing, and searches OpenSearch for the three deterministic demo claims:

```powershell
.\scripts\verify-sync.ps1
```

Optional wait override:

```powershell
$env:SYNC_WAIT_SECONDS = "120"
.\scripts\verify-sync.ps1
```

Expected success message:

```text
Sync verified: all expected claims are indexed.
```

## Reset The OpenSearch Index

To delete and recreate the OpenSearch index with the current mapping:

```powershell
python .\scripts\reset-index.py
```

Use this only when it is acceptable to remove indexed documents and re-sync or reload data.

## Search Model

The OpenSearch mapping uses:

- `keyword` fields for exact filters such as `claimId`, `disputeId`, `status`, `claimType`, `serviceCodes`, and `reasonCodes`
- `text` plus `.keyword` sub-fields for `memberName` and `providerName`
- `date` for `createdDate`
- `text` for `description`

See `opensearch/complex-dashboard-queries.md` for example dashboard-style searches.

## POC Limitations

- Sync is near real-time, not immediate.
- Network policy currently allows public access for POC simplicity.
- IAM policies are broader than a production least-privilege setup.
- There is no production-grade reindexing, DLQ, monitoring, or alerting flow.
- Terraform state files should not be committed in a production repository.

## Cleanup

Destroy the AWS resources from the Terraform folder:

```powershell
cd infrastructure
terraform destroy
```

If destroy fails because a generated bucket or index still contains data, clear the data first and rerun `terraform destroy`.
