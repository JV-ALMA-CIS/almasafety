param([switch]$Apply)

$ErrorActionPreference = 'Stop'
$projectId = 'jva-safety'
$organizationId = 'WuRNtRXLWKSFrYVwLt4l'
$projectDocId = 'MIYxN0Vqj7rc9RQs9dJV'
$siteId = 'Yk7cYaOFg0W3e6fhFusB'
$planId = '80PtX7QxsPTmbbJEsFEz'
$backup = 'gs://jva-safety-archive-585202248724/2026-12-05-pre-demo-reset'
$logPath = Join-Path $PSScriptRoot '..\docs\demo-reset-2026-12-05-deletion.log'
$logPath = [IO.Path]::GetFullPath($logPath)
$firestoreBase = "https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents"

$documents = @(
  "organizations/$organizationId/sites/$siteId",
  "organizations/$organizationId/work_schedules/${siteId}_2026-11-30",
  "organizations/$organizationId/briefing_requirements/DOepWGsEjlgijr1DG8HG_4nCCwP05Xw58anpsh57f_yzTU3X6IQQaHsXctDfGCaDrh6I12",
  "organizations/$organizationId/briefing_requirements/LlnqH4TpAbhIvp89fdrd_4nCCwP05Xw58anpsh57f_yzTU3X6IQQaHsXctDfGCaDrh6I12",
  "organizations/$organizationId/safety_plan_upload_sessions/FqMPubPKBcCBngSNFuCE",
  "organizations/$organizationId/safety_plan_upload_sessions/Oo9wZLYanAeh2CDRWFWv",
  "organizations/$organizationId/safety_plan_upload_sessions/yJ90CwXXRqVzuAFxK643",
  "organizations/$organizationId/notifications/brief-new-DOepWGsEjlgijr1DG8HG_4nCCwP05Xw58anpsh57f_yzTU3X6IQQaHsXctDfGCaDrh6I12-yzTU3X6IQQaHsXctDfGCaDrh6I12",
  "organizations/$organizationId/notifications/brief-new-LlnqH4TpAbhIvp89fdrd_4nCCwP05Xw58anpsh57f_yzTU3X6IQQaHsXctDfGCaDrh6I12-yzTU3X6IQQaHsXctDfGCaDrh6I12",
  "organizations/$organizationId/notifications/brief-remind-$siteId-2026-12-04-yzTU3X6IQQaHsXctDfGCaDrh6I12",
  "organizations/$organizationId/notifications/week-videos-$siteId-2026-12-04-evening-yzTU3X6IQQaHsXctDfGCaDrh6I12",
  "organizations/$organizationId/notifications/week-videos-$siteId-2026-12-05-morning-yzTU3X6IQQaHsXctDfGCaDrh6I12",
  "organizations/$organizationId/safety_plans/$planId",
  "organizations/$organizationId/projects/$projectDocId"
)

$storageObjects = @(
  'gs://jva-safety.firebasestorage.app/organizations/WuRNtRXLWKSFrYVwLt4l/safety_plans/80PtX7QxsPTmbbJEsFEz/documents/LdZABBy1A3BpMbYGQOaw/2bHYlL2W80tFs2YKG6lo/a4fa140bfc6ddcb2362c9b249da9b805c4756188bfb41e4e1901b00962c9.pdf',
  'gs://jva-safety.firebasestorage.app/organizations/WuRNtRXLWKSFrYVwLt4l/safety_plans/80PtX7QxsPTmbbJEsFEz/documents/ojJbdzan3TzUhDNQrr6p/Ljoh2vNZa3aLEXxrOsi9/a4fa140bfc6ddcb2362c9b249da9b805c4756188bfb41e4e1901b00962c9.pdf',
  'gs://jva-safety.firebasestorage.app/organizations/WuRNtRXLWKSFrYVwLt4l/safety_plans/80PtX7QxsPTmbbJEsFEz/documents/zOAw2yXPbuWoGinRHG1R/d1mFiKjG2TSLm7uuSXBA/1efa54eae1b4cfab8a62fd1b62ba9ac4762428fdd974bd768cad2d045ae02832.pdf'
)
$storagePrefix = 'gs://jva-safety.firebasestorage.app/organizations/WuRNtRXLWKSFrYVwLt4l/safety_plans/80PtX7QxsPTmbbJEsFEz/'

$siteMemberships = @(
  @{ Uid = 'yzTU3X6IQQaHsXctDfGCaDrh6I12'; Role = 'foreman' },
  @{ Uid = 'z7XQCwrzByVtrtyekHHeb1x9UCe2'; Role = 'worker' }
)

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
  $uri = "$firestoreBase/$Path"
  try { return (Invoke-WebRequest -TimeoutSec 30 -Uri $uri -Headers $Headers).Content | ConvertFrom-Json }
  catch {
    if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return $null }
    throw
  }
}

function Get-AuthCount {
  $temp = Join-Path $env:TEMP ("jva-safety-auth-{0}.json" -f [guid]::NewGuid().ToString('N'))
  try {
    & firebase auth:export $temp --project $projectId --format=json | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Firebase Auth export failed; user count cannot be verified.' }
    $data = Get-Content -Raw -LiteralPath $temp | ConvertFrom-Json
    return @($data.users).Count
  } finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
  }
}

if ($projectId -ne 'jva-safety') { throw 'Project guard failed.' }

Write-Output "Project: $projectId"
Write-Output "Backup: $backup"
Write-Output 'Firestore documents (all use exact IDs; recursive deletion includes their descendants):'
$documents | ForEach-Object { Write-Output "  $_" }
Write-Output 'Storage objects:'
$storageObjects | ForEach-Object { Write-Output "  $_" }
Write-Output 'Membership updates: remove only the demo site ID from the Foreman and Worker memberships.'

if (-not $Apply) {
  Write-Output 'DRY RUN ONLY. No production data was changed. Re-run with -Apply to execute this fixed manifest.'
  exit 0
}

$backupMetadata = "$backup/firestore/firestore.overall_export_metadata"
& gcloud storage objects describe $backupMetadata --project=$projectId | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Fresh Firestore backup metadata is not available; cleanup aborted.' }

$headers = Get-AuthHeaders
$authCountBefore = Get-AuthCount
$userProfilesBefore = (Get-Document 'users' $headers)
$profileIdsBefore = @($userProfilesBefore.documents | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
if ($authCountBefore -ne $profileIdsBefore.Count) {
  throw "Auth/profile count mismatch ($authCountBefore vs $($profileIdsBefore.Count)); cleanup aborted."
}

$projectDoc = Get-Document "organizations/$organizationId/projects/$projectDocId" $headers
$siteDoc = Get-Document "organizations/$organizationId/sites/$siteId" $headers
$planDoc = Get-Document "organizations/$organizationId/safety_plans/$planId" $headers
$scheduleDoc = Get-Document "organizations/$organizationId/work_schedules/${siteId}_2026-11-30" $headers
if ($projectDoc -and ($projectDoc.fields.name.stringValue -ne 'Construction Services - Roof Replacement at Rosslyn Lonetree Compound House Number 514' -or $projectDoc.fields.createdBy.stringValue -ne 'NSiK8X3eT3bZC2PoXj3PJEGwXXf1')) { throw 'Project identity changed; cleanup aborted.' }
if ($siteDoc -and ($siteDoc.fields.projectId.stringValue -ne $projectDocId -or $siteDoc.fields.name.stringValue -ne 'Rosslyn Lonetree Compound House Number 514')) { throw 'Site identity changed; cleanup aborted.' }
if ($planDoc -and ($planDoc.fields.projectId.stringValue -ne $projectDocId -or $planDoc.fields.siteId.stringValue -ne $siteId)) { throw 'Plan links changed; cleanup aborted.' }
if ($scheduleDoc -and ($scheduleDoc.fields.siteId.stringValue -ne $siteId -or $scheduleDoc.fields.weekStart.stringValue -ne '2026-11-30')) { throw 'Schedule identity changed; cleanup aborted.' }

foreach ($membership in $siteMemberships) {
  $path = "users/$($membership.Uid)/memberships/$organizationId"
  $document = Get-Document $path $headers
  if (-not $document) { throw "Expected $($membership.Role) membership is missing; cleanup aborted." }
  if ($document.fields.role.stringValue -ne $membership.Role -or $document.fields.status.stringValue -ne 'active') { throw "Membership role/status changed for $($membership.Uid); cleanup aborted." }
  $siteIds = @($document.fields.siteIds.arrayValue.values | ForEach-Object { $_.stringValue })
  if ($siteId -notin $siteIds) { Write-Log "Membership already clear: $($membership.Uid)" }
}

$expectedNotifications = @($documents | Where-Object { $_ -like "organizations/$organizationId/notifications/*" })
foreach ($path in $expectedNotifications) {
  $document = Get-Document $path $headers
  if ($document -and $document.fields.isRead.booleanValue -ne $false) { throw "Demo notification is no longer unread ($path); cleanup aborted before deletion." }
}

Write-Log "BEGIN project=$projectId authUsersBefore=$authCountBefore backup=$backup"

foreach ($membership in $siteMemberships) {
  $path = "users/$($membership.Uid)/memberships/$organizationId"
  $document = Get-Document $path $headers
  if (-not $document) { continue }
  $siteIds = @($document.fields.siteIds.arrayValue.values | ForEach-Object { $_.stringValue })
  $remaining = @($siteIds | Where-Object { $_ -ne $siteId })
  if ($remaining.Count -ne $siteIds.Count) {
    $values = @($remaining | ForEach-Object { @{ stringValue = $_ } })
    $body = @{ fields = @{ siteIds = @{ arrayValue = @{ values = $values } } } } | ConvertTo-Json -Depth 8 -Compress
    $uri = "$firestoreBase/$path`?updateMask.fieldPaths=siteIds"
    Invoke-WebRequest -TimeoutSec 30 -Uri $uri -Method Patch -Headers $headers -ContentType 'application/json' -Body $body | Out-Null
    Write-Log "Updated membership siteIds only: $($membership.Uid) role=$($membership.Role) preserved=$($remaining -join ',')"
  }
}

foreach ($path in $documents) {
  $document = Get-Document $path $headers
  if (-not $document) { Write-Log "Already absent: $path"; continue }
  & firebase firestore:delete $path --recursive --project $projectId --database '(default)' --force | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Firestore deletion failed: $path" }
  if (Get-Document $path (Get-AuthHeaders)) { throw "Firestore document still exists after deletion: $path" }
  Write-Log "Deleted recursively: $path"
}

$remainingObjects = @(& gcloud storage ls -r "${storagePrefix}**" 2>$null)
if ($LASTEXITCODE -eq 0 -and $remainingObjects.Count -gt 0) {
  & gcloud storage rm --recursive $storagePrefix --project=$projectId | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Storage deletion failed under exact demo plan prefix: $storagePrefix" }
  Write-Log "Deleted Storage objects under exact demo plan prefix: $storagePrefix count=$($remainingObjects.Count)"
} else {
  Write-Log "Storage objects already absent under exact demo plan prefix: $storagePrefix"
}

$authCountAfter = Get-AuthCount
$userProfilesAfter = Get-Document 'users' (Get-AuthHeaders)
$profileIdsAfter = @($userProfilesAfter.documents | ForEach-Object { ($_.name -split '/')[-1] } | Sort-Object)
if ($authCountAfter -ne $authCountBefore -or ($profileIdsBefore -join ',') -ne ($profileIdsAfter -join ',')) {
  throw "User preservation verification failed: Auth $authCountBefore->$authCountAfter; profile IDs changed."
}
foreach ($membership in $siteMemberships) {
  $document = Get-Document "users/$($membership.Uid)/memberships/$organizationId" (Get-AuthHeaders)
  if (-not $document -or $document.fields.role.stringValue -ne $membership.Role -or $document.fields.status.stringValue -ne 'active') {
    throw "Membership role/status preservation verification failed: $($membership.Uid)"
  }
  $siteIds = @($document.fields.siteIds.arrayValue.values | ForEach-Object { $_.stringValue })
  if ($siteId -in $siteIds) { throw "Orphaned demo site membership remains for $($membership.Uid)" }
}
Write-Log "VERIFIED authUsersAfter=$authCountAfter profileIdsUnchanged=true foremanAndWorkerRolesPreserved=true"
Write-Log 'END audit_logs and notification delivery/event history intentionally preserved.'
