# POC Execution Plan: DynamoDB → OpenSearch Serverless Sync

## Overview
This POC demonstrates zero-ETL integration between DynamoDB and OpenSearch Serverless for search functionality, using OpenSearch Ingestion pipelines and Terraform for IaC.

---

## Phase 1: Foundation & Planning ✓ COMPLETE
- [x] Define use case (claims search)
- [x] Architecture design
- [x] Technology selection (DynamoDB + OpenSearch Serverless + OSIS)
- [x] Document structure

---

## Phase 2: Terraform Infrastructure Setup
### Step 1: Prepare Terraform Files
**Files to create:**
- [ ] `provider.tf` - AWS provider configuration
- [ ] `variables.tf` - Input variables (region, project name, environment)
- [ ] `main.tf` - Core infrastructure resources
- [ ] `outputs.tf` - Terraform outputs
- [ ] `pipeline.yaml` - OSIS pipeline configuration

**Resources to provision:**
1. [ ] DynamoDB table (`claims-poc`)
   - Hash key: `claimId`
   - Billing: PAY_PER_REQUEST
   - Streams: NEW_AND_OLD_IMAGES enabled
   - PITR: enabled

2. [ ] S3 bucket for DynamoDB exports
   - Encryption: AES256
   - Public access: blocked

3. [ ] OpenSearch Serverless collection (`claims-search-poc`)
   - Type: SEARCH
   - Encryption policy
   - Network policy (POC: public, production: VPC-restricted)

4. [ ] OpenSearch Ingestion (OSIS) pipeline
   - Source: DynamoDB table + stream
   - Sink: OpenSearch collection
   - Initial sync via export + ongoing via stream

5. [ ] IAM roles & policies
   - OSIS pipeline execution role
   - DynamoDB stream/export permissions
   - S3 bucket access
   - OpenSearch Serverless access

6. [ ] OpenSearch data access policy
   - Collection permissions
   - Index permissions
   - Principal: OSIS pipeline role + current AWS account

### Step 2: Deploy & Validate
```bash
terraform fmt -recursive
terraform init
terraform validate
terraform plan
terraform apply
```

**Validation:**
- [ ] All resources created without errors
- [ ] DynamoDB table active
- [ ] OSIS pipeline status: ACTIVE
- [ ] OpenSearch collection endpoint accessible
- [ ] Extract outputs (table name, collection endpoint, index name)

---

## Phase 3: Index Configuration
### Step 1: Create OpenSearch Index
**File to create:**
- [ ] `opensearch-mapping.json` - Index mapping

**Mapping strategy:**
- `claimId`, `disputeId`, `status`, `claimType`: `keyword` (exact match)
- `memberName`, `providerName`: `text` + `keyword` sub-field (full text + exact)
- `serviceCodes`, `reasonCodes`: `keyword` array (no nested required for simple arrays)
- `createdDate`: `date` (range queries)
- `description`: `text` (full text search)

**Create index:**
```bash
curl -X PUT "<OPENSEARCH_ENDPOINT>/claims-index" \
  -H "Content-Type: application/json" \
  --aws-sigv4 "aws:amz:us-east-1:aoss" \
  --user "$AWS_ACCESS_KEY_ID:$AWS_SECRET_ACCESS_KEY" \
  -d @opensearch-mapping.json
```

---

## Phase 4: Sample Data & Sync Testing
### Step 1: Load Sample Data
**File to create:**
- [ ] `sample-data.sh` - DynamoDB insertion script

**Records to insert:**
- [ ] CLM1001 (OPEN, RC101, RC205, RC310)
- [ ] CLM1002 (PENDING, RC205, RC400)
- [ ] CLM1003 (CLOSED, RC310)

**Execute:**
```bash
chmod +x sample-data.sh
./sample-data.sh
```

### Step 2: Verify Sync
- [ ] Wait 30-60 seconds for pipeline sync
- [ ] Query OpenSearch for indexed records
- [ ] Confirm all 3 records appear
- [ ] Check OSIS pipeline CloudWatch logs

---

## Phase 5: Query Validation
### Step 1: Create Query Templates
**Files to create:**
- [ ] `queries/search-by-reason-code.json` - Single reason code
- [ ] `queries/search-by-any-reason-code.json` - Multiple reason codes (OR)
- [ ] `queries/search-by-status-and-reason-code.json` - Combined filter
- [ ] `queries/free-text-search.json` - Full text search
- [ ] `queries/search-by-service-code.json` - Service code search
- [ ] `queries/date-range-search.json` - Date range + filters

### Step 2: Execute & Validate Queries
Test each query type:

| Query | Expected Result | Status |
|-------|-----------------|--------|
| Search `reasonCodes=RC101` | Returns CLM1001 | [ ] |
| Search `reasonCodes IN [RC101, RC205]` | Returns CLM1001, CLM1002 | [ ] |
| Search `status=OPEN AND reasonCodes=RC101` | Returns CLM1001 | [ ] |
| Free text "ambulance" | Returns CLM1001, CLM1003 | [ ] |
| Search `serviceCodes=A0430` | Returns CLM1001, CLM1003 | [ ] |
| Date range 2026-06-20 to 2026-06-24 | Returns all 3 | [ ] |

---

## Phase 6: CRUD Operations & Sync Verification
### Step 1: Update Test
- [ ] Update CLM1001 in DynamoDB (change status to CLOSED)
- [ ] Wait 30 seconds
- [ ] Verify OpenSearch document reflects change

### Step 2: Delete Test
- [ ] Delete CLM1003 from DynamoDB
- [ ] Wait 30 seconds
- [ ] Verify OpenSearch document is deleted/marked

---

## Phase 7: Documentation & Handoff
### Step 1: Create Supplementary Docs
- [ ] `README.md` - Project overview, quick start
- [ ] Terraform architecture diagram (optional)
- [ ] Troubleshooting guide
- [ ] Performance baseline notes

### Step 2: Document Key Decisions
- [ ] Why DynamoDB as source of truth
- [ ] Why OpenSearch for search only
- [ ] Index mapping rationale
- [ ] OSIS pipeline configuration notes

---

## Success Criteria
All of the following must be true:

```
✓ Terraform creates all infrastructure without errors
✓ DynamoDB table receives new item → OpenSearch indexed automatically
✓ reasonCodes keyword search returns correct results
✓ Multi-filter queries (status + reason code) work
✓ Free text search on description/name fields works
✓ Date range filtering works
✓ DynamoDB update → OpenSearch document updates
✓ DynamoDB delete → OpenSearch document removed
✓ OSIS pipeline status is ACTIVE
✓ No data loss during initial sync or ongoing stream
```

---

## Critical Decisions Made

| Decision | Rationale | Impact |
|----------|-----------|--------|
| DynamoDB = source of truth | Strong consistency, authoritative state | Search queries return IDs; detail page hits DynamoDB |
| OpenSearch = search index only | Near real-time, flexible queries | Queries have ~30-60s latency |
| OSIS pipeline (not Lambda) | Native AWS zero-ETL, fully managed | No custom code, automatic updates |
| Serverless collection (not domains) | Lower ops burden for POC | Cost scales with usage |
| keyword type for codes | Exact match search, smaller index | Cannot do partial/fuzzy match on codes |
| No nested mapping | Simple array of strings | Saves index storage, simpler queries |

---

## Known Limitations (POC Scope)

```
1. OpenSearch sync is near real-time (~30-60s), not instantaneous
2. POC uses public network access (production: VPC endpoints)
3. IAM policies are broad (production: least-privilege)
4. No pagination, sorting, or result limiting in queries
5. No audit logging or search analytics
6. No dead-letter queue for failed documents
7. No index versioning or reindex strategy
```

---

## Next Steps (Production Roadmap)

**Security & Networking:**
- VPC endpoints for OpenSearch Serverless
- Least-privilege IAM policies
- KMS customer-managed keys

**Operations & Reliability:**
- CloudWatch alarms for OSIS failures
- Dead-letter queue + retry strategy
- Index versioning and blue/green alias
- Reindex automation

**Backend API:**
- REST endpoint: `GET /claims/search?status=...&reasonCode=...`
- Input validation
- Response pagination
- Search audit logging

**Cost & Monitoring:**
- CloudWatch dashboards
- Cost monitoring and alerts
- Query performance analysis

---

## Timeline Estimate

| Phase | Duration | Notes |
|-------|----------|-------|
| Phase 2 (Terraform) | 30-45 min | Depends on initial AWS setup |
| Phase 3 (Indexing) | 10-15 min | Create mapping + index |
| Phase 4 (Sample Data) | 5-10 min | Insert + wait for sync |
| Phase 5 (Queries) | 20-30 min | Test all query types |
| Phase 6 (CRUD) | 10-15 min | Update + delete verification |
| **Total** | **~2 hours** | Includes validation + troubleshooting |

---

## Contingency Troubleshooting

**If OSIS pipeline fails to create:**
- Check region support (not all AWS regions support OSIS)
- Verify IAM role trusts `osis-pipelines.amazonaws.com`
- Use AWS Console DynamoDB blueprint to generate working YAML

**If data doesn't sync:**
- Check OSIS pipeline CloudWatch logs
- Verify DynamoDB Streams enabled
- Confirm PITR enabled if using export
- Check S3 bucket permissions

**If reasonCodes search returns no results:**
- Verify mapping uses `keyword` not `text`
- Check data format in OpenSearch (should be array of strings)
- Re-index if mapping changed

**If date range search fails:**
- Verify createdDate mapping is `type: date`
- Use ISO format dates: `2026-06-24`
- Check query syntax in date range filter
