param([switch]$Apply)

$ErrorActionPreference = 'Stop'
$projectId = 'jva-safety'
$organizationId = 'WuRNtRXLWKSFrYVwLt4l'
$uploaderUid = 'NSiK8X3eT3bZC2PoXj3PJEGwXXf1'
$expectedTitle = '01 Demo Safety Plan Roof Replacement'
$planIds = @('CvFDjdKYewiLa2T1tJBO', 'm8i6PqSzKpHjwCz4SR6b')
$bucket = 'jva-safety.firebasestorage.app'
$storagePrefixes = $planIds | ForEach-Object {
  "gs://$bucket/organizations/$organizationId/safety_plans/$_/"
}
$storageObjects = @(
  "gs://$bucket/organizations/$organizationId/safety_plans/CvFDjdKYewiLa2T1tJBO/documents/Lza7UA3HVoY5kW2px7V1/wlcnctcOTsuNzZicOBxh/d8ac670320b93f04d50b25c400c736cade1f8fb73335b34c85effbe76b6c1298.pdf",
  "gs://$bucket/organizations/$organizationId/safety_plans/CvFDjdKYewiLa2T1tJBO/documents/PWSM7uwCaLHCO0E7R3LX/WntBw7JW0YOKBmRjhb1O/910d5c3eff4dbf0f49bdaae02dd1a8a0599971e3290a216a566d927563e1c6bc.xlsx",
  "gs://$bucket/organizations/$organizationId/safety_plans/CvFDjdKYewiLa2T1tJBO/documents/abGxslnHQV3VeAsrrEoE/eqNcExeMt8zTPCVSVlK8/4c77a823c59c31f657d3ae43470193730c9fae127c6b4cd2239a5c128d814e0e.pdf",
  "gs://$bucket/organizations/$organizationId/safety_plans/m8i6PqSzKpHjwCz4SR6b/documents/9gZSBbfXQi4VI0Yhas6d/dl0zuIaDlzSAXYoLAnen/d8ac670320b93f04d50b25c400c736cade1f8fb73335b34c85effbe76b6c1298.pdf",
  "gs://$bucket/organizations/$organizationId/safety_plans/m8i6PqSzKpHjwCz4SR6b/documents/HTLVUvxwVEfuRv8YE0HG/48IPtVKBvJsu6W5bEEK5/4c77a823c59c31f657d3ae43470193730c9fae127c6b4cd2239a5c128d814e0e.pdf"
)
$backup = 'gs://jva-safety-archive-585202248724/2026-12-06-demo-upload-reset'
$logPath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\docs\demo-upload-reset-2026-12-06.log'))
$firestoreBase = "https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents"

function Write-Log([string]$Message) {
  $line = "$(Get-Date -Format o) $Message"
  Write-Output $line
  if ($Apply) { Add-Content -LiteralPath $logPath -Value $line -Encoding utf8 }
}

function Get-AuthHeaders {
  $token = (gcloud auth print-access-token).Trim()
  if (-not $token) { throw 'Unable to obtain an authenticated Google Cloud access token.' }
  return @{ Authorization = "Bearer $token" }
}

function Get-Document([string]$Path, [hashtable]$Headers) {
  try {
    return (Invoke-WebRequest -TimeoutSec 30 -Uri "$firestoreBase/$Path" -Headers $Headers).Content | ConvertFrom-Json
  } catch {
    if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return $null }
    throw
  }
}

function Get-AuthCount {
  $temp = Join-Path $env:TEMP ("jva-safety-auth-{0}.json" -f [guid]::NewGuid().ToString('N'))
  try {
    & firebase auth:export $temp --project $projectId --format=json | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Firebase Auth export failed; user count cannot be verified.' }
    return @((Get-Content -Raw -LiteralPath $temp | ConvertFrom-Json).users).Count
  } finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
  }
}

function Get-StorageDigest([string]$Uri) {
  $result = @(& gcloud storage hash $Uri --project=$projectId)
  if ($LASTEXITCODE -ne 0) { throw "Could not compute Storage checksum: $Uri" }
  $crc = ($result | Where-Object { $_ -match '^crc32c_hash:' }) -replace '^crc32c_hash:\s*', ''
  $md5 = ($result | Where-Object { $_ -match '^md5_hash:' }) -replace '^md5_hash:\s*', ''
  if (-not $crc -or -not $md5) { throw "Storage checksum output was incomplete: $Uri" }
  return "$crc|$md5"
}

function Get-StorageObjects([string]$Uri) {
  $priorErrorAction = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $output = @(& gcloud storage ls -r $Uri 2>&1)
    $exitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $priorErrorAction
  }
  if ($exitCode -eq 0) { return @($output | ForEach-Object { "$_" }) }
  $message = $output | Out-String
  if ($message -match 'One or more URLs matched no objects') { return @() }
  throw "Storage listing failed for $Uri`: $message"
}

if ($projectId -ne 'jva-safety') { throw 'Project guard failed.' }
Write-Output "Project: $projectId"
Write-Output "Backup destination: $backup"
Write-Output 'Only the two verified demo plans, their descendants, and their exact Storage prefixes are in scope:'
$planIds | ForEach-Object { Write-Output "  organizations/$organizationId/safety_plans/$_" }
Write-Output 'Exact uploaded files to back up and remove:'
$storageObjects | ForEach-Object { Write-Output "  $_" }
Write-Output 'User accounts, profiles, roles, memberships, unrelated sites/projects, notifications, and audit history are preserved.'
if (-not $Apply) {
  Write-Output 'DRY RUN ONLY. No production data was changed. Re-run with -Apply to execute this fixed manifest.'
  exit 0
}

$headers = Get-AuthHeaders
$authCountBefore = Get-AuthCount
$userRootBefore = Get-Document 'users' $headers
$profileIdsBefore = @($userRootBefore.documents | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
if ($authCountBefore -ne $profileIdsBefore.Count) {
  throw "Auth/profile count mismatch ($authCountBefore vs $($profileIdsBefore.Count)); cleanup aborted."
}

$existingPlans = @()
foreach ($planId in $planIds) {
  $plan = Get-Document "organizations/$organizationId/safety_plans/$planId" $headers
  if (-not $plan) { continue }
  if ($plan.fields.organizationId.stringValue -ne $organizationId -or
      $plan.fields.title.stringValue -ne $expectedTitle -or
      $plan.fields.createdBy.stringValue -ne $uploaderUid -or
      $plan.fields.projectId.stringValue -or
      $plan.fields.siteId.stringValue) {
    throw "Plan identity or links changed ($planId); cleanup aborted."
  }
  $existingPlans += $planId
}

# Preserve the one already-read review notification and all audit/event history.
$archiveMetadata = "$backup/firestore/firestore.overall_export_metadata"
if ((Get-StorageObjects $backup).Count -gt 0) {
  throw "Backup destination already contains data ($backup); cleanup aborted."
}
& gcloud firestore export "$backup/firestore" --project=$projectId `
  --collection-ids=safety_plans,safety_plan_upload_sessions,notifications | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Fresh Firestore export failed; cleanup aborted.' }
if ((Get-StorageObjects $archiveMetadata).Count -ne 1) {
  throw 'Fresh Firestore backup metadata was not verified; cleanup aborted.'
}
Write-Log "Verified Firestore backup: $archiveMetadata"

$bucketPrefix = "gs://$bucket/"
foreach ($source in $storageObjects) {
  if ((Get-StorageObjects $source).Count -ne 1) {
    throw "A manifested upload is missing or ambiguous; cleanup aborted: $source"
  }
  $digest = Get-StorageDigest $source
  $destination = "$backup/storage/$($source.Substring($bucketPrefix.Length))"
  & gcloud storage cp $source $destination --project=$projectId | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Storage backup copy failed: $source" }
  if ((Get-StorageDigest $destination) -ne $digest) {
    throw "Storage backup checksum mismatch; cleanup aborted: $source"
  }
  Write-Log "Backed up and checksum-verified: $source"
}

Write-Log "BEGIN project=$projectId authUsersBefore=$authCountBefore plans=$($existingPlans -join ',') backup=$backup"
foreach ($planId in $existingPlans) {
  $path = "organizations/$organizationId/safety_plans/$planId"
  & firebase firestore:delete $path --recursive --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Firestore deletion failed: $path" }
  if (Get-Document $path (Get-AuthHeaders)) { throw "Plan still exists after deletion: $path" }
  Write-Log "Deleted recursively: $path"
}

foreach ($storagePrefix in $storagePrefixes) {
  $remaining = Get-StorageObjects "${storagePrefix}**"
  if ($remaining.Count -gt 0) {
    & gcloud storage rm --recursive $storagePrefix --project=$projectId | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Storage deletion failed: $storagePrefix" }
  }
  $after = Get-StorageObjects "${storagePrefix}**"
  if ($after.Count -gt 0) { throw "Storage objects remain: $storagePrefix" }
  Write-Log "Verified empty Storage prefix: $storagePrefix"
}

$authCountAfter = Get-AuthCount
$userRootAfter = Get-Document 'users' (Get-AuthHeaders)
$profileIdsAfter = @($userRootAfter.documents | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
if ($authCountAfter -ne $authCountBefore -or ($profileIdsBefore -join ',') -ne ($profileIdsAfter -join ',')) {
  throw "User preservation verification failed: Auth $authCountBefore->$authCountAfter; profile IDs changed."
}
Write-Log "VERIFIED authUsersAfter=$authCountAfter profileIdsUnchanged=true"
Write-Log 'END notifications and audit/event/delivery history preserved.'
