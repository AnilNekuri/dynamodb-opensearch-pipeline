data "aws_caller_identity" "current" {}
data "aws_iam_session_context" "current" {
  arn = data.aws_caller_identity.current.arn
}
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

# ============================================================================
# 3.1 DynamoDB Table
# ============================================================================

resource "aws_dynamodb_table" "claims" {
  name           = local.dynamodb_table
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "claimId"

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

# ============================================================================
# 3.2 S3 Bucket for DynamoDB Export Snapshot
# ============================================================================

resource "aws_s3_bucket" "ddb_export" {
  bucket_prefix = "${local.name_prefix}-ddb-export-"
  force_destroy = true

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

# ============================================================================
# 3.3 OpenSearch Serverless Encryption Policy
# ============================================================================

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

# ============================================================================
# 3.4 OpenSearch Serverless Network Policy
# ============================================================================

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

# ============================================================================
# 3.5 OpenSearch Serverless Collection
# ============================================================================

resource "aws_opensearchserverless_collection" "claims_search" {
  name = local.collection_name
  type = "SEARCH"

  depends_on = [
    aws_opensearchserverless_security_policy.encryption,
    aws_opensearchserverless_security_policy.network
  ]

  tags = local.common_tags
}

# ============================================================================
# 3.6 IAM Role for OpenSearch Ingestion
# ============================================================================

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

# ============================================================================
# 3.7 IAM Policy for OpenSearch Ingestion
# ============================================================================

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

# ============================================================================
# 3.8 OpenSearch Serverless Data Access Policy
# ============================================================================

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
        data.aws_iam_session_context.current.issuer_arn,
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
      ]
    }
  ])

  depends_on = [
    aws_opensearchserverless_collection.claims_search
  ]
}

# ============================================================================
# 3.9 OpenSearch Ingestion Pipeline
# ============================================================================

resource "aws_osis_pipeline" "ddb_to_opensearch" {
  pipeline_name = "${var.project_name}-sync"

  min_units = 1
  max_units = 2

  pipeline_configuration_body = templatefile("${path.module}/pipeline.yaml", {
    dynamodb_table_arn  = aws_dynamodb_table.claims.arn
    dynamodb_stream_arn = aws_dynamodb_table.claims.stream_arn
    s3_bucket_name      = aws_s3_bucket.ddb_export.bucket
    aws_region          = var.aws_region
    os_endpoint         = aws_opensearchserverless_collection.claims_search.collection_endpoint
    index_name          = local.index_name
    pipeline_role_arn   = aws_iam_role.osis_pipeline_role.arn
  })

  depends_on = [
    aws_iam_role_policy.osis_pipeline_policy,
    aws_opensearchserverless_access_policy.data_access
  ]

  tags = local.common_tags
}
