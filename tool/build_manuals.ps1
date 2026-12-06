<#
.SYNOPSIS
    Собирает manifest.json / latest.json и архив руководств из папки Guides.

.DESCRIPTION
    Источник правды — папка Guides (человекочитаемые .txt + PDF + превью).
    Приложение никогда не видит эти .txt: он получает только сгенерированный
    manifest.json со стабильными ASCII id, размерами и sha256.

    Что делает скрипт:
      1. Читает метаданные из <Группа>/<Документ>/<Документ>.txt
         (NAME, DESCRIPTION, VERSION_INFO / Редакция / Дата создания,
          PHOTO_IMG, PDF_NAME).
      2. Берёт PDF с именем <Документ>.pdf — именно этот файл считается
         актуальной редакцией. Любой другой PDF в папке сравнивается по
         sha256 и, если отличается, выводится предупреждением (старая
         редакция / мусор — решать человеку).
      3. Раскладывает всё под ASCII-именами:
             manuals/<id>/manual.pdf
             manuals/<id>/preview.<ext>
      4. Пишет dist/manifest.json, dist/latest.json и (по умолчанию)
         dist/powdix-manuals-<версия>.zip с manifest.json в корне.

.EXAMPLE
    pwsh tool/build_manuals.ps1 -SetVersion 7 -BaseUrl https://cdn.example.com/powdix

.EXAMPLE
    powershell -NoProfile -File tool\build_manuals.ps1 -NoZip
#>
[CmdletBinding()]
param(
    # Каталог с исходниками руководств (по умолчанию <скрипт>\..\Guides).
    [string] $GuidesDir,

    # Куда положить готовые manifest.json / latest.json / zip
    # (по умолчанию <скрипт>\..\dist).
    [string] $OutputDir,

    # Версия набора руководств (manualsSetVersion). 0 = взять из
    # Guides/manuals_version.txt (или 1, если файла нет).
    [int] $SetVersion = 0,

    # Базовый URL статического хостинга, откуда приложение качает файлы.
    # Должен отдавать байты напрямую (GitHub Releases, S3/R2, nginx),
    # а не HTML-страницу просмотра.
    [string] $BaseUrl = 'https://CHANGE-ME.example.com/powdix-manuals',

    # Не собирать zip (нужен только manifest.json).
    [switch] $NoZip,

    # Оставить распакованную staging-папку (build/manuals_stage) для проверки.
    [switch] $KeepStaging
)

$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 не заполняет $PSScriptRoot в значениях по умолчанию для
# параметров, когда скрипт запускается через `powershell -File script.ps1`:
# путь по умолчанию получается пустым и Resolve-Path падает. Поэтому каталог
# скрипта вычисляется здесь, в теле скрипта, где $PSScriptRoot уже доступен.
$scriptDir = $PSScriptRoot
if ([string]::IsNullOrEmpty($scriptDir)) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
if ([string]::IsNullOrEmpty($scriptDir)) { $scriptDir = (Get-Location).ProviderPath }
if ([string]::IsNullOrWhiteSpace($GuidesDir)) { $GuidesDir = Join-Path $scriptDir '..\Guides' }
if ([string]::IsNullOrWhiteSpace($OutputDir)) { $OutputDir = Join-Path $scriptDir '..\dist' }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# --------------------------------------------------------------------------
# Реестр: папка -> стабильный ASCII id. id задаётся один раз и НЕ меняется:
# по нему приложение связывает документ, кэш и файл на диске. Русский
# заголовок живёт в .txt (NAME) и попадает в manifest.json полем title.
# --------------------------------------------------------------------------
$groupIds = [ordered]@{
    'Diffractometer' = @{ id = 'diffractometer'; title = 'Дифрактометр' }
    'Accessories'    = @{ id = 'accessories'; title = 'Аксессуары' }
    'Software'       = @{ id = 'software'; title = 'Программное обеспечение' }
}

$documentIds = @{
    'Diffractometer' = @{
        'Diffractometer' = 'diffractometer-powdix'
    }
    'Accessories'    = @{
        # Autosampler = автоматический сменщик образцов (вращающийся),
        # Sample_changer = вращатель образца. Имена папок обманчивы,
        # id отражают реальный документ.
        'Autosampler'       = 'accessory-auto-sample-changer'
        'Sample_changer'    = 'accessory-sample-rotator'
        'Automatic_knife'   = 'accessory-knife-collimator'
        'Z_Phi_platform'    = 'accessory-z-phi-stage'
        'Monocromator'      = 'accessory-graphite-monochromator'
        'To_the_light'      = 'accessory-transmission-holder'
        'HT_Chamber'        = 'accessory-ht-chamber'
        'Automatic_sampler' = 'accessory-auto-sample-feeder'
    }
    'Software'       = @{
        'PowDiXCon'       = 'software-powdixcon'
        'Thermal_chamber' = 'software-thermal-chamber'
        'Almaz'           = 'software-almaz'
    }
}

$warnings = New-Object System.Collections.Generic.List[string]

function Add-Warning([string] $message) {
    $script:warnings.Add($message)
    Write-Host "  [!] $message" -ForegroundColor Yellow
}

function Get-Sha256([string] $path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $stream = [System.IO.File]::OpenRead($path)
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $stream.Dispose()
        $sha.Dispose()
    }
}

# Экранирование строки для JSON. System.Text.Json/ConvertTo-Json в
# Windows PowerShell 5.1 превращают кириллицу в \uXXXX — такой манифест
# невозможно читать глазами, поэтому пишем JSON сами: экранируем только
# то, что требует RFC 8259, остальное оставляем как есть.
function ConvertTo-JsonString([string] $value) {
    if ($null -eq $value) { return '' }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $value.ToCharArray()) {
        if ($ch -eq [char]'"')       { [void]$sb.Append('\"') }
        elseif ($ch -eq [char]'\')   { [void]$sb.Append('\\') }
        elseif ($ch -eq [char]"`n")  { [void]$sb.Append('\n') }
        elseif ($ch -eq [char]"`r")  { [void]$sb.Append('\r') }
        elseif ($ch -eq [char]"`t")  { [void]$sb.Append('\t') }
        elseif ([int]$ch -lt 0x20)   { [void]$sb.Append(('\u{0:x4}' -f [int]$ch)) }
        else                         { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}

function Write-JsonFile([string] $path, [string] $json) {
    $dir = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllText($path, $json, $utf8NoBom)
}

# Разбор самодельного INI-подобного .txt: NAME / DESCRIPTION /
# VERSION_INFO / PHOTO_IMG / PDF_NAME.
function Read-DocumentMeta([string] $path) {
    $text = [System.IO.File]::ReadAllText($path)
    $meta = @{ name = $null; description = ''; revision = $null; created = $null; photo = $null; pdfName = $null }

    $m = [regex]::Match($text, '(?m)^\s*NAME\s*=\s*"([^"]*)"')
    if ($m.Success) { $meta.name = $m.Groups[1].Value.Trim() }

    $m = [regex]::Match($text, '(?s)DESCRIPTION\s*=\s*"""\s*(.*?)\s*"""')
    if ($m.Success) { $meta.description = ($m.Groups[1].Value -replace '\s+', ' ').Trim() }

    $m = [regex]::Match($text, '(?s)VERSION_INFO\s*=\s*\{(.*?)\}')
    if ($m.Success) {
        $block = $m.Groups[1].Value
        $r = [regex]::Match($block, '"Редакция"\s*:\s*"([^"]*)"')
        if ($r.Success) { $meta.revision = $r.Groups[1].Value.Trim() }
        $d = [regex]::Match($block, '(?i)"Дата\s+создания"\s*:\s*"([^"]*)"')
        if ($d.Success) { $meta.created = $d.Groups[1].Value.Trim() }
    }

    $m = [regex]::Match($text, '(?m)^\s*PHOTO_IMG\s*=\s*"([^"]*)"')
    if ($m.Success) { $meta.photo = $m.Groups[1].Value.Trim() }

    $m = [regex]::Match($text, '(?m)^\s*PDF_NAME\s*=\s*"([^"]*)"')
    if ($m.Success) { $meta.pdfName = $m.Groups[1].Value.Trim() }

    return $meta
}

# "MM.YYYY" / "DD.MM.YYYY" -> ISO 8601. Строки вида "06.2026" в исходниках
# не сортируются и не парсятся стандартными средствами, поэтому в манифест
# попадает только ISO.
function Convert-ToIsoDate([string] $raw) {
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    if ($raw -match '^\s*(\d{1,2})\.(\d{1,2})\.(\d{4})\s*$') {
        return ('{0:0000}-{1:00}-{2:00}T00:00:00Z' -f [int]$Matches[3], [int]$Matches[2], [int]$Matches[1])
    }
    if ($raw -match '^\s*(\d{1,2})\.(\d{4})\s*$') {
        return ('{0:0000}-{1:00}-01T00:00:00Z' -f [int]$Matches[2], [int]$Matches[1])
    }
    return $null
}

# Порядок из Order_of_arrangement.txt. Формат — самодельный список с
# висячими запятыми: берём только содержательные строки.
function Read-OrderFile([string] $path) {
    $items = New-Object System.Collections.Generic.List[string]
    if (-not (Test-Path -LiteralPath $path)) { return $items }
    foreach ($line in [System.IO.File]::ReadAllLines($path)) {
        $t = $line.Trim()
        if ($t.Length -eq 0) { continue }
        if ($t -match '^(?i)order_of_arrangement') { continue }
        if ($t -eq '(' -or $t -eq ')') { continue }
        $t = $t.TrimEnd(',').Trim()
        if ($t.Length -eq 0) { continue }
        # "Diffractometer: Дифрактометр" -> "Diffractometer"
        $key = ($t -split ':')[0].Trim()
        if ($key.Length -gt 0) { $items.Add($key) }
    }
    return $items
}

# --------------------------------------------------------------------------
# Подготовка
# --------------------------------------------------------------------------
$GuidesDir = (Resolve-Path -LiteralPath $GuidesDir).Path
if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
$OutputDir = (Resolve-Path -LiteralPath $OutputDir).Path

$stageRoot = Join-Path (Split-Path -Parent $OutputDir) 'build\manuals_stage'
if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force }
$stageManuals = Join-Path $stageRoot 'manuals'
New-Item -ItemType Directory -Path $stageManuals -Force | Out-Null

if ($SetVersion -le 0) {
    $versionFile = Join-Path $GuidesDir 'manuals_version.txt'
    if (Test-Path -LiteralPath $versionFile) {
        $SetVersion = [int]([System.IO.File]::ReadAllText($versionFile)).Trim()
    }
    else {
        Add-Warning "Не найден $versionFile — считаю версию набора равной 1."
        $SetVersion = 1
    }
}
if ($SetVersion -lt 1) { throw "manualsSetVersion должен быть >= 1 (получено $SetVersion)." }

$createdAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$baseUrlTrimmed = $BaseUrl.TrimEnd('/')
if ($baseUrlTrimmed -match 'CHANGE-ME|example\.com') {
    Add-Warning "BaseUrl всё ещё содержит заглушку: $baseUrlTrimmed — замените её реальным адресом хранилища."
}

$rootOrder = Read-OrderFile (Join-Path $GuidesDir 'Order_of_arrangement.txt')
$groupNames = New-Object System.Collections.Generic.List[string]
foreach ($name in $rootOrder) {
    if ($groupIds.Contains($name)) { $groupNames.Add($name) }
    else { Add-Warning "В корневом Order_of_arrangement.txt неизвестная группа '$name' — пропущена." }
}
foreach ($name in $groupIds.Keys) {
    if (-not $groupNames.Contains($name)) { $groupNames.Add($name) }
}

$groups = New-Object System.Collections.Generic.List[object]
$documents = New-Object System.Collections.Generic.List[object]

Write-Host "Источник: $GuidesDir"
Write-Host "Версия набора руководств: $SetVersion"
Write-Host ''

$groupSort = 0
foreach ($groupName in $groupNames) {
    $groupSort++
    $groupDir = Join-Path $GuidesDir $groupName
    if (-not (Test-Path -LiteralPath $groupDir)) { throw "Нет папки группы: $groupDir" }

    $groups.Add([pscustomobject]@{
        id        = $groupIds[$groupName].id
        title     = $groupIds[$groupName].title
        sortOrder = $groupSort
    })

    $docOrder = Read-OrderFile (Join-Path $groupDir 'Order_of_arrangement.txt')
    if ($docOrder.Count -eq 0) {
        Add-Warning "Группа '$groupName': нет Order_of_arrangement.txt — порядок алфавитный."
        $docOrder = New-Object System.Collections.Generic.List[string]
        Get-ChildItem -LiteralPath $groupDir -Directory | Sort-Object Name | ForEach-Object { $docOrder.Add($_.Name) }
    }

    Write-Host "[$groupName] $($groupIds[$groupName].title)"

    $docSort = 0
    foreach ($docFolder in $docOrder) {
        $docDir = Join-Path $groupDir $docFolder
        if (-not (Test-Path -LiteralPath $docDir)) {
            Add-Warning "Группа '$groupName': папка '$docFolder' из списка порядка не найдена — пропущена."
            continue
        }

        $docIdMap = $documentIds[$groupName]
        if (-not $docIdMap -or -not $docIdMap.ContainsKey($docFolder)) {
            throw "Для папки '$groupName/$docFolder' не задан ASCII id в `$documentIds (tool/build_manuals.ps1)."
        }
        $docId = $docIdMap[$docFolder]

        $metaPath = Join-Path $docDir "$docFolder.txt"
        if (-not (Test-Path -LiteralPath $metaPath)) { throw "Нет файла метаданных: $metaPath" }
        $meta = Read-DocumentMeta $metaPath
        if ([string]::IsNullOrWhiteSpace($meta.name)) { throw "В $metaPath не найден NAME." }

        # Актуальная редакция — файл <Документ>.pdf. В папке Diffractometer
        # он лежит уровнем выше (рядом с папкой документа), поэтому ищем
        # сначала в самой папке документа, затем в папке группы.
        $pdfPath = $null
        foreach ($dir in @($docDir, $groupDir)) {
            $candidate = Join-Path $dir "$docFolder.pdf"
            if (Test-Path -LiteralPath $candidate) { $pdfPath = $candidate; break }
        }
        if (-not $pdfPath) { throw "Нет PDF '$docFolder.pdf' ни в $docDir, ни в $groupDir." }
        $pdfDir = Split-Path -Parent $pdfPath
        $pdfHash = Get-Sha256 $pdfPath
        $pdfSize = (Get-Item -LiteralPath $pdfPath).Length

        # Любой другой PDF в той же папке — старая редакция или мусор.
        # Не удаляем молча: показываем, чтобы решение принял человек.
        foreach ($other in Get-ChildItem -LiteralPath $pdfDir -File | Where-Object { $_.Extension -ieq '.pdf' -and $_.Name -ne "$docFolder.pdf" }) {
            if ((Get-Sha256 $other.FullName) -eq $pdfHash) {
                Write-Host "    ~ дубликат, игнорируется: $($other.Name)"
            }
            else {
                Add-Warning "Лишний PDF (другое содержимое): $groupName/$docFolder/$($other.Name) — $($other.Length) Б. Используется $docFolder.pdf."
            }
        }

        $iso = Convert-ToIsoDate $meta.created
        if (-not $iso) { Add-Warning "Не разобрана 'Дата создания' ('$($meta.created)') в $metaPath — поле createdAt будет пустым." }

        $docOutDir = Join-Path $stageManuals $docId
        New-Item -ItemType Directory -Path $docOutDir -Force | Out-Null
        Copy-Item -LiteralPath $pdfPath -Destination (Join-Path $docOutDir 'manual.pdf')

        $imagePath = $null
        if ($meta.photo) {
            $image = Get-ChildItem -LiteralPath @($docDir, $groupDir) -File |
                Where-Object { $_.BaseName -ieq $meta.photo } |
                Select-Object -First 1
            if ($image) {
                $ext = $image.Extension.ToLowerInvariant()
                $imageName = "preview$ext"
                Copy-Item -LiteralPath $image.FullName -Destination (Join-Path $docOutDir $imageName)
                $imagePath = "manuals/$docId/$imageName"
            }
            else {
                Add-Warning "Не найдено превью '$($meta.photo).*' в $groupName/$docFolder — поле imagePath будет пустым."
            }
        }

        $docSort++
        $documents.Add([pscustomobject]@{
            id          = $docId
            groupId     = $groupIds[$groupName].id
            title       = $meta.name
            description = $meta.description
            revision    = $(if ($meta.revision) { $meta.revision } else { '' })
            createdAt   = $(if ($iso) { $iso } else { '' })
            sortOrder   = $docSort
            path        = "manuals/$docId/manual.pdf"
            imagePath   = $(if ($imagePath) { $imagePath } else { '' })
            sizeBytes   = $pdfSize
            sha256      = $pdfHash
        })

        Write-Host ('    {0,-36} ред.{1,-3} {2,10:N0} Б  {3}…' -f $docId, $meta.revision, $pdfSize, $pdfHash.Substring(0, 12))
    }
}

# --------------------------------------------------------------------------
# manifest.json (лежит в корне архива)
# --------------------------------------------------------------------------
$groupBlocks = New-Object System.Collections.Generic.List[string]
foreach ($g in $groups) {
    $groupBlocks.Add(@"
    {
      "id": "$(ConvertTo-JsonString $g.id)",
      "title": "$(ConvertTo-JsonString $g.title)",
      "sortOrder": $($g.sortOrder)
    }
"@.TrimEnd())
}

$docBlocks = New-Object System.Collections.Generic.List[string]
foreach ($d in $documents) {
    $docBlocks.Add(@"
    {
      "id": "$(ConvertTo-JsonString $d.id)",
      "groupId": "$(ConvertTo-JsonString $d.groupId)",
      "title": "$(ConvertTo-JsonString $d.title)",
      "description": "$(ConvertTo-JsonString $d.description)",
      "revision": "$(ConvertTo-JsonString $d.revision)",
      "createdAt": $(if ($d.createdAt) { '"' + (ConvertTo-JsonString $d.createdAt) + '"' } else { 'null' }),
      "sortOrder": $($d.sortOrder),
      "path": "$(ConvertTo-JsonString $d.path)",
      "imagePath": "$(ConvertTo-JsonString $d.imagePath)",
      "mimeType": "application/pdf",
      "sizeBytes": $($d.sizeBytes),
      "sha256": "$(ConvertTo-JsonString $d.sha256)"
    }
"@.TrimEnd())
}

$manifestLines = New-Object System.Collections.Generic.List[string]
$manifestLines.Add('{')
$manifestLines.Add('  "schema": 1,')
$manifestLines.Add("  `"manualsSetVersion`": $SetVersion,")
$manifestLines.Add("  `"createdAt`": `"$createdAt`",")
$manifestLines.Add('  "generator": "tool/build_manuals.ps1",')
$manifestLines.Add('  "groups": [')
$manifestLines.Add([string]::Join("," + [Environment]::NewLine, $groupBlocks))
$manifestLines.Add('  ],')
$manifestLines.Add('  "documents": [')
$manifestLines.Add([string]::Join("," + [Environment]::NewLine, $docBlocks))
$manifestLines.Add('  ]')
$manifestLines.Add('}')
$manifestJson = [string]::Join([Environment]::NewLine, $manifestLines) + [Environment]::NewLine

$manifestOut = Join-Path $OutputDir 'manifest.json'
Write-JsonFile $manifestOut $manifestJson
# Копия манифеста кладётся в корень архива.
Write-JsonFile (Join-Path $stageRoot 'manifest.json') $manifestJson

$archiveName = "powdix-manuals-$SetVersion.zip"
$archivePath = Join-Path $OutputDir $archiveName

if (-not $NoZip) {
    if (Test-Path -LiteralPath $archivePath) { Remove-Item -LiteralPath $archivePath -Force }
    $zip = [System.IO.Compression.ZipFile]::Open($archivePath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in Get-ChildItem -LiteralPath $stageRoot -Recurse -File) {
            # Запись пути через '/' — требование спецификации zip и
            # единственный вид разделителя, который одинаково понимают
            # Android и Windows.
            $entryName = $file.FullName.Substring($stageRoot.Length + 1).Replace('\', '/')
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $file.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal)
        }
    }
    finally { $zip.Dispose() }

    $archiveSize = (Get-Item -LiteralPath $archivePath).Length
    $archiveHash = Get-Sha256 $archivePath
}
else {
    $archiveSize = 0
    $archiveHash = ''
}

# --------------------------------------------------------------------------
# latest.json — крошечный файл, который опрашивает приложение при старте
# (1-2 КБ вместо 45 МБ архива).
# --------------------------------------------------------------------------
$latestLines = New-Object System.Collections.Generic.List[string]
$latestLines.Add('{')
$latestLines.Add('  "schema": 1,')
$latestLines.Add("  `"manualsSetVersion`": $SetVersion,")
$latestLines.Add("  `"createdAt`": `"$createdAt`",")
$latestLines.Add("  `"manifestUrl`": `"$baseUrlTrimmed/manifest.json`",")
$latestLines.Add("  `"archiveUrl`": `"$baseUrlTrimmed/$archiveName`",")
$latestLines.Add("  `"archiveSha256`": `"$archiveHash`",")
$latestLines.Add("  `"archiveSizeBytes`": $archiveSize")
$latestLines.Add('}')
$latestOut = Join-Path $OutputDir 'latest.json'
Write-JsonFile $latestOut ([string]::Join([Environment]::NewLine, $latestLines) + [Environment]::NewLine)

if (-not $NoZip -and -not $PSBoundParameters.ContainsKey('KeepStaging')) {
    Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
}

$docCount = $documents.Count
$groupCount = $groups.Count
Write-Host ''
Write-Host "Готово: групп $groupCount, документов $docCount."
Write-Host "  $manifestOut"
Write-Host "  $latestOut"
if (-not $NoZip) {
    Write-Host ("  {0}  ({1:N0} Б, sha256 {2}…)" -f $archivePath, $archiveSize, $archiveHash.Substring(0, 12))
}
if ($PSBoundParameters.ContainsKey('KeepStaging')) { Write-Host "  staging: $stageRoot" }
if ($warnings.Count -gt 0) {
    Write-Host ''
    Write-Host "Предупреждений: $($warnings.Count) — см. [!] выше." -ForegroundColor Yellow
}
