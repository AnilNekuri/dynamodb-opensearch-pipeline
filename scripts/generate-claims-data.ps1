$ErrorActionPreference = "Stop"

Push-Location $PSScriptRoot
try {
  python .\generate-claims-data.py @args
  if ($LASTEXITCODE -ne 0) {
    throw "generate-claims-data.py failed with exit code $LASTEXITCODE"
  }
}
finally {
  Pop-Location
}
