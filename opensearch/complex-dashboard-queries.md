# Complex OpenSearch Dashboard Queries

Use these in OpenSearch Dashboards Dev Tools:

```text
https://34lb2v2wk090fugiqvul.us-east-1.aoss.amazonaws.com/_dashboards
```

Index:

```text
claims-index
```

These queries use `match` because the live index is currently matching fields such as `claimId` that way.

## 1. Reason Code + Status + Date Range

```json
GET claims-index/_search
{
  "size": 10,
  "query": {
    "bool": {
      "must": [
        { "match": { "reasonCodes": "R0002" } },
        { "match": { "status": "PENDING" } }
      ],
      "filter": [
        {
          "range": {
            "createdDate": {
              "gte": "2026-01-01",
              "lte": "2026-06-24"
            }
          }
        }
      ]
    }
  },
  "sort": [
    { "createdDate": { "order": "desc" } }
  ]
}
```

## 2. Two Reason Codes + Medical Claims

```json
GET claims-index/_search
{
  "size": 10,
  "query": {
    "bool": {
      "must": [
        { "match": { "claimType": "MEDICAL" } }
      ],
      "should": [
        { "match": { "reasonCodes": "R0005" } },
        { "match": { "reasonCodes": "R0007" } }
      ],
      "minimum_should_match": 1
    }
  },
  "sort": [
    { "createdDate": { "order": "desc" } },
    { "claimId": { "order": "asc" } }
  ]
}
```

If sorting by `claimId` fails, remove this line because the live field may be mapped as `text`:

```json
{ "claimId": { "order": "asc" } }
```

## 3. Text Search + Reason Code + Sort By Relevance

```json
GET claims-index/_search
{
  "size": 10,
  "query": {
    "bool": {
      "must": [
        {
          "multi_match": {
            "query": "documentation mismatch",
            "fields": ["description", "providerName", "memberName"]
          }
        },
        { "match": { "reasonCodes": "R0005" } }
      ]
    }
  },
  "sort": [
    { "_score": { "order": "desc" } },
    { "createdDate": { "order": "desc" } }
  ]
}
```

## 4. Provider Search + Two Reason Codes + Status

```json
GET claims-index/_search
{
  "size": 10,
  "query": {
    "bool": {
      "must": [
        {
          "match": {
            "providerName": "Summit Orthopedic Clinic"
          }
        },
        {
          "match": {
            "status": "IN_REVIEW"
          }
        }
      ],
      "should": [
        { "match": { "reasonCodes": "R0005" } },
        { "match": { "reasonCodes": "R0007" } }
      ],
      "minimum_should_match": 1
    }
  },
  "sort": [
    { "createdDate": { "order": "desc" } }
  ]
}
```

## 5. Complex Search Across Text + Reason Codes + Date Range

```json
GET claims-index/_search
{
  "size": 10,
  "query": {
    "bool": {
      "must": [
        {
          "multi_match": {
            "query": "ambulance transport",
            "fields": [
              "description",
              "providerName"
            ]
          }
        }
      ],
      "should": [
        { "match": { "reasonCodes": "R0001" } },
        { "match": { "reasonCodes": "R0003" } }
      ],
      "minimum_should_match": 1,
      "filter": [
        {
          "range": {
            "createdDate": {
              "gte": "2019-01-01",
              "lte": "2026-12-31"
            }
          }
        }
      ]
    }
  },
  "sort": [
    { "_score": { "order": "desc" } },
    { "createdDate": { "order": "desc" } }
  ]
}
```
