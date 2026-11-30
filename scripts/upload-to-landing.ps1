param(
    [string]$SourceDir = "C:\Users\PrathamRavindra\OneDrive - California Creative Solutions, Inc\Downloads\HDP-Data-Pack\data\landing",
    [string]$StorageAccount = "prathamadlsstorage",
    [string]$Container = "landing"
)

$root = (Resolve-Path -LiteralPath $SourceDir).Path
$files = Get-ChildItem -LiteralPath $root -Recurse -File |
         Where-Object { $_.Name -ne "claims_transactions.csv" }

Write-Host "Files to upload: $($files.Count) (expected 110)"

foreach ($f in $files) {
    $rel = $f.FullName.Substring($root.Length).TrimStart('\') -replace '\\','/'
    az storage blob upload `
        --account-name $StorageAccount `
        --container-name $Container `
        --name $rel `
        --file $f.FullName `
        --auth-mode login `
        --overwrite `
        --only-show-errors | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Upload failed: $rel" }
}

foreach ($p in "claims/","ehr_csv/","ehr_fhir/","reference/") {
    "$p " + (az storage blob list --account-name $StorageAccount -c $Container --prefix $p --auth-mode login --query "length(@)" -o tsv)
}