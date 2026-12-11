param([switch]$Apply)

$ErrorActionPreference = 'Stop'
$projectId = 'jva-safety'
$organizationId = 'WuRNtRXLWKSFrYVwLt4l'
$planId = 'FBhpNwYiPbS3YzP2oPqd'
$planTitle = '01 Demo Safety Plan Roof Replacement Rev3'
$planOwnerUid = 'NSiK8X3eT3bZC2PoXj3PJEGwXXf1'
$projectDocId = 'OUk18fOaOFwNbQTnUY8P'
$projectName = 'Roof Replacement'
$projectSourcePlanId = 'JGPYmLcMGLlwkG37j13t'
$bucket = 'jva-safety.firebasestorage.app'
$backup = 'gs://jva-safety-archive-585202248724/2026-12-06-clean-demo-reset-v4'
$api = "https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents"
$log = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\docs\clean-demo-reset-2026-12-06.log'))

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

function Get-StringField($Document, [string]$Name) {
  if ($null -eq $Document -or $null -eq $Document.fields) { return $null }
  return $Document.fields.PSObject.Properties[$Name].Value.stringValue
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
  $priorErrorAction = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $output = @(& gcloud storage ls -r $Uri 2>&1); $exitCode = $LASTEXITCODE }
  finally { $ErrorActionPreference = $priorErrorAction }
  if ($exitCode -eq 0) {
    $root = $Uri.TrimEnd('/')
    return @($output | ForEach-Object { "$($_)".Trim() } | Where-Object { $_ -and $_ -notmatch '/:$' -and $_.TrimEnd('/') -ne $root } | Select-Object -Unique)
  }
  if (($output | Out-String) -match 'One or more URLs matched no objects') { return @() }
  throw "Storage listing failed for $Uri`: $($output | Out-String)"
}

function Write-Log([string]$Text) {
  $line = "$(Get-Date -Format o) $Text"; Write-Output $line
  if ($Apply) { Add-Content -LiteralPath $log -Value $line -Encoding utf8 }
}

if ($projectId -ne 'jva-safety' -or $organizationId -ne 'WuRNtRXLWKSFrYVwLt4l') { throw 'Project or organization guard failed.' }
$headers = Get-Headers
$planPath = "organizations/$organizationId/safety_plans/$planId"
$plan = Get-Document $planPath $headers
if (-not $plan -or (Get-StringField $plan 'title') -ne $planTitle -or
    (Get-StringField $plan 'createdBy') -ne $planOwnerUid -or
    (Get-StringField $plan 'organizationId') -ne $organizationId) {
  throw "Exact current demo plan did not match all guards: $planId"
}
$projectPath = "organizations/$organizationId/projects/$projectDocId"
$projectDoc = Get-Document $projectPath $headers
if (-not $projectDoc -or (Get-StringField $projectDoc 'name') -ne $projectName -or
    (Get-StringField $projectDoc 'organizationId') -ne $organizationId -or
    $projectDoc.fields.derivedFrom.mapValue.fields.planId.stringValue -ne $projectSourcePlanId) {
  throw "Exact orphaned demo project did not match all guards: $projectDocId"
}

$versions = Get-Collection "$planPath/versions" $headers
$versionIds = @($versions | ForEach-Object { ($_.name -split '/')[-1] })
$documentIds = @(); foreach ($doc in (Get-Collection "$planPath/documents" $headers)) { $documentIds += ($doc.name -split '/')[-1] }
$notificationDocs = Get-Collection "organizations/$organizationId/notifications" $headers
$noticePaths = @($notificationDocs | Where-Object {
  $related = $_.fields.relatedEntityId.stringValue; $route = $_.fields.route.stringValue
  $related -eq $planId -or $versionIds -contains $related -or
  ($route -and ($route.Contains($planId) -or ($versionIds | Where-Object { $route.Contains($_) }).Count -gt 0))
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })
$notificationIds = @($noticePaths | ForEach-Object { ($_ -split '/')[-1] })
$eventDocs = Get-Collection "organizations/$organizationId/notification_events" $headers
$eventPaths = @($eventDocs | Where-Object {
  $sourceId = $_.fields.source.mapValue.fields.entityId.stringValue
  $notificationId = $_.fields.notificationId.stringValue
  $planId -eq $sourceId -or $versionIds -contains $sourceId -or $notificationIds -contains $notificationId
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })
$eventIds = @($eventPaths | ForEach-Object { ($_ -split '/')[-1] })
$deliveryDocs = Get-Collection "organizations/$organizationId/notification_deliveries" $headers
$deliveryPaths = @($deliveryDocs | Where-Object {
  $eventIds -contains $_.fields.eventId.stringValue -or $notificationIds -contains $_.fields.notificationId.stringValue
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })
$scheduleDocs = Get-Collection "organizations/$organizationId/work_schedules" $headers
$schedulePaths = @($scheduleDocs | Where-Object {
  $_.fields.baselinePlanId.stringValue -eq $planId -or $versionIds -contains $_.fields.baselineVersionId.stringValue
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })
$storagePrefix = "gs://$bucket/$planPath/"
$storageObjects = @(Get-StorageObjects $storagePrefix)
$profiles = Get-Collection 'users' $headers
$profileIds = @($profiles | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)

Write-Output "Project: $projectId | Organization: $organizationId"
Write-Output "Exact plan to delete recursively: $planPath | $planTitle"
Write-Output "Extracted plan versions: $($versionIds.Count) | source documents: $($documentIds.Count)"
Write-Output "Linked Gantt imports and AI runs/proposals are nested under those versions and will be deleted with them."
Write-Output "Exact old demo project to delete: $projectPath | $projectName | origin plan $projectSourcePlanId"
Write-Output "Linked notices/events/deliveries: $($noticePaths.Count)/$($eventPaths.Count)/$($deliveryPaths.Count)"
Write-Output "Schedules linked to this plan: $($schedulePaths.Count)"
Write-Output "Source Storage files to archive then remove: $($storageObjects.Count)"
Write-Output "User profile count to preserve: $($profileIds.Count); Auth accounts will be checked as exactly seven."
Write-Output 'Unrelated projects, plans, notifications, schedules, audit history, users, roles, memberships and operational quota records are preserved.'
if (-not $Apply) { Write-Output 'DRY RUN ONLY. No production data was changed.'; exit 0 }

$authBefore = Get-AuthCount
if ($authBefore -ne 7 -or $authBefore -ne $profileIds.Count) { throw "Expected seven intact Auth/profile accounts; found $authBefore/$($profileIds.Count). Aborted." }
if ((Get-StorageObjects "$backup/**").Count -gt 0) { throw "Backup path is not empty: $backup" }
& gcloud firestore export "$backup/firestore" --project=$projectId --collection-ids=safety_plans,projects,notifications,notification_events,notification_deliveries,work_schedules,audit_logs | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Firestore backup export failed; no deletion performed.' }
if (@(& gcloud storage ls "$backup/firestore/firestore.overall_export_metadata" 2>$null).Count -ne 1) { throw 'Firestore backup metadata not verified; no deletion performed.' }

$bucketPrefix = "gs://$bucket/"
foreach ($source in $storageObjects) {
  if (-not $source.StartsWith($storagePrefix)) { throw "Storage object escaped exact target: $source" }
  $hashBefore = (@(& gcloud storage hash $source --project=$projectId) | Where-Object { $_ -match '^(crc32c_hash|md5_hash):' }) -join '|'
  $destination = "$backup/storage/$($source.Substring($bucketPrefix.Length))"
  & gcloud storage cp $source $destination --project=$projectId | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Could not back up $source" }
  $hashAfter = (@(& gcloud storage hash $destination --project=$projectId) | Where-Object { $_ -match '^(crc32c_hash|md5_hash):' }) -join '|'
  if (-not $hashBefore -or $hashBefore -ne $hashAfter) { throw "Storage backup checksum mismatch: $source" }
}

Write-Log "BEGIN plan=$planId versions=$($versionIds -join ',') project=$projectDocId notices=$($noticePaths.Count) events=$($eventPaths.Count) deliveries=$($deliveryPaths.Count) schedules=$($schedulePaths.Count) files=$($storageObjects.Count) authUsers=$authBefore backup=$backup"
foreach ($path in $deliveryPaths + $eventPaths + $noticePaths) {
  & firebase firestore:delete $path --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Linked notification cleanup failed: $path" }
}
foreach ($path in $schedulePaths) {
  & firebase firestore:delete $path --recursive --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Schedule cleanup failed: $path" }
}
& firebase firestore:delete $planPath --recursive --project $projectId --database '(default)' --force | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Plan/extraction deletion failed: $planPath" }
& firebase firestore:delete $projectPath --recursive --project $projectId --database '(default)' --force | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Project deletion failed: $projectPath" }
if ($storageObjects.Count -gt 0) {
  & gcloud storage rm --recursive $storagePrefix --project=$projectId | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Storage cleanup failed: $storagePrefix" }
}

$authAfter = Get-AuthCount
$profilesAfter = Get-Collection 'users' (Get-Headers)
$profileIdsAfter = @($profilesAfter | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
if ($authAfter -ne 7 -or $authAfter -ne $authBefore -or ($profileIdsAfter -join ',') -ne ($profileIds -join ',')) { throw 'User preservation verification failed.' }
if ((Get-Document $planPath (Get-Headers)) -or (Get-Document $projectPath (Get-Headers))) { throw 'The exact demo plan or project still exists.' }
foreach ($path in $noticePaths + $eventPaths + $deliveryPaths) { if (Get-Document $path (Get-Headers)) { throw "Linked notification record still exists: $path" } }
if ((Get-StorageObjects $storagePrefix).Count -gt 0) { throw 'Source Storage files remain after deletion.' }
Write-Log "VERIFIED plan/project/extractions/source files and linked notices removed; seven Auth/profile accounts preserved; unrelated records preserved; backup=$backup"
