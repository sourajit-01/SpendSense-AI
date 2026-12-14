[CmdletBinding()]
param(
  [string]$GoogleServicesJson,
  [switch]$Force
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $GoogleServicesJson) {
  $GoogleServicesJson = Join-Path $root 'android/app/google-services.json'
}
if (-not (Test-Path -LiteralPath $GoogleServicesJson -PathType Leaf)) {
  throw 'Download the Android google-services.json for dev.sourajit.spendsense and place it in android/app, or pass -GoogleServicesJson with the file path.'
}
$outFile = Join-Path $root 'firebase.client.json'
if ((Test-Path -LiteralPath $outFile) -and -not $Force) {
  throw 'firebase.client.json already exists. Re-run with -Force only if you want to replace it.'
}
$data = Get-Content -LiteralPath $GoogleServicesJson -Raw | ConvertFrom-Json
$client = @($data.client | Where-Object { $_.client_info.android_client_info.package_name -eq 'dev.sourajit.spendsense' })
if ($client.Count -ne 1) {
  throw 'The downloaded file must contain exactly one Android app entry for dev.sourajit.spendsense.'
}
$cfg = [ordered]@{
  FIREBASE_PROJECT_ID = [string]$data.project_info.project_id
  FIREBASE_APP_ID = [string]$client[0].client_info.mobilesdk_app_id
  FIREBASE_API_KEY = [string]$client[0].api_key[0].current_key
  FIREBASE_MESSAGING_SENDER_ID = [string]$data.project_info.project_number
  FIREBASE_STORAGE_BUCKET = [string]$data.project_info.storage_bucket
}
foreach ($key in @('FIREBASE_PROJECT_ID','FIREBASE_APP_ID','FIREBASE_API_KEY','FIREBASE_MESSAGING_SENDER_ID')) {
  if ([string]::IsNullOrWhiteSpace($cfg[$key])) { throw "Missing $key in google-services.json." }
}
$json = $cfg | ConvertTo-Json
[System.IO.File]::WriteAllText($outFile, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Output 'firebase.client.json created. Run: flutter run --dart-define-from-file=firebase.client.json'
