param([switch]$Apply)

$ErrorActionPreference = 'Stop'
$projectId = 'jva-safety'
$organizationId = 'WuRNtRXLWKSFrYVwLt4l'
$demoOwnerUid = 'NSiK8X3eT3bZC2PoXj3PJEGwXXf1'
$demoTitle = '01 Demo Safety Plan Roof Replacement'
$bucket = 'jva-safety.firebasestorage.app'
$backup = 'gs://jva-safety-archive-585202248724/2026-12-06-revision2-reupload'
$log = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\docs\demo-reupload-reset-2026-12-06.log'))
$api = "https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents"

function Get-Headers {
  $accessToken = (gcloud auth print-access-token).Trim()
  if (-not $accessToken) { throw 'Could not authenticate to the selected Firebase project.' }
  return @{ Authorization = "Bearer $accessToken" }
}

function Get-Document([string]$Path, [hashtable]$Headers) {
  try { return (Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri "$api/$Path" -Headers $Headers).Content | ConvertFrom-Json }
  catch { if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return $null }; throw }
}

function Get-Collection([string]$Path, [hashtable]$Headers) {
  $all = @(); $pageToken = $null
  do {
    $uri = "$api/$Path`?pageSize=100"
    if ($pageToken) { $uri += '&pageToken=' + [uri]::EscapeDataString($pageToken) }
    $page = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri $uri -Headers $Headers).Content | ConvertFrom-Json
    $all += @($page.documents)
    $pageToken = $page.nextPageToken
  } while ($pageToken)
  return $all
}

function Get-AuthCount {
  $tempFile = Join-Path $env:TEMP ("jva-users-{0}.json" -f [guid]::NewGuid().ToString('N'))
  try {
    & firebase auth:export $tempFile --project $projectId --format=json | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not verify Firebase Authentication accounts.' }
    return @((Get-Content -Raw -LiteralPath $tempFile | ConvertFrom-Json).users).Count
  } finally { if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force } }
}

function Get-StorageObjects([string]$Uri) {
  $priorErrorAction = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $output = @(& gcloud storage ls -r $Uri 2>&1)
    $exitCode = $LASTEXITCODE
  } finally { $ErrorActionPreference = $priorErrorAction }
  if ($exitCode -eq 0) { return @($output | ForEach-Object { "$_" }) }
  $message = $output | Out-String
  if ($message -match 'One or more URLs matched no objects') { return @() }
  throw "Storage listing failed for $Uri`: $message"
}

function Write-Log([string]$Text) {
  $line = "$(Get-Date -Format o) $Text"; Write-Output $line
  if ($Apply) { Add-Content -LiteralPath $log -Value $line -Encoding utf8 }
}

if ($projectId -ne 'jva-safety') { throw 'Project guard failed.' }
$headers = Get-Headers
$planDocs = Get-Collection "organizations/$organizationId/safety_plans" $headers
$plans = @($planDocs | Where-Object {
  $_.fields.title.stringValue -eq $demoTitle -and
  $_.fields.createdBy.stringValue -eq $demoOwnerUid -and
  $_.fields.organizationId.stringValue -eq $organizationId
})
if ($plans.Count -gt 5) { throw 'More than five matching demo plans; refusing ambiguous deletion.' }
$planIds = @($plans | ForEach-Object { ($_.name -split '/')[-1] })
$planPaths = @($planIds | ForEach-Object { "organizations/$organizationId/safety_plans/$_" })
$notifications = Get-Collection "organizations/$organizationId/notifications" $headers
$noticePaths = @($notifications | Where-Object {
  $route = $_.fields.route.stringValue
  $related = $_.fields.relatedEntityId.stringValue
  $planIds -contains $related -or ($route -match '[?&]plan=([A-Za-z0-9_-]+)' -and $planIds -contains $Matches[1])
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })
$storagePrefixes = @($planIds | ForEach-Object { "gs://$bucket/organizations/$organizationId/safety_plans/$_/" })

Write-Output "Project: $projectId"
Write-Output 'Matched demo plans (exact title, organization and Admin provenance):'
$planPaths | ForEach-Object { Write-Output "  $_" }
Write-Output 'Only in-app notification records directly linked to those plans will be deleted:'
$noticePaths | ForEach-Object { Write-Output "  $_" }
Write-Output 'Exact plan Storage prefixes:'
$storagePrefixes | ForEach-Object { Write-Output "  $_" }
Write-Output 'All seven Auth users, profiles, roles, memberships, unrelated notifications, audit/event/delivery history and unrelated data are preserved.'
if (-not $Apply) { Write-Output 'DRY RUN ONLY. No production data was changed.'; exit 0 }

$authBefore = Get-AuthCount
$profilesBefore = Get-Collection 'users' $headers
$profileIdsBefore = @($profilesBefore | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
if ($authBefore -ne $profileIdsBefore.Count) { throw "Auth/profile count mismatch $authBefore/$($profileIdsBefore.Count); aborted." }
if ((Get-StorageObjects "$backup/**").Count -gt 0) { throw "Backup path is not empty: $backup" }

& gcloud firestore export "$backup/firestore" --project=$projectId --collection-ids=safety_plans,notifications | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Firestore backup export failed; no deletion performed.' }
if (@(& gcloud storage ls "$backup/firestore/firestore.overall_export_metadata" 2>$null).Count -ne 1) { throw 'Firestore backup metadata not verified; no deletion performed.' }

$bucketPrefix = "gs://$bucket/"
foreach ($prefix in $storagePrefixes) {
  $objects = @(& gcloud storage ls -r "${prefix}**" 2>$null)
  foreach ($source in $objects) {
    if (-not $source.StartsWith($prefix)) { throw "Storage listing escaped target prefix: $source" }
    $source = "$source".Trim()
    $hashBefore = (@(& gcloud storage hash $source --project=$projectId) | Where-Object { $_ -match '^(crc32c_hash|md5_hash):' }) -join '|'
    $destination = "$backup/storage/$($source.Substring($bucketPrefix.Length))"
    & gcloud storage cp $source $destination --project=$projectId | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not back up $source" }
    $hashAfter = (@(& gcloud storage hash $destination --project=$projectId) | Where-Object { $_ -match '^(crc32c_hash|md5_hash):' }) -join '|'
    if (-not $hashBefore -or $hashBefore -ne $hashAfter) { throw "Storage backup checksum mismatch: $source" }
    Write-Log "Backed up and checksum verified $source"
  }
}

Write-Log "BEGIN planIds=$($planIds -join ',') notifications=$($noticePaths.Count) authUsers=$authBefore backup=$backup"
foreach ($path in $planPaths) {
  & firebase firestore:delete $path --recursive --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Plan deletion failed: $path" }
  Write-Log "Deleted plan and descendants $path"
}
foreach ($path in $noticePaths) {
  & firebase firestore:delete $path --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Notification deletion failed: $path" }
  Write-Log "Deleted linked inbox notification $path"
}
foreach ($prefix in $storagePrefixes) {
  & gcloud storage rm --recursive $prefix --project=$projectId | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Storage cleanup failed: $prefix" }
  Write-Log "Removed exact plan Storage prefix $prefix"
}
$authAfter = Get-AuthCount
$profilesAfter = Get-Collection 'users' (Get-Headers)
$profileIdsAfter = @($profilesAfter | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
if ($authAfter -ne $authBefore -or ($profileIdsAfter -join ',') -ne ($profileIdsBefore -join ',')) { throw 'User preservation verification failed.' }
Write-Log "VERIFIED auth users $authBefore->$authAfter; profiles unchanged"
