$ErrorActionPreference = "Stop"

Push-Location $PSScriptRoot
try {
  python .\load-claims-data.py @args
  if ($LASTEXITCODE -ne 0) {
    throw "load-claims-data.py failed with exit code $LASTEXITCODE"
  }
}
finally {
  Pop-Location
}
