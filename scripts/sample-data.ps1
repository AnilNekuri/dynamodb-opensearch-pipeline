$ErrorActionPreference = "Stop"

$ProfileName = $env:AWS_PROFILE
$Region = if ($env:AWS_REGION) { $env:AWS_REGION } else { "us-east-1" }
$TableName = if ($env:TABLE_NAME) { $env:TABLE_NAME } else { "claims-search-poc-poc-claims" }

function Put-Claim {
  param(
    [Parameter(Mandatory = $true)]
    [string]$ItemJson
  )

  $itemFile = [System.IO.Path]::GetTempFileName()
  try {
    Set-Content -Path $itemFile -Value $ItemJson -Encoding ascii
    $awsArgs = @("dynamodb", "put-item", "--region", $Region, "--table-name", $TableName, "--item", "file://$itemFile")
    if ($ProfileName) {
      $awsArgs = @("--profile", $ProfileName) + $awsArgs
    }
    aws @awsArgs | Out-Null
    if ($LASTEXITCODE -ne 0) {
      throw "aws dynamodb put-item failed with exit code $LASTEXITCODE"
    }
  }
  finally {
    Remove-Item -Path $itemFile -Force -ErrorAction SilentlyContinue
  }
}

$profileLabel = if ($ProfileName) { $ProfileName } else { "default credential chain" }
Write-Host "Loading sample claims into $TableName ($Region) using $profileLabel..."

Put-Claim @'
{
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
}
'@

Put-Claim @'
{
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
}
'@

Put-Claim @'
{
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
}
'@

Write-Host "Sample data load complete."
