#!/usr/bin/env bash
set -euo pipefail

AWS_PROFILE="${AWS_PROFILE:-}"
AWS_REGION="${AWS_REGION:-us-east-1}"
TABLE_NAME="${TABLE_NAME:-claims-search-poc-poc-claims}"

put_claim() {
  local item_json="$1"
  local item_file
  item_file="$(mktemp)"
  printf '%s\n' "$item_json" > "$item_file"
  local aws_args=(dynamodb put-item --region "$AWS_REGION" --table-name "$TABLE_NAME" --item "file://$item_file")
  if [[ -n "$AWS_PROFILE" ]]; then
    aws_args=(--profile "$AWS_PROFILE" "${aws_args[@]}")
  fi
  aws "${aws_args[@]}"
  rm -f "$item_file"
}

if [[ -n "$AWS_PROFILE" ]]; then
  echo "Loading sample claims into $TABLE_NAME ($AWS_REGION) using profile $AWS_PROFILE..."
else
  echo "Loading sample claims into $TABLE_NAME ($AWS_REGION) using the default credential chain..."
fi

put_claim '{
  "claimId": {"S": "CLM1001"},
  "disputeId": {"S": "DSP5001"},
  "status": {"S": "OPEN"},
  "claimType": {"S": "MEDICAL"},
  "memberName": {"S": "Avery Johnson"},
  "providerName": {"S": "Metro Emergency Transport"},
  "serviceCodes": {"L": [{"S": "A0430"}, {"S": "A0428"}]},
  "reasonCodes": {"L": [{"S": "RC101"}, {"S": "RC205"}, {"S": "RC310"}]},
  "createdDate": {"S": "2026-06-20"},
  "description": {"S": "Emergency ambulance transport claim with incomplete prior authorization documentation."}
}'

put_claim '{
  "claimId": {"S": "CLM1002"},
  "disputeId": {"S": "DSP5002"},
  "status": {"S": "PENDING"},
  "claimType": {"S": "DENTAL"},
  "memberName": {"S": "Jordan Smith"},
  "providerName": {"S": "Northside Dental Group"},
  "serviceCodes": {"L": [{"S": "D0120"}, {"S": "D1110"}]},
  "reasonCodes": {"L": [{"S": "RC205"}, {"S": "RC400"}]},
  "createdDate": {"S": "2026-06-22"},
  "description": {"S": "Dental claim pending review because provider billing details require validation."}
}'

put_claim '{
  "claimId": {"S": "CLM1003"},
  "disputeId": {"S": "DSP5003"},
  "status": {"S": "CLOSED"},
  "claimType": {"S": "MEDICAL"},
  "memberName": {"S": "Taylor Lee"},
  "providerName": {"S": "City Ambulance Services"},
  "serviceCodes": {"L": [{"S": "A0430"}, {"S": "A0425"}]},
  "reasonCodes": {"L": [{"S": "RC310"}]},
  "createdDate": {"S": "2026-06-24"},
  "description": {"S": "Closed ambulance mileage claim after documentation review."}
}'

echo "Sample data load complete."
