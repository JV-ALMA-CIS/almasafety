param([switch]$Apply)

$ErrorActionPreference = 'Stop'
$projectId = 'jva-safety'
$organizationId = 'WuRNtRXLWKSFrYVwLt4l'
$demoOwnerUid = 'NSiK8X3eT3bZC2PoXj3PJEGwXXf1'
$demoPlanId = 'JGPYmLcMGLlwkG37j13t'
$demoTitle = '01 Demo Safety Plan Roof Replacement (1)'
$bucket = 'jva-safety.firebasestorage.app'
$backup = 'gs://jva-safety-archive-585202248724/2026-12-06-revision2-complete-demo-reset-v3'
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
  $priorErrorAction = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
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
$planPath = "organizations/$organizationId/safety_plans/$demoPlanId"
$plan = Get-Document $planPath $headers
if (-not $plan -or (Get-StringField $plan 'title') -ne $demoTitle -or
    (Get-StringField $plan 'createdBy') -ne $demoOwnerUid -or
    (Get-StringField $plan 'organizationId') -ne $organizationId) {
  throw "Exact old demo plan did not match all guards: $demoPlanId"
}
$planIds = @($demoPlanId)
$versions = Get-Collection "$planPath/versions" $headers
$versionIds = @($versions | ForEach-Object { ($_.name -split '/')[-1] })
$siteId = Get-StringField $plan 'siteId'
if (-not $siteId) { throw 'The old demo plan has no linked site; refusing an incomplete reset.' }
$sitePath = "organizations/$organizationId/sites/$siteId"
$site = Get-Document $sitePath $headers
if (-not $site -or $site.fields.activeBaseline.mapValue.fields.planId.stringValue -ne $demoPlanId) {
  throw "The linked site is missing or its current baseline is not this demo plan: $siteId"
}

$scheduleDocs = Get-Collection "organizations/$organizationId/work_schedules" $headers
$schedulePaths = @($scheduleDocs | Where-Object {
  $_.fields.siteId.stringValue -eq $siteId -or
  $_.fields.baselinePlanId.stringValue -eq $demoPlanId -or
  $versionIds -contains $_.fields.baselineVersionId.stringValue
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })
$scheduleIds = @($schedulePaths | ForEach-Object { ($_ -split '/')[-1] })
$briefingDocs = Get-Collection "$sitePath/daily_briefings" $headers
$briefingIds = @($briefingDocs | ForEach-Object { ($_.name -split '/')[-1] })
$linkedIds = @($planIds + $versionIds + $scheduleIds + $briefingIds + $siteId | Select-Object -Unique)

$notificationDocs = Get-Collection "organizations/$organizationId/notifications" $headers
$noticePaths = @($notificationDocs | Where-Object {
  $related = $_.fields.relatedEntityId.stringValue
  $route = $_.fields.route.stringValue
  $linkedIds -contains $related -or
  ($route -and ($linkedIds | Where-Object { $route.Contains($_) }).Count -gt 0)
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })
$notificationIds = @($noticePaths | ForEach-Object { ($_ -split '/')[-1] })

$eventDocs = Get-Collection "organizations/$organizationId/notification_events" $headers
$eventPaths = @($eventDocs | Where-Object {
  $sourceId = $_.fields.source.mapValue.fields.entityId.stringValue
  $notificationId = $_.fields.notificationId.stringValue
  $linkedIds -contains $sourceId -or $notificationIds -contains $notificationId
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })
$eventIds = @($eventPaths | ForEach-Object { ($_ -split '/')[-1] })
$deliveryDocs = Get-Collection "organizations/$organizationId/notification_deliveries" $headers
$deliveryPaths = @($deliveryDocs | Where-Object {
  $eventIds -contains $_.fields.eventId.stringValue -or
  $notificationIds -contains $_.fields.notificationId.stringValue
} | ForEach-Object { $_.name -replace '^projects/[^/]+/databases/\(default\)/documents/', '' })

$profileDocs = Get-Collection 'users' $headers
$profileIds = @($profileDocs | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
$membershipChanges = @()
foreach ($uid in $profileIds) {
  $membershipPath = "users/$uid/memberships/$organizationId"
  $membership = Get-Document $membershipPath $headers
  $siteIds = @($membership.fields.siteIds.arrayValue.values | ForEach-Object { $_.stringValue })
  if ($siteIds -contains $siteId) {
    $membershipChanges += [pscustomobject]@{ Path = $membershipPath; RemainingSiteIds = @($siteIds | Where-Object { $_ -ne $siteId }) }
  }
}

$log = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\docs\demo-workflow-reset-2026-12-06.log'))
$storagePrefixes = @("gs://$bucket/organizations/$organizationId/safety_plans/$demoPlanId/", "gs://$bucket/organizations/$organizationId/sites/$siteId/")
$storageObjects = @($storagePrefixes | ForEach-Object { Get-StorageObjects $_ })

Write-Output "Project: $projectId | Organization: $organizationId"
Write-Output "Exact matched plan: $planPath | $demoTitle"
Write-Output "Linked site: $sitePath | baseline plan guard passed"
Write-Output "Linked baseline versions: $($versionIds -join ', ')"
Write-Output "Schedules to recursively delete ($($schedulePaths.Count)):"; $schedulePaths | ForEach-Object { Write-Output "  $_" }
Write-Output "Daily briefing records to recursively delete: $($briefingIds.Count)"
Write-Output "Linked inbox notifications/events/deliveries: $($noticePaths.Count)/$($eventPaths.Count)/$($deliveryPaths.Count)"
Write-Output "Membership site assignments to remove (roles/status retained): $($membershipChanges.Count)"
Write-Output "Storage objects to archive then remove: $($storageObjects.Count)"
Write-Output 'The exact demo site and its descendants will be removed. User accounts, roles, audit logs, project records, and unrelated data are preserved.'
if (-not $Apply) { Write-Output 'DRY RUN ONLY. No production data was changed.'; exit 0 }

$authBefore = Get-AuthCount
if ($authBefore -ne $profileIds.Count -or $authBefore -ne 7) { throw "Expected seven intact Auth/profile accounts; found $authBefore/$($profileIds.Count). Aborted." }
if ((Get-StorageObjects "$backup/**").Count -gt 0) { throw "Backup path is not empty: $backup" }

& gcloud firestore export "$backup/firestore" --project=$projectId --collection-ids=safety_plans,notifications,notification_events,notification_deliveries,work_schedules,daily_briefings,sites,memberships,audit_logs | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Firestore backup export failed; no deletion performed.' }
if (@(& gcloud storage ls "$backup/firestore/firestore.overall_export_metadata" 2>$null).Count -ne 1) { throw 'Firestore backup metadata not verified; no deletion performed.' }

$bucketPrefix = "gs://$bucket/"
foreach ($source in $storageObjects) {
  if (-not ($storagePrefixes | Where-Object { $source.StartsWith($_) })) { throw "Storage object escaped exact targets: $source" }
  $hashBefore = (@(& gcloud storage hash $source --project=$projectId) | Where-Object { $_ -match '^(crc32c_hash|md5_hash):' }) -join '|'
  $destination = "$backup/storage/$($source.Substring($bucketPrefix.Length))"
  & gcloud storage cp $source $destination --project=$projectId | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Could not back up $source" }
  $hashAfter = (@(& gcloud storage hash $destination --project=$projectId) | Where-Object { $_ -match '^(crc32c_hash|md5_hash):' }) -join '|'
  if (-not $hashBefore -or $hashBefore -ne $hashAfter) { throw "Storage backup checksum mismatch: $source" }
}

Write-Log "BEGIN plan=$demoPlanId site=$siteId versions=$($versionIds -join ',') schedules=$($scheduleIds -join ',') briefings=$($briefingIds.Count) notifications=$($noticePaths.Count) events=$($eventPaths.Count) deliveries=$($deliveryPaths.Count) memberships=$($membershipChanges.Count) authUsers=$authBefore backup=$backup"
foreach ($path in $deliveryPaths + $eventPaths + $noticePaths) {
  & firebase firestore:delete $path --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Linked notification cleanup failed: $path" }
}
foreach ($path in $schedulePaths) {
  & firebase firestore:delete $path --recursive --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Schedule cleanup failed: $path" }
}
foreach ($path in @($sitePath, $planPath)) {
  & firebase firestore:delete $path --recursive --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Demo record cleanup failed: $path" }
}
foreach ($change in $membershipChanges) {
  $values = @($change.RemainingSiteIds | ForEach-Object { @{ stringValue = $_ } })
  $body = @{ fields = @{ siteIds = @{ arrayValue = @{ values = $values } } } } | ConvertTo-Json -Depth 12 -Compress
  $uri = "$api/$($change.Path)?updateMask.fieldPaths=siteIds"
  Invoke-WebRequest -UseBasicParsing -Method Patch -Uri $uri -Headers $headers -ContentType 'application/json' -Body $body | Out-Null
}
foreach ($prefix in $storagePrefixes) {
  $prefixObjects = @($storageObjects | Where-Object { $_.StartsWith($prefix) })
  if ($prefixObjects.Count -eq 0) { Write-Log "No Storage objects under $prefix"; continue }
  & gcloud storage rm --recursive $prefix --project=$projectId | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Storage cleanup failed: $prefix" }
}

$authAfter = Get-AuthCount
$profilesAfter = Get-Collection 'users' (Get-Headers)
$profileIdsAfter = @($profilesAfter | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
if ($authAfter -ne 7 -or $authAfter -ne $authBefore -or ($profileIdsAfter -join ',') -ne ($profileIds -join ',')) { throw 'User preservation verification failed.' }
if ((Get-Document $planPath (Get-Headers)) -or (Get-Document $sitePath (Get-Headers))) { throw 'Demo plan or site still exists after cleanup.' }
Write-Log "VERIFIED auth users $authBefore->$authAfter; profile IDs unchanged; exact old plan, site, schedule, notification, and storage scope removed"
