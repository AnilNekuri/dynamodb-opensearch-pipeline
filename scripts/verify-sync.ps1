$ErrorActionPreference = "Stop"

Push-Location $PSScriptRoot
try {
  python .\verify-sync.py
  if ($LASTEXITCODE -ne 0) {
    throw "verify-sync.py failed with exit code $LASTEXITCODE"
  }
}
finally {
  Pop-Location
}
