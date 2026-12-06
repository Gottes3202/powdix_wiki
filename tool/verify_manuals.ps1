<#
.SYNOPSIS
    Проверяет готовый dist/ перед выкладкой руководств.

.DESCRIPTION
    Смотрит на то, что реально получилось после tool/build_manuals.ps1, а не на
    исходники Guides. Проверяет:

      * manifest.json и latest.json — валидный JSON, версии совпадают;
      * id документов уникальны, каждая группа документа существует;
      * в архиве есть manifest.json в корне, все path и imagePath из манифеста;
      * в архиве нет бэкслэшей, не-ASCII имён, дубликатов и мусора
        (__MACOSX, .DS_Store, Thumbs.db);
      * sha256 каждого файла внутри архива совпадает с манифестом;
      * archiveSha256 / archiveSizeBytes в latest.json сходятся с файлом zip,
        а имя в archiveUrl — с именем этого файла.

    Возвращает код 1, если найдено хотя бы одно расхождение, поэтому его можно
    запускать в CI перед публикацией релиза.

.EXAMPLE
    pwsh tool/verify_manuals.ps1

.EXAMPLE
    pwsh tool/verify_manuals.ps1 -DistDir D:\build\dist
#>
[CmdletBinding()]
param(
    # Каталог с manifest.json / latest.json / zip (по умолчанию <скрипт>\..\dist).
    [string] $DistDir
)

$ErrorActionPreference = 'Stop'

$scriptDir = $PSScriptRoot
if ([string]::IsNullOrEmpty($scriptDir)) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
if ([string]::IsNullOrWhiteSpace($scriptDir)) { $scriptDir = (Get-Location).ProviderPath }
if ([string]::IsNullOrWhiteSpace($DistDir)) { $DistDir = Join-Path $scriptDir '..\dist' }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$problems = New-Object 'System.Collections.Generic.List[string]'
function Add-Problem([string] $message) { $script:problems.Add($message) }

function Get-Sha256Hex([System.IO.Stream] $stream) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash($stream)
    } finally {
        $sha.Dispose()
    }
    return (-join ($bytes | ForEach-Object { $_.ToString('x2') }))
}

# --- файлы на месте -------------------------------------------------------
$manifestPath = Join-Path $DistDir 'manifest.json'
$latestPath = Join-Path $DistDir 'latest.json'

foreach ($path in @($manifestPath, $latestPath)) {
    if (-not (Test-Path -LiteralPath $path)) { Add-Problem "нет файла $path" }
}
if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Host "ОШИБКА: $_" -ForegroundColor Red }
    exit 1
}

$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$latest = Get-Content -LiteralPath $latestPath -Raw -Encoding UTF8 | ConvertFrom-Json

$version = $manifest.manualsSetVersion
if ($latest.manualsSetVersion -ne $version) {
    Add-Problem "версия набора в latest.json ($($latest.manualsSetVersion)) не равна manifest.json ($version)"
}

$zipPath = Join-Path $DistDir "powdix-manuals-$version.zip"
if (-not (Test-Path -LiteralPath $zipPath)) { Add-Problem "нет архива $zipPath" }

# --- манифест -------------------------------------------------------------
$groupIds = @{}
foreach ($group in $manifest.groups) {
    if ($groupIds.ContainsKey($group.id)) { Add-Problem "группа дублируется: $($group.id)" }
    $groupIds[$group.id] = $true
}

$documentIds = @{}
foreach ($document in $manifest.documents) {
    if ($documentIds.ContainsKey($document.id)) { Add-Problem "документ дублируется: $($document.id)" }
    $documentIds[$document.id] = $true
    if (-not $groupIds.ContainsKey($document.groupId)) {
        Add-Problem "документ $($document.id) ссылается на неизвестную группу $($document.groupId)"
    }
    if ([string]::IsNullOrWhiteSpace($document.path)) { Add-Problem "документ $($document.id) без поля path" }
    if ([string]::IsNullOrWhiteSpace($document.sha256)) { Add-Problem "документ $($document.id) без поля sha256" }
}

if ($documentIds.Count -eq 0) { Add-Problem 'в манифесте нет ни одного документа' }

# --- архив ----------------------------------------------------------------
if (Test-Path -LiteralPath $zipPath) {
    $fileHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLower()
    if ($fileHash -ne ([string] $latest.archiveSha256).ToLower()) {
        Add-Problem "archiveSha256 в latest.json не совпадает с файлом zip ($fileHash)"
    }

    $fileSize = (Get-Item -LiteralPath $zipPath).Length
    if ($latest.archiveSizeBytes -ne $fileSize) {
        Add-Problem "archiveSizeBytes в latest.json ($($latest.archiveSizeBytes)) не равен размеру файла ($fileSize)"
    }

    $archiveName = Split-Path -Leaf ([Uri] ([string] $latest.archiveUrl)).AbsolutePath
    if ($archiveName -ne (Split-Path -Leaf $zipPath)) {
        Add-Problem "archiveUrl указывает на $archiveName, а собран $([System.IO.Path]::GetFileName($zipPath))"
    }

    $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $entries = @{}
        foreach ($entry in $zip.Entries) {
            $name = $entry.FullName
            if ($name.Contains('\')) { Add-Problem "обратный слэш в имени записи: $name" }
            if ($name -match '[^\x20-\x7E]') { Add-Problem "не-ASCII имя записи: $name" }
            if ($name -like '__MACOSX/*' -or $name -like '*.DS_Store' -or $name -like '*.Thumbs.db') {
                Add-Problem "мусор в архиве: $name"
            }
            if ($entries.ContainsKey($name)) { Add-Problem "запись дублируется: $name" }
            $entries[$name] = $true
        }

        if (-not $entries.ContainsKey('manifest.json')) {
            Add-Problem 'в корне архива нет manifest.json'
        }

        foreach ($document in $manifest.documents) {
            foreach ($field in @('path', 'imagePath')) {
                $relative = $document.$field
                if ([string]::IsNullOrWhiteSpace($relative)) { continue }
                if (-not $entries.ContainsKey($relative)) {
                    Add-Problem "в архиве нет $relative («$($document.title)»)"
                }
            }

            if ([string]::IsNullOrWhiteSpace($document.path)) { continue }
            $entry = $zip.GetEntry($document.path)
            if ($null -eq $entry) { continue }

            $stream = $entry.Open()
            try { $actual = Get-Sha256Hex $stream } finally { $stream.Dispose() }

            if ($actual -ne ([string] $document.sha256).ToLower()) {
                Add-Problem "sha256 файла $($document.path) не совпадает с манифестом"
            }
        }
    } finally {
        $zip.Dispose()
    }
}

# --- итог -----------------------------------------------------------------
if ($problems.Count -gt 0) {
    Write-Host "Проверка dist/ не пройдена: $($problems.Count) проблем(ы)." -ForegroundColor Red
    $problems | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    exit 1
}

$zipInfo = if (Test-Path -LiteralPath $zipPath) {
    "zip $([math]::Round((Get-Item -LiteralPath $zipPath).Length / 1MB, 1)) МБ"
} else {
    'без zip'
}
Write-Host "dist/ в порядке: набор $version, групп $($manifest.groups.Count), документов $($documentIds.Count), $zipInfo." -ForegroundColor Green
exit 0
