$ErrorActionPreference = "Stop"

Push-Location $PSScriptRoot
try {
  python .\create-index.py
  if ($LASTEXITCODE -ne 0) {
    throw "python create-index.py failed with exit code $LASTEXITCODE"
  }
}
finally {
  Pop-Location
}
