# POC: DynamoDB to OpenSearch Serverless Search Sync using Terraform

## Goal

Build a quick AWS POC with:

```text
DynamoDB Table
   ↓
DynamoDB Streams + PITR
   ↓
OpenSearch Ingestion Pipeline
   ↓
OpenSearch Serverless Collection / Index
   ↓
OpenSearch Queries
```

Use case:

```json
{
  "claimId": "CLM1001",
  "disputeId": "DSP9001",
  "status": "OPEN",
  "claimType": "ONR",
  "memberName": "John Smith",
  "providerName": "ABC Hospital",
  "serviceCodes": ["A0430", "A0431"],
  "reasonCodes": ["RC101", "RC205", "RC310"],
  "createdDate": "2026-06-24",
  "description": "Air ambulance claim pending review"
}
```

The goal is to keep **DynamoDB as the source of truth** and use **OpenSearch as the search index**.

---

## Architecture

```text
Application / Test Script
        |
        v
DynamoDB Table: claims-poc
        |
        | DynamoDB Stream: NEW_AND_OLD_IMAGES
        | PITR enabled for initial snapshot
        v
OpenSearch Ingestion Pipeline
        |
        v
OpenSearch Serverless Collection: claims-search-poc
        |
        v
Index: claims-index
```

---

## Why this approach?

DynamoDB is good for key-based access:

```text
Get claim by claimId
Get dispute by disputeId
Query by partition key
```

But DynamoDB is not ideal for flexible user search:

```text
Search by reasonCodes
Search by serviceCodes
Search by memberName
Search by providerName
Search by status + date range
Search by free text
Search with multiple optional filters
```

OpenSearch is better for this read/search model.

---

## POC Scope

This POC creates:

```text
1. DynamoDB table
2. DynamoDB Streams
3. DynamoDB PITR
4. S3 bucket for DynamoDB export/snapshot support
5. OpenSearch Serverless collection
6. OpenSearch Serverless security policies
7. IAM role for OpenSearch Ingestion
8. OpenSearch Ingestion pipeline
9. Sample OpenSearch mapping
10. Sample DynamoDB insert commands
11. Sample OpenSearch query commands
```

---

## Folder Structure

```text
dynamodb-opensearch-poc/
├── main.tf
├── variables.tf
├── outputs.tf
├── provider.tf
├── sample-data.sh
├── opensearch-mapping.json
├── queries/
│   ├── search-by-reason-code.json
│   ├── search-by-any-reason-code.json
│   ├── search-by-status-and-reason-code.json
│   └── free-text-search.json
└── README.md
```

---

# 1. Terraform Provider

Create `provider.tf`.

```hcl
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.36.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
```

---

# 2. Variables

Create `variables.tf`.

```hcl
variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name prefix"
  type        = string
  default     = "claims-search-poc"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "poc"
}
```

---

# 3. Main Terraform

Create `main.tf`.

```hcl
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  name_prefix     = "${var.project_name}-${var.environment}"
  dynamodb_table  = "${local.name_prefix}-claims"
  collection_name = "claims-search-poc"
  index_name      = "claims-index"

  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}
```

---

## 3.1 DynamoDB Table

```hcl
resource "aws_dynamodb_table" "claims" {
  name         = local.dynamodb_table
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "claimId"

  attribute {
    name = "claimId"
    type = "S"
  }

  stream_enabled   = true
  stream_view_type = "NEW_AND_OLD_IMAGES"

  point_in_time_recovery {
    enabled = true
  }

  tags = local.common_tags
}
```

Important:

```text
stream_view_type = NEW_AND_OLD_IMAGES
```

This helps the ingestion pipeline handle inserts, updates, and deletes.

---

## 3.2 S3 Bucket for DynamoDB Export Snapshot

OpenSearch Ingestion can use S3 for initial DynamoDB export/snapshot.

```hcl
resource "aws_s3_bucket" "ddb_export" {
  bucket_prefix = "${local.name_prefix}-ddb-export-"

  tags = local.common_tags
}

resource "aws_s3_bucket_public_access_block" "ddb_export" {
  bucket = aws_s3_bucket.ddb_export.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "ddb_export" {
  bucket = aws_s3_bucket.ddb_export.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
```

---

## 3.3 OpenSearch Serverless Encryption Policy

```hcl
resource "aws_opensearchserverless_security_policy" "encryption" {
  name = "${local.collection_name}-enc"
  type = "encryption"

  policy = jsonencode({
    Rules = [
      {
        ResourceType = "collection"
        Resource = [
          "collection/${local.collection_name}"
        ]
      }
    ]
    AWSOwnedKey = true
  })
}
```

---

## 3.4 OpenSearch Serverless Network Policy

For POC, allow public access.

For production, restrict this to VPC endpoints.

```hcl
resource "aws_opensearchserverless_security_policy" "network" {
  name = "${local.collection_name}-net"
  type = "network"

  policy = jsonencode([
    {
      Rules = [
        {
          ResourceType = "collection"
          Resource = [
            "collection/${local.collection_name}"
          ]
        },
        {
          ResourceType = "dashboard"
          Resource = [
            "collection/${local.collection_name}"
          ]
        }
      ]
      AllowFromPublic = true
    }
  ])
}
```

---

## 3.5 OpenSearch Serverless Collection

```hcl
resource "aws_opensearchserverless_collection" "claims_search" {
  name = local.collection_name
  type = "SEARCH"

  depends_on = [
    aws_opensearchserverless_security_policy.encryption,
    aws_opensearchserverless_security_policy.network
  ]

  tags = local.common_tags
}
```

---

## 3.6 IAM Role for OpenSearch Ingestion

```hcl
resource "aws_iam_role" "osis_pipeline_role" {
  name = "${local.name_prefix}-osis-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "osis-pipelines.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = local.common_tags
}
```

---

## 3.7 IAM Policy for OpenSearch Ingestion

This is a POC policy. Tighten permissions before production.

```hcl
resource "aws_iam_role_policy" "osis_pipeline_policy" {
  name = "${local.name_prefix}-osis-policy"
  role = aws_iam_role.osis_pipeline_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DynamoDBReadAndExport"
        Effect = "Allow"
        Action = [
          "dynamodb:DescribeTable",
          "dynamodb:DescribeContinuousBackups",
          "dynamodb:ExportTableToPointInTime",
          "dynamodb:DescribeExport",
          "dynamodb:DescribeStream",
          "dynamodb:GetRecords",
          "dynamodb:GetShardIterator",
          "dynamodb:ListStreams"
        ]
        Resource = [
          aws_dynamodb_table.claims.arn,
          "${aws_dynamodb_table.claims.arn}/stream/*",
          "${aws_dynamodb_table.claims.arn}/export/*"
        ]
      },
      {
        Sid    = "S3ExportBucketAccess"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetBucketLocation"
        ]
        Resource = [
          aws_s3_bucket.ddb_export.arn,
          "${aws_s3_bucket.ddb_export.arn}/*"
        ]
      },
      {
        Sid    = "OpenSearchServerlessAccess"
        Effect = "Allow"
        Action = [
          "aoss:APIAccessAll",
          "aoss:BatchGetCollection"
        ]
        Resource = [
          aws_opensearchserverless_collection.claims_search.arn
        ]
      },
      {
        Sid    = "PassRole"
        Effect = "Allow"
        Action = [
          "iam:PassRole"
        ]
        Resource = [
          aws_iam_role.osis_pipeline_role.arn
        ]
      }
    ]
  })
}
```

---

## 3.8 OpenSearch Serverless Data Access Policy

This gives the pipeline role access to the collection and index.

```hcl
resource "aws_opensearchserverless_access_policy" "data_access" {
  name = "${local.collection_name}-access"
  type = "data"

  policy = jsonencode([
    {
      Rules = [
        {
          ResourceType = "collection"
          Resource = [
            "collection/${local.collection_name}"
          ]
          Permission = [
            "aoss:CreateCollectionItems",
            "aoss:DeleteCollectionItems",
            "aoss:UpdateCollectionItems",
            "aoss:DescribeCollectionItems"
          ]
        },
        {
          ResourceType = "index"
          Resource = [
            "index/${local.collection_name}/*"
          ]
          Permission = [
            "aoss:CreateIndex",
            "aoss:DeleteIndex",
            "aoss:UpdateIndex",
            "aoss:DescribeIndex",
            "aoss:ReadDocument",
            "aoss:WriteDocument"
          ]
        }
      ]
      Principal = [
        aws_iam_role.osis_pipeline_role.arn,
        data.aws_caller_identity.current.arn
      ]
    }
  ])

  depends_on = [
    aws_opensearchserverless_collection.claims_search
  ]
}
```

---

## 3.9 OpenSearch Ingestion Pipeline

Create an OpenSearch Ingestion pipeline from DynamoDB to OpenSearch Serverless.

> Important: OpenSearch Ingestion pipeline YAML can be sensitive to plugin version and AWS region support. If this exact YAML fails, use the AWS Console DynamoDB zero-ETL blueprint once, copy the generated pipeline YAML, and paste it into this Terraform resource.

```hcl
resource "aws_osis_pipeline" "ddb_to_opensearch" {
  pipeline_name = "${local.name_prefix}-ddb-to-os"

  min_units = 1
  max_units = 2

  pipeline_configuration_body = templatefile("${path.module}/pipeline.yaml", {
    dynamodb_table_arn   = aws_dynamodb_table.claims.arn
    dynamodb_stream_arn  = aws_dynamodb_table.claims.stream_arn
    s3_bucket_name       = aws_s3_bucket.ddb_export.bucket
    aws_region           = var.aws_region
    os_endpoint          = aws_opensearchserverless_collection.claims_search.collection_endpoint
    index_name           = local.index_name
    pipeline_role_arn    = aws_iam_role.osis_pipeline_role.arn
  })

  depends_on = [
    aws_iam_role_policy.osis_pipeline_policy,
    aws_opensearchserverless_access_policy.data_access
  ]

  tags = local.common_tags
}
```

Create `pipeline.yaml`.

```yaml
version: "2"

ddb-to-opensearch-pipeline:
  source:
    dynamodb:
      acknowledgments: true
      tables:
        - table_arn: "${dynamodb_table_arn}"
          stream:
            start_position: "LATEST"
          export:
            s3_bucket: "${s3_bucket_name}"
            s3_region: "${aws_region}"
      aws:
        sts_role_arn: "${pipeline_role_arn}"
        region: "${aws_region}"

  sink:
    - opensearch:
        hosts:
          - "${os_endpoint}"
        index: "${index_name}"
        document_id: "${getMetadata(\"primary_key\")}"
        action: "${getMetadata(\"opensearch_action\")}"
        aws:
          sts_role_arn: "${pipeline_role_arn}"
          region: "${aws_region}"
          serverless: true
```

Notes:

```text
1. The export section is used for initial table snapshot.
2. The stream section is used for ongoing changes.
3. For a new-only stream POC, you can remove export and use only stream.
4. If your AWS Console blueprint generates a different YAML shape, prefer the AWS-generated version.
```

---

# 4. Terraform Outputs

Create `outputs.tf`.

```hcl
output "dynamodb_table_name" {
  value = aws_dynamodb_table.claims.name
}

output "dynamodb_table_arn" {
  value = aws_dynamodb_table.claims.arn
}

output "dynamodb_stream_arn" {
  value = aws_dynamodb_table.claims.stream_arn
}

output "opensearch_collection_name" {
  value = aws_opensearchserverless_collection.claims_search.name
}

output "opensearch_collection_endpoint" {
  value = aws_opensearchserverless_collection.claims_search.collection_endpoint
}

output "opensearch_dashboards_endpoint" {
  value = aws_opensearchserverless_collection.claims_search.dashboard_endpoint
}

output "opensearch_index_name" {
  value = local.index_name
}

output "osis_pipeline_name" {
  value = aws_osis_pipeline.ddb_to_opensearch.pipeline_name
}
```

---

# 5. OpenSearch Index Mapping

Create `opensearch-mapping.json`.

```json
{
  "mappings": {
    "properties": {
      "claimId": {
        "type": "keyword"
      },
      "disputeId": {
        "type": "keyword"
      },
      "status": {
        "type": "keyword"
      },
      "claimType": {
        "type": "keyword"
      },
      "memberName": {
        "type": "text",
        "fields": {
          "keyword": {
            "type": "keyword"
          }
        }
      },
      "providerName": {
        "type": "text",
        "fields": {
          "keyword": {
            "type": "keyword"
          }
        }
      },
      "serviceCodes": {
        "type": "keyword"
      },
      "reasonCodes": {
        "type": "keyword"
      },
      "createdDate": {
        "type": "date"
      },
      "description": {
        "type": "text"
      }
    }
  }
}
```

Important:

```text
reasonCodes is an array of strings.
Map it as keyword.
Do not map it as text.
```

Example:

```json
"reasonCodes": ["RC101", "RC205", "RC310"]
```

Querying `reasonCodes` works because OpenSearch can index simple arrays naturally.

---

# 6. Create the OpenSearch Index

After Terraform apply, get the collection endpoint:

```bash
terraform output opensearch_collection_endpoint
```

Then create the index.

Replace `<OPENSEARCH_ENDPOINT>` with the Terraform output.

```bash
curl -X PUT "<OPENSEARCH_ENDPOINT>/claims-index" \
  -H "Content-Type: application/json" \
  --aws-sigv4 "aws:amz:us-east-1:aoss" \
  --user "$AWS_ACCESS_KEY_ID:$AWS_SECRET_ACCESS_KEY" \
  -d @opensearch-mapping.json
```

If you are using temporary credentials, also export:

```bash
export AWS_SESSION_TOKEN=...
```

Alternative:

Use OpenSearch Dashboards Dev Tools if enabled.

---

# 7. Sample DynamoDB Data

Create `sample-data.sh`.

```bash
#!/bin/bash

set -e

TABLE_NAME=$(terraform output -raw dynamodb_table_name)

aws dynamodb put-item \
  --table-name "$TABLE_NAME" \
  --item '{
    "claimId": {"S": "CLM1001"},
    "disputeId": {"S": "DSP9001"},
    "status": {"S": "OPEN"},
    "claimType": {"S": "ONR"},
    "memberName": {"S": "John Smith"},
    "providerName": {"S": "ABC Hospital"},
    "serviceCodes": {"L": [{"S": "A0430"}, {"S": "A0431"}]},
    "reasonCodes": {"L": [{"S": "RC101"}, {"S": "RC205"}, {"S": "RC310"}]},
    "createdDate": {"S": "2026-06-24"},
    "description": {"S": "Air ambulance claim pending review"}
  }'

aws dynamodb put-item \
  --table-name "$TABLE_NAME" \
  --item '{
    "claimId": {"S": "CLM1002"},
    "disputeId": {"S": "DSP9002"},
    "status": {"S": "PENDING"},
    "claimType": {"S": "IDR"},
    "memberName": {"S": "David Kumar"},
    "providerName": {"S": "XYZ Medical Center"},
    "serviceCodes": {"L": [{"S": "A0435"}, {"S": "A0436"}]},
    "reasonCodes": {"L": [{"S": "RC205"}, {"S": "RC400"}]},
    "createdDate": {"S": "2026-06-24"},
    "description": {"S": "Provider dispute waiting for pricing validation"}
  }'

aws dynamodb put-item \
  --table-name "$TABLE_NAME" \
  --item '{
    "claimId": {"S": "CLM1003"},
    "disputeId": {"S": "DSP9003"},
    "status": {"S": "CLOSED"},
    "claimType": {"S": "ONR"},
    "memberName": {"S": "Mary Johnson"},
    "providerName": {"S": "West Care Ambulance"},
    "serviceCodes": {"L": [{"S": "A0430"}]},
    "reasonCodes": {"L": [{"S": "RC310"}]},
    "createdDate": {"S": "2026-06-20"},
    "description": {"S": "Closed claim after documentation review"}
  }'

echo "Sample records inserted into DynamoDB."
echo "Wait for OpenSearch Ingestion pipeline to sync records."
```

Run:

```bash
chmod +x sample-data.sh
./sample-data.sh
```

---

# 8. Query Examples

## 8.1 Search by One Reason Code

Create `queries/search-by-reason-code.json`.

```json
{
  "query": {
    "term": {
      "reasonCodes": "RC101"
    }
  }
}
```

Run:

```bash
curl -X GET "<OPENSEARCH_ENDPOINT>/claims-index/_search" \
  -H "Content-Type: application/json" \
  --aws-sigv4 "aws:amz:us-east-1:aoss" \
  --user "$AWS_ACCESS_KEY_ID:$AWS_SECRET_ACCESS_KEY" \
  -d @queries/search-by-reason-code.json
```

Expected:

```text
Returns CLM1001 because reasonCodes contains RC101.
```

---

## 8.2 Search by Any Reason Code

Create `queries/search-by-any-reason-code.json`.

```json
{
  "query": {
    "terms": {
      "reasonCodes": ["RC101", "RC205"]
    }
  }
}
```

Expected:

```text
Returns records that contain RC101 OR RC205.
```

---

## 8.3 Search by Status and Reason Code

Create `queries/search-by-status-and-reason-code.json`.

```json
{
  "query": {
    "bool": {
      "filter": [
        {
          "term": {
            "status": "OPEN"
          }
        },
        {
          "term": {
            "reasonCodes": "RC101"
          }
        }
      ]
    }
  }
}
```

Expected:

```text
Returns OPEN records that contain RC101.
```

---

## 8.4 Search by Status and Any Reason Code

```json
{
  "query": {
    "bool": {
      "filter": [
        {
          "term": {
            "status": "PENDING"
          }
        },
        {
          "terms": {
            "reasonCodes": ["RC205", "RC310"]
          }
        }
      ]
    }
  }
}
```

---

## 8.5 Free Text Search

Create `queries/free-text-search.json`.

```json
{
  "query": {
    "multi_match": {
      "query": "ambulance documentation",
      "fields": [
        "memberName",
        "providerName",
        "description"
      ]
    }
  }
}
```

---

## 8.6 Search by Service Code

```json
{
  "query": {
    "term": {
      "serviceCodes": "A0430"
    }
  }
}
```

---

## 8.7 Date Range + Reason Code

```json
{
  "query": {
    "bool": {
      "filter": [
        {
          "terms": {
            "reasonCodes": ["RC101", "RC205"]
          }
        },
        {
          "range": {
            "createdDate": {
              "gte": "2026-06-01",
              "lte": "2026-06-30"
            }
          }
        }
      ]
    }
  }
}
```

---

# 9. Terraform Commands

From the POC folder:

```bash
terraform fmt -recursive
terraform init
terraform validate
terraform plan
terraform apply
```

Destroy after testing:

```bash
terraform destroy
```

---

# 10. Validation Checklist

## Infrastructure validation

```text
DynamoDB table created
DynamoDB Streams enabled
DynamoDB PITR enabled
S3 export bucket created
OpenSearch Serverless collection created
OpenSearch Ingestion pipeline created
OpenSearch data access policy created
```

## Data validation

```text
Insert record into DynamoDB
Wait for pipeline sync
Search in OpenSearch
Update DynamoDB record
Confirm OpenSearch document changes
Delete DynamoDB record
Confirm OpenSearch document is removed or marked deleted
```

## Search validation

```text
Search by claimId
Search by disputeId
Search by status
Search by serviceCodes
Search by reasonCodes
Search by status + reasonCodes
Search by createdDate range
Search by free text
```

---

# 11. Important POC Notes

## DynamoDB remains source of truth

Do not make OpenSearch the primary system of record.

Use this pattern:

```text
Search List Page  -> OpenSearch
Claim Detail Page -> DynamoDB GetItem
```

OpenSearch should answer:

```text
Which records match the search?
```

DynamoDB should answer:

```text
What is the current accurate claim/dispute record?
```

---

## reasonCodes design

This is correct:

```json
"reasonCodes": ["RC101", "RC205", "RC310"]
```

Mapping:

```json
"reasonCodes": {
  "type": "keyword"
}
```

Query:

```json
{
  "query": {
    "term": {
      "reasonCodes": "RC101"
    }
  }
}
```

You do not need `nested` mapping for this because it is a simple array of strings.

Use `nested` only when you have an array of objects like:

```json
"reasons": [
  {
    "code": "RC101",
    "category": "DOCUMENTATION",
    "source": "SYSTEM"
  }
]
```

---

# 12. Common Issues

## Pipeline creation fails

Check:

```text
1. Is OpenSearch Ingestion supported in your selected region?
2. Does the OSIS role trust osis-pipelines.amazonaws.com?
3. Does the role have DynamoDB stream/export permissions?
4. Does the role have S3 bucket access?
5. Does the role have aoss access?
6. Does OpenSearch Serverless data policy include the pipeline role?
7. Is PITR enabled on DynamoDB if using export/snapshot?
8. Is DynamoDB Streams enabled if using stream sync?
```

---

## Data is not searchable immediately

Expected reason:

```text
OpenSearch sync is near real-time, not strongly consistent.
```

Check:

```text
OpenSearch Ingestion pipeline status
CloudWatch logs for OSIS
DynamoDB Stream status
OpenSearch index exists
Index mapping is correct
```

---

## reasonCodes search does not work

Check mapping:

```json
"reasonCodes": {
  "type": "keyword"
}
```

Do not use:

```json
"reasonCodes": {
  "type": "text"
}
```

For exact code filters, `keyword` is correct.

---

## Date range search does not work

Check mapping:

```json
"createdDate": {
  "type": "date"
}
```

Use ISO date format:

```text
2026-06-24
```

---

# 13. Production Enhancements Later

For production, add:

```text
VPC endpoint for OpenSearch Serverless
Least-privilege IAM policies
KMS customer-managed key
CloudWatch alarms for OSIS pipeline failures
Dead-letter/retry strategy
Index versioning
Reindex process
Blue/green index alias
API Gateway + Lambda/Spring Boot Search API
Pagination and sorting
Input validation
Search audit logging
Cost monitoring
```

---

# 14. Suggested API Design

Do not let UI directly query OpenSearch.

Create a backend endpoint:

```http
GET /claims/search?status=OPEN&reasonCode=RC101&fromDate=2026-06-01&toDate=2026-06-30&q=ambulance
```

Backend builds OpenSearch query:

```json
{
  "from": 0,
  "size": 25,
  "query": {
    "bool": {
      "must": [
        {
          "multi_match": {
            "query": "ambulance",
            "fields": [
              "memberName",
              "providerName",
              "description"
            ]
          }
        }
      ],
      "filter": [
        {
          "term": {
            "status": "OPEN"
          }
        },
        {
          "term": {
            "reasonCodes": "RC101"
          }
        },
        {
          "range": {
            "createdDate": {
              "gte": "2026-06-01",
              "lte": "2026-06-30"
            }
          }
        }
      ]
    }
  },
  "sort": [
    {
      "createdDate": {
        "order": "desc"
      }
    }
  ]
}
```

Search response should return lightweight fields:

```json
{
  "claimId": "CLM1001",
  "disputeId": "DSP9001",
  "status": "OPEN",
  "memberName": "John Smith",
  "providerName": "ABC Hospital",
  "reasonCodes": ["RC101", "RC205", "RC310"],
  "createdDate": "2026-06-24"
}
```

Then detail page should call DynamoDB by `claimId`.

---

# 15. Final POC Success Criteria

POC is successful if:

```text
1. Terraform creates all infra.
2. DynamoDB item insert automatically appears in OpenSearch.
3. reasonCodes array search works.
4. status + reasonCodes filter works.
5. serviceCodes array search works.
6. text search on member/provider/description works.
7. update in DynamoDB updates OpenSearch.
8. delete in DynamoDB is handled correctly.
```

---

# 16. Reference Links

- DynamoDB zero-ETL integration with OpenSearch Service:
  https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/OpenSearchIngestionForDynamoDB.html

- Using OpenSearch Ingestion pipeline with DynamoDB:
  https://docs.aws.amazon.com/opensearch-service/latest/developerguide/configure-client-ddb.html

- OpenSearch Ingestion overview:
  https://docs.aws.amazon.com/opensearch-service/latest/developerguide/ingestion.html

- Terraform `aws_osis_pipeline`:
  https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/osis_pipeline

- Terraform OpenSearch Serverless:
  https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/opensearchserverless_collection
