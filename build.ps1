<#
    .NOTES
    Devloper  : @emadadeldev
    Github    : https://github.com/emadadeldev
#>
param (
    [string]$OutputScript = "itt.ps1",
    [string]$DatabaseDirectory = ".\static\Database",
    [string]$StartScript = ".\Initialize\start.ps1",
    [string]$LoadXamlScript = ".\Initialize\xaml.ps1",
    [string]$Initialize = ".\Initialize\",
    [string]$MainScript = ".\Initialize\main.ps1",
    [string]$Controls = ".\xaml\Controls",
    [string]$ScritsDirectory = ".\scripts",
    [string]$windows = ".\xaml\Views",
    [string]$Assets = ".\static",
    [string]$Themes = "themes",
    [string]$readme = "README.md",
    [string]$Changlog = ".github/CHANGELOG.md",
    [switch]$Realsee,
    [switch]$Debug
)

# Initialize synchronized hashtable
$itt = [Hashtable]::Synchronized(@{})
$global:imageLinkMap = @{}
$global:TitleContent = ""
$global:DateContent = ""

# ---------------------------------------------------------------------------
# Output buffer: everything is collected in memory and written to disk ONCE.
# ---------------------------------------------------------------------------
$OutBuffer = [System.Text.StringBuilder]::new(2MB)
$NL = [Environment]::NewLine
$BuildDate = Get-Date -Format 'y.M.d'

# Precompiled regexes for -Realsee (same patterns as before, case-insensitive like -replace)
$rxOpts = [System.Text.RegularExpressions.RegexOptions]'IgnoreCase, Compiled'
$rxDebug = [regex]::new('(#\s*debug start[\s\S]*?#\s*debug end)', $rxOpts)
$rxBlock = [regex]::new('<#[\s\S]*?#>', $rxOpts)
$rxHtml = [regex]::new('<!.*', $rxOpts)
$rxLineCmt = [regex]::new('^\s*#.*$', $rxOpts)

try {
    if (Test-Path -Path $OutputScript) { Remove-Item -Path $OutputScript -Force }
    Clear-Host
    Write-Host "[-] Delete old itt.ps1..."
}
catch {
    Write-Host $psitem.Exception.Message
    break
}

# Generate Locales
function Convert-Locales {
    param (
        [string]$csvFolderPath = "locales",
        [string]$jsonOutputPath = "static/Database/locales.json"
    )
    Write-Host "[+] Converting locales CSV files..." -ForegroundColor Yellow

    $controlsDict = [System.Collections.Specialized.OrderedDictionary]::new()
    foreach ($file in Get-ChildItem -Path $csvFolderPath -Filter *.csv) {
        $language = $file.BaseName
        if (-not $controlsDict.Contains($language)) {
            $controlsDict[$language] = [System.Collections.Specialized.OrderedDictionary]::new()
        }
        foreach ($row in Import-Csv -Path $file.FullName) {
            $controlsDict[$language][$row.Key] = $row.Text
        }
    }
    $locales = @{ "Controls" = $controlsDict }

    $jsonOutput = $locales | ConvertTo-Json -Compress
    $existingJsonOutput = if (Test-Path $jsonOutputPath) { Get-Content $jsonOutputPath -Raw } else { "" }

    # Fast path: identical text -> nothing to do. Otherwise fall back to the original semantic comparison.
    $unchanged = $false
    if ($existingJsonOutput -and ($existingJsonOutput.TrimEnd() -ceq $jsonOutput)) {
        $unchanged = $true
    }
    else {
        $jsonOutputNormalized = $jsonOutput | ConvertFrom-Json | ConvertTo-Json
        $existingJsonOutputNormalized = $existingJsonOutput | ConvertFrom-Json | ConvertTo-Json
        $unchanged = ($existingJsonOutputNormalized -eq $jsonOutputNormalized)
    }

    if (-not $unchanged) {
        Set-Content -Path $jsonOutputPath -Value $jsonOutput -Encoding UTF8
        Write-Host "[+] locales.json file updated." -ForegroundColor Yellow
    }
    else {
        Write-Host "[i] No changes detected in locales.json"
    }

    return $locales
}

# write content to the output buffer
function WriteToScript {
    param ([string]$Content)

    if ($Realsee) {
        # Remove all comments and debug sections
        $Content = $rxDebug.Replace($Content.Trim(), '')
        $Content = $rxBlock.Replace($Content, '')
        $Content = $rxHtml.Replace($Content, '')
        $kept = [System.Collections.Generic.List[string]]::new()
        foreach ($line in ($Content -split "`r?`n")) {
            $line = $rxLineCmt.Replace($line, '').Trim()
            if ($line.Length -gt 0) { $kept.Add($line) }
        }
        $Content = $kept -join "`n"
    }

    if ($Content) {
        [void]$OutBuffer.Append(($Content -replace "`r?`n", $NL)).Append($NL)
    }
}

function WriteRegionBegin ([string]$Name) {
    WriteToScript -Content "#===========================================================================`n#region Begin $Name`n#==========================================================================="
}
function WriteRegionEnd ([string]$Name) {
    WriteToScript -Content "#===========================================================================`n#endregion End $Name`n#==========================================================================="
}

# Replace placeholder inside what was already written (in memory, no file round-trip)
function ReplaceTextInBuffer {
    param (
        [string]$TextToReplace,
        [string]$ReplacementText
    )
    Write-Host "[+] Replacing Placeholder..." -ForegroundColor Yellow
    $text = $OutBuffer.ToString() -replace [regex]::Escape($TextToReplace), $ReplacementText
    [void]$OutBuffer.Clear().Append($text)
}

# handle file content generation
function AddFileContentToScript {
    param ([string]$FilePath)
    WriteToScript -Content (Get-Content -Path $FilePath -Raw)
}

# process files in a directory
function ProcessDirectory {
    param (
        [string]$Directory,
        [string[]]$Skip
    )

    try {
        foreach ($file in Get-ChildItem $Directory -Recurse -File) {
            if ($Skip -contains $file.Name) {
                Write-Host "[-] Skip $($file.Name) from Process Directory." -ForegroundColor Yellow
                continue
            }
            if ($file.DirectoryName -ne $Directory) {
                AddFileContentToScript -FilePath $file.FullName
            }
        }
    }
    catch {
        Write-Host "[!] Failed to add '$($file.Name)' to the final output." -ForegroundColor Red
        Write-Host "Error: $_" -ForegroundColor Red
        break
    }
}

# Generate Checkboxes apps/tweaks/settings
function GenerateCheckboxes {
    param (
        [array]$Database,
        [string]$DatabaseName,
        [string]$ContentField,
        [string]$TagField = "",
        [string]$TipsField = "",
        [string]$IsCheckedField = "",
        [string]$ToggleField = "",
        [string]$NameField = ""
    )

    Write-Host "[+] Generating Listview Checkboxes..." -ForegroundColor Yellow

    $sb = [System.Text.StringBuilder]::new()
    $dbName = $DatabaseName.ToLower()
    $Toggle = if ($ToggleField) { 'Style="{StaticResource ToggleSwitchStyle}"' } else { "" }

    foreach ($Item in $Database) {
        $CleanedDescription = $Item.Description -replace '[^\w\s./]', ''
        $Content = $Item.$ContentField

        $Tag = switch ($dbName) {
            "applications" { "$($Item.Choco)|$($Item.Scoop)|$($Item.Winget)|$($Item.ITT)" }
            "tweaks" { "$($Item.Script)" }
            default { "" }
        }

        $Name = if ($NameField) { 'Name="' + ($Item.Name -replace '[^a-zA-Z0-9]', '') + '"' } else { "" }

        [void]$sb.AppendLine(@"
        <StackPanel Orientation="Vertical" Margin="0">
                <CheckBox Content="$Content" FontSize="15" Margin="5,8,0,15" Tag="$Tag" $Toggle $Name ToolTip="$CleanedDescription"/>
        </StackPanel>
"@)
    }
    return $sb.ToString()
}

# Process each JSON file in the specified directory
function Sync-JsonFiles {
    param (
        [Parameter(Mandatory = $true)]
        [string]$DatabaseDirectory,
        [Parameter(Mandatory = $true)]
        [string]$OutputScriptPath,
        [string[]]$Skip
    )
    foreach ($file in Get-ChildItem $DatabaseDirectory -Filter *.json -File) {

        if ($Skip -contains $file.Name) {
            Write-Host "[-] Skip $($file.Name) from ProcessDirectory." -ForegroundColor Yellow
            continue
        }

        $json = Get-Content $file.FullName -Raw

        # Cache json file into $itt.database
        $itt.database.($file.BaseName) = $json | ConvertFrom-Json

        WriteToScript -Content "`$itt.database.$($file.BaseName) = @'`n$json`n'@ | ConvertFrom-Json"
    }
}

# Update app tweaks etc count.. from README.MD
function Update-Readme {
    param (
        [string]$OriginalReadmePath = "Templates\README.md",
        [string]$NewReadmePath = "README.md"
    )
    Write-Host "[+] Updating README..." -ForegroundColor Yellow
    $readmeContent = Get-Content -Path $OriginalReadmePath -Raw
    $badgeUrl = "![Version](https://img.shields.io/badge/Version-$BuildDate-blue?logo=git&logoColor=white&style=flat-square)"

    $applicationsCount = $itt.database.Applications.Count
    $tweaksCount = $itt.database.Tweaks.Count
    $settingsCount = $itt.database.Settings.Count
    $quotesCount = (Get-Content -Path ".\static\Database\Quotes.json" -Raw | ConvertFrom-Json).Quotes.Count

    # locales were already parsed by Sync-JsonFiles -> no second parse from disk
    $loc = $itt.database.locales
    $localesCount = if ($loc -is [pscustomobject]) { @($loc.Controls.PSObject.Properties).Count } else { $loc.Controls.Count }

    $placeholders = @{
        "#{a}"           = $applicationsCount
        "#{t}"           = $tweaksCount
        "#{q}"           = $quotesCount
        "#{s}"           = $settingsCount
        "#{l}"           = $localesCount
        "<!-- {ver} -->" = $badgeUrl
    }
    $updatedContent = $readmeContent
    foreach ($key in $placeholders.Keys) {
        $updatedContent = $updatedContent -replace [regex]::Escape($key), $placeholders[$key]
    }
    Set-Content -Path $NewReadmePath -Value $updatedContent -Encoding UTF8
    Write-Host "`n"
    Write-Host "🔸$applicationsCount Apps`n🔸$tweaksCount Tweaks`n🔸$quotesCount Quotes`n🔸$settingsCount Settings`n🔸$localesCount Locales"
}

# Add New Contributor to Contributor.md and show his name in about window
function NewCONTRIBUTOR {
    $gitFolder = ".git"
    $contribFile = ".github/CONTRIBUTOR.md"

    $username = $null
    $configFile = Join-Path $gitFolder "config"
    if (Test-Path $configFile) {
        if ((Get-Content $configFile -Raw) -match 'url\s*=\s*https?://github.com/([^/]+)/') {
            $username = $matches[1]
        }
    }
    if (-not $username) {
        Write-Host "GitHub username not found in .git/config." -ForegroundColor Red
        exit 1
    }

    if (Test-Path $contribFile) {
        $contribLines = @(Get-Content $contribFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" } | Sort-Object -Unique)
        if ($username -notin $contribLines) {
            Add-Content $contribFile $username
            $contribLines += $username
        }
    }
    else {
        Set-Content $contribFile $username
        $contribLines = @($username)
    }

    return (($contribLines | ForEach-Object {
                "<TextBlock Text=`"$_`" Margin=`"1`" Foreground=`"{DynamicResource PrimaryTextColor}`" />"
            }) -join "`n")
}

# Generate Changelog Window Content from CHANGELOG.md
function ConvertTo-Xaml {
    param (
        [string]$text,
        [string]$HeadlineFontSize = 20,
        [string]$DescriptionFontSize = 15
    )
    Write-Host "[+] Generating Events Window Content..." -ForegroundColor Yellow
    $xaml = [System.Text.StringBuilder]::new()
    # NOTE: kept from the original -> the "### " branch has always emitted an EMPTY Text (see notes).
    $Description = ''

    foreach ($line in $text -split "`n") {
        switch -Regex ($line) {

            # Date
            "^###### (.+)" {
                $global:DateContent += $matches[1].Trim()
            }
            "!\[itt\.xName:(.+?)\s*\[(.+?)\]\]\((.+?)\)" {
                $name = $matches[1].Trim()
                $link = $matches[2].Trim()
                [void]$xaml.Append(
                    "<Image x:Name=''$name'' Cursor=''Hand'' ToolTip=''Click to visit'' Margin=''15,0,0,15'' Height=''Auto'' Width=''388'' HorizontalAlignment=''Left''>
                    <Image.Source>
                        <BitmapImage UriSource=''$($matches[3].Trim())'' CacheOption=''OnLoad''/>
                    </Image.Source>
                </Image> `n")
                $global:imageLinkMap[$name] = $link
            }
            # Headline
            "^# (.+)" {
                $Headline = $matches[1].Trim()
                [void]$xaml.Append("<TextBlock Text=''$Headline'' FontSize=''$HeadlineFontSize'' Padding=''10 25 0 20'' Foreground=''{DynamicResource PrimaryTextColor}'' TextWrapping=''Wrap''/>`n")
            }
            ### Description
            "^### (.+)" {
                [void]$xaml.Append("<TextBlock Text=''$Description'' FontSize=''$DescriptionFontSize'' HorizontalAlignment=''Left'' Padding=''10 0 0 10'' Foreground=''{DynamicResource PrimaryTextColor}'' TextWrapping=''Wrap'' MaxWidth=''500''/>`n")
            }
            # - Lists
            "^- (.+)" {
                $List = $matches[1].Trim()
                [void]$xaml.Append("
                <StackPanel Orientation=''Vertical''>
                    <TextBlock Text=''• $List'' Padding=''35,0,0,0'' FontSize=''$DescriptionFontSize'' HorizontalAlignment=''Left'' Width=''Auto'' Height=''Auto'' Foreground=''{DynamicResource PrimaryTextColor}'' TextWrapping=''Wrap''/>
                </StackPanel>
                `n")
            }
        }
    }
    return $xaml.ToString()
}

# ---------------------------------------------------------------------------
# Theme / locale helpers (files are read once and cached)
# ---------------------------------------------------------------------------
$ThemeCache = $null
function Get-ThemeCache {
    if ($null -eq $script:ThemeCache) {
        $script:ThemeCache = @(Get-ChildItem -Path "themes" -File | ForEach-Object {
                [pscustomobject]@{
                    BaseName  = $_.BaseName
                    Extension = $_.Extension
                    Content   = Get-Content $_.FullName -Raw
                }
            })
    }
    return $script:ThemeCache
}

# Generate themes menu items
function GenerateThemesKeys {
    param ([string]$ThemesPath = "themes")
    Write-Host "[+] Generating Themes Keys..." -ForegroundColor Yellow
    if (-Not (Test-Path $ThemesPath)) {
        Write-Host "The specified path does not exist: $ThemesPath" -ForegroundColor Red
        return
    }
    $sb = [System.Text.StringBuilder]::new()
    foreach ($theme in Get-ThemeCache) {
        $content = $theme.Content
        $header = if ($content -match '\{(.*?)\}') { $matches[1] } else { "Unknown" }
        $name = if ($content -match 'x:Key="(.*?)"') { $matches[1] } else { "No Key" }
        $null = $sb.AppendFormat("<MenuItem Name=`"{0}`" Header=`"{1}`"/>`n", $name, $header)
    }
    return $sb.ToString().TrimEnd("`n".ToCharArray())
}

function GenerateThemesSwitch {
    $sb = [System.Text.StringBuilder]::new()
    foreach ($theme in Get-ThemeCache) {
        if ($theme.Extension -ne '.xaml') { continue }
        $n = $theme.BaseName
        [void]$sb.Append("`n            `"$n`" {`"$n`"}")
    }
    return $sb.ToString()
}

function GenerateLanguageSwitch {
    $sb = [System.Text.StringBuilder]::new()
    foreach ($file in Get-ChildItem -Path "locales" -Filter *.csv) {
        $n = $file.BaseName
        [void]$sb.Append("`n                `"$n`" {`"$n`"}")
    }
    return $sb.ToString()
}

function GenerateLocalesKeys {
    param ([string]$localesPath = "locales")
    Write-Host "[+] Generating Locales Keys..." -ForegroundColor Yellow
    if (-Not (Test-Path $localesPath)) {
        Write-Host "The specified path does not exist: $localesPath"
        return
    }
    $sb = [System.Text.StringBuilder]::new()
    $name = $null
    # CSVs were already parsed by Convert-Locales -> reuse them
    foreach ($entry in $LocalesData.Controls.GetEnumerator()) {
        if ($entry.Value.Contains('name')) { $name = $entry.Value['name'] }
        $null = $sb.AppendFormat("<MenuItem Name=`"{0}`" Header=`"{1}`"/>`n", "$($entry.Key)", "$name")
    }
    return $sb.ToString().TrimEnd("`n".ToCharArray())
}

function GenerateClickEventHandlers {
    Write-Host "[+] Generating Click Event Handlers..." -ForegroundColor Yellow
    try {
        $EventWindowScript = Get-Content -Path (Join-Path -Path "scripts/UI" -ChildPath "Show-Event.ps1") -Raw

        $handlers = [System.Text.StringBuilder]::new()
        foreach ($name in $global:imageLinkMap.Keys) {
            $url = $global:imageLinkMap[$name]
            [void]$handlers.Append("
            `$itt['window'].FindName('$name').add_MouseLeftButtonDown({
                    Start-Process('$url')
                })
            ")
        }
        $EventHandler = $handlers.ToString()

        $EventTitle = "
        `$itt['window'].FindName('date').text = '$global:DateContent'.Trim()
        "
        $EventWindowScript = $EventWindowScript -replace '#{contorlshandler}', $EventHandler
        $EventWindowScript = $EventWindowScript -replace '#{title}', $EventTitle
        WriteToScript -Content $EventWindowScript
    }
    catch {
        Write-Host $_.Exception.Message
        break
    }
}

# Generate GenerateInvokeButtons
function GenerateInvokeButtons {
    Write-Host "[+] Generating Invoke-Buttons..." -ForegroundColor Yellow
    try {
        $InvokeContent = Get-Content -Path (Join-Path -Path "scripts/Invoke" -ChildPath "Invoke-Button.ps1") -Raw

        $menuItems = foreach ($theme in Get-ThemeCache) {
            $Key = $theme.BaseName -replace '[^\w]', ''
            @"
            "$Key" {
                Set-Theme -Theme `$action
                # debug start
                Debug-Message
                # debug end
            }
"@
        }
        $LanguageItems = Get-ChildItem -Path "locales" -File | ForEach-Object {
            $Key = $_.BaseName -replace '[^\w]', ''
            @"
            "$Key" {
                Set-Language -lang "$Key"
                # debug start
                `Debug-Message $action
                # debug end
            }
"@
        }
        $menuItemsOutput = $menuItems -join "`n"
        $LanguageItemsItemsOutput = $LanguageItems -join "`n"
        $InvokeContent = $InvokeContent -replace '#{locales}', "$LanguageItemsItemsOutput"
        $InvokeContent = $InvokeContent -replace '#{themes}', "$menuItemsOutput"
        WriteToScript -Content $InvokeContent
    }
    catch {
        Write-Host $_.Exception.Message
        break
    }
}

# Write script header
function WriteHeader {
    WriteToScript -Content @"
<#
    .NOTES
    Devloper  : @emadadeldev
    Github    : https://github.com/emadadeldev
#>
"@
}

# Databases (-Raw = single read instead of a line array)
$LocalesData = Convert-Locales
$itt.database = @{
    Applications = (Get-Content -Path ./static/Database/Applications.json -Raw | ConvertFrom-Json)
    Settings     = (Get-Content -Path ./static/Database/Settings.json -Raw | ConvertFrom-Json)
    Tweaks       = (Get-Content -Path ./static/Database/Tweaks.json -Raw | ConvertFrom-Json)
    locales      = $LocalesData
}

# Main script generation
try {

    WriteHeader

    WriteToScript -Content @"
param (
#debug start
    [switch]`$Debug,
#debug end
    [string]`$i
)
"@

    # ---- Splash window ----
    WriteRegionBegin "WPF Splach Window"
    try {
        $SplashWindowContent = ([string](Get-Content -Path (Join-Path -Path $windows -ChildPath "SplashWindow.xaml") -Raw)).Replace("'", "''")
        WriteToScript -Content "`$SplashWindowContent = @`"`n$SplashWindowContent`n`"@"
    }
    catch {
        Write-Error "An error occurred while processing the XAML content: $($_.Exception.Message)"
        break
    }
    WriteRegionEnd "WPF Splach Window"

    # ---- Start ----
    WriteRegionBegin "Start"
    WriteToScript -Content (Get-Content -Path (Join-Path -Path $Initialize -ChildPath "start.ps1") -Raw)
    ReplaceTextInBuffer -TextToReplace '#{replaceme}' -ReplacementText $BuildDate
    WriteRegionEnd "Start"

    # ---- Localization ----
    WriteRegionBegin "localization"
    Sync-JsonFiles -DatabaseDirectory $DatabaseDirectory -OutputScriptPath $OutputScript -Skip @("OST.json", "Quotes.json", "Applications.json", "Settings.json", "tweaks.json")
    WriteRegionEnd "localization"

    # ---- Main functions ----
    WriteRegionBegin "Main Functions"
    GenerateInvokeButtons
    # Skips files to avoid duplicates.
    ProcessDirectory -Directory $ScritsDirectory -Skip @("Invoke-Button.ps1", "Show-Event.ps1")
    WriteRegionEnd "Main Functions"

    # ---- Main window ----
    WriteRegionBegin "WPF Main Window"

    $SettingsCheckboxes = GenerateCheckboxes -Database $itt.database.Settings -DatabaseName "settings" -ContentField "Name" -NameField "Name" -ToggleField "Style"

    # Theme files content (cached, read once)
    $ThemeFilesContent = (Get-ThemeCache | ForEach-Object { $_.Content + $NL }) -join ''

    $FilePaths = @{
        "MainWindow"  = Join-Path -Path $windows  -ChildPath "MainWindow.xaml"
        "AboutWindow" = Join-Path -Path $windows  -ChildPath "AboutWindow.xaml"
        "tabs"        = Join-Path -Path $Controls -ChildPath "tabs.xaml"
        "menu"        = Join-Path -Path $Controls -ChildPath "menu.xaml"
        "search"      = Join-Path -Path $Controls -ChildPath "search.xaml"
        "buttons"     = Join-Path -Path $Controls -ChildPath "buttons.xaml"
        "Style"       = Join-Path -Path $Assets   -ChildPath "Styles/Styles.xaml"
    }
    try {
        $MainXamlContent = ([string](Get-Content -Path $FilePaths["MainWindow"] -Raw)).Replace("'", "''")

        # ORDER MATTERS (a replaced file may itself contain later placeholders) - same order as before
        $replacements = [ordered]@{
            '<!-- {{Tabs}} -->'        = (Get-Content -Path $FilePaths["tabs"] -Raw)
            '<!-- {{Style}} -->'       = (Get-Content -Path $FilePaths["Style"] -Raw)
            '<!-- {{menu}} -->'        = (Get-Content -Path $FilePaths["menu"] -Raw)
            '<!-- {{buttons}} -->'     = (Get-Content -Path $FilePaths["buttons"] -Raw)
            '<!-- {{catagory}} -->'    = ''   # was an undefined variable (always empty)
            '<!-- {{search}} -->'      = (Get-Content -Path $FilePaths["search"] -Raw)
            '<!-- {{Apps}} -->'        = ''   # Apps list is commented out in the original
            '<!-- {{Tweaks}} -->'      = ''   # Tweaks list is commented out in the original
            '<!-- {{Settings}} -->'    = $SettingsCheckboxes
            '<!-- {{ThemesKeys}} -->'  = (GenerateThemesKeys)
            '<!-- {{LocalesKeys}} -->' = (GenerateLocalesKeys)
            '<!-- {{ThemesColors}} -->' = $ThemeFilesContent
            '<!-- {{AboutWindow}} -->' = (Get-Content -Path $FilePaths["AboutWindow"] -Raw)
        }
        foreach ($key in $replacements.Keys) {
            $MainXamlContent = $MainXamlContent -replace $key, $replacements[$key]
        }

        # Update Changelog
        $xamlContent = ConvertTo-Xaml -text (Get-Content -Path $Changlog -Raw)
        $ChanglogFilterd = $xamlContent.Replace("''", "'")

        $MainXamlContent = $MainXamlContent -replace "<!-- UpdateContent -->", $ChanglogFilterd
        $MainXamlContent = $MainXamlContent -replace "<!-- names -->", (NewCONTRIBUTOR)

        # Generate Click Event Handlers in Changelog
        GenerateClickEventHandlers

        WriteToScript -Content "`$MainWindowXaml = @`"`n$MainXamlContent`n`"@"
    }
    catch {
        Write-Error "An error occurred while processing the XAML content: $($_.Exception.Message)"
        break
    }
    WriteRegionEnd "WPF Main Window"

    # ---- Load XAML ----
    WriteRegionBegin "loadXmal"
    $XamlContent = Get-Content -Path $LoadXamlScript -Raw
    $XamlContent = $XamlContent -replace "#{ThemesSwitch}", (GenerateThemesSwitch)
    $XamlContent = $XamlContent -replace "#{LangagesSwitch}", (GenerateLanguageSwitch)
    WriteToScript -Content $XamlContent
    WriteRegionEnd "loadXmal"

    # ---- Main ----
    WriteRegionBegin "Main"
    AddFileContentToScript -FilePath $MainScript
    WriteRegionEnd "Main"

    # ---- Single disk write (same encoding the old Out-File/Set-Content pipeline produced) ----
    $encoding = [System.Text.UTF8Encoding]::new($PSVersionTable.PSVersion.Major -lt 6)   # BOM only on Windows PowerShell 5.1
    $outPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputScript)
    [System.IO.File]::WriteAllText($outPath, $OutBuffer.ToString(), $encoding)

    Update-Readme
    Write-Host "`n✅ Build Successful.`n" -ForegroundColor Yellow

    try {
        $param = if ($debug) { "-debug" } elseif ($Realsee) { "-Realsee" } else { break }
        $scriptPath = Join-Path $PSScriptRoot $OutputScript
        $script = "& '$scriptPath' $param"
        Start-Process pwsh -ArgumentList @("-NoProfile", "-Command", $script)
        break
    }
    catch {
        Write-Error "An error occurred: $_"
        break
    }
}
catch {
    Write-Error "An error occurred: $_"
    break
}