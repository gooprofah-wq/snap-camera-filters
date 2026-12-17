# Runs the local mock cloud server on port 8000 (accessible from Emulator & Wi-Fi devices)
param([int]$Port = 8000)

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Write-Host "Starting Snap Nadeen Local Cloud Server on port $Port..." -ForegroundColor Cyan
dart run "$scriptDir\server.dart" $Port
