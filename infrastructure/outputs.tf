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
