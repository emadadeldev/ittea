
<#
    .NOTES
    Devloper  : @emadadeldev
    Github    : https://github.com/emadadeldev
#>
param (
    [string]$OutputScript      = "itt.ps1",
    [string]$DatabaseDirectory = ".\static\Database",
    [string]$StartScript       = ".\Initialize\start.ps1",
    [string]$LoadXamlScript    = ".\Initialize\xaml.ps1",
    [string]$Initialize        = ".\Initialize\",
    [string]$MainScript        = ".\Initialize\main.ps1",
    [string]$Controls          = ".\xaml\Controls",
    [string]$ScritsDirectory   = ".\scripts",
    [string]$windows           = ".\xaml\Views",
    [string]$Assets            = ".\static",
    [string]$Themes            = "themes",
    [string]$readme            = "README.md",
    [string]$Changlog          = ".github/CHANGELOG.md",
    [switch]$Realsee,
    [switch]$Debug
)

# ---------------------------------------------------------------------------
# Globals
# ---------------------------------------------------------------------------
$itt = [Hashtable]::Synchronized(@{})
$global:imageLinkMap = @{}
$global:TitleContent = ""
$global:DateContent  = ""

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Read-TextFile { param([string]$Path) [System.IO.File]::ReadAllText((Resolve-Path $Path)) }

function Write-ScriptBlock {
    param([string]$Header, [string]$Footer = '')
    if ($Header) { WriteToScript -Content $Header }
}

# ---------------------------------------------------------------------------
# Remove old output
# ---------------------------------------------------------------------------
try {
    if (Test-Path -LiteralPath $OutputScript) { Remove-Item -LiteralPath $OutputScript -Force }
    Clear-Host
    Write-Host "[-] Delete old itt.ps1..."
    Start-Sleep -Seconds 1
}
catch {
    Write-Host $_.Exception.Message
    break
}

# ---------------------------------------------------------------------------
# Locales conversion
# ---------------------------------------------------------------------------
function Convert-Locales {
    param (
        [string]$csvFolderPath = "locales",
        [string]$jsonOutputPath = "static/Database/locales.json"
    )
    Write-Host "[+] Converting locales CSV files..." -ForegroundColor Yellow

    $locales = @{ "Controls" = [System.Collections.Specialized.OrderedDictionary]@{} }

    Get-ChildItem -Path $csvFolderPath -Filter *.csv | ForEach-Object {
        $csvData  = Import-Csv -Path $_.FullName
        $language = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)

        if (-not $locales["Controls"].Contains($language)) {
            $locales["Controls"][$language] = [System.Collections.Specialized.OrderedDictionary]@{}
        }
        foreach ($row in $csvData) {
            $locales["Controls"][$language][$row.Key] = $row.Text
        }
    }

    $jsonOutput = $locales | ConvertTo-Json -Compress
    $existingJsonOutput = if (Test-Path -LiteralPath $jsonOutputPath) { Read-TextFile $jsonOutputPath } else { "" }

    $jsonOutputNormalized         = $jsonOutput | ConvertFrom-Json | ConvertTo-Json
    $existingJsonOutputNormalized = if ($existingJsonOutput) { $existingJsonOutput | ConvertFrom-Json | ConvertTo-Json } else { "" }

    if ($existingJsonOutputNormalized -ne $jsonOutputNormalized) {
        [System.IO.File]::WriteAllText($jsonOutputPath, $jsonOutput, [System.Text.UTF8Encoding]::new($false))
        Write-Host "[+] locales.json file updated." -ForegroundColor Yellow
    }
    else {
        Write-Host "[i] No changes detected in locales.json"
    }

    return $locales
}

# ---------------------------------------------------------------------------
# Output writer (single writer, flushed once at end if not Realsee)
# ---------------------------------------------------------------------------
$script:StringBuilder = [System.Text.StringBuilder]::new()

function WriteToScript {
    param ([string]$Content)

    if (-not $Content) { return }

    if ($Realsee) {
        $Content = $Content.Trim()
        $Content = $Content -replace '(#\s*debug start[\s\S]*?#\s*debug end)', ''
        $Content = $Content -replace '<#[\s\S]*?#>', ''
        $Content = $Content -replace '<!.*', ''
        $Content = ($Content -split "`r?`n" | ForEach-Object {
                ($_ -replace '^\s*#.*$', '').Trim()
            }) -join "`n"
        $Content = ($Content -split "`r?`n" | Where-Object { $_ -notmatch '^\s*$' }) -join "`n"
        $Content = $Content.Trim()
    }

    if ($Content) {
        [void]$script:StringBuilder.AppendLine($Content)
    }
}

function Flush-Script {
    [System.IO.File]::WriteAllText($OutputScript, $script:StringBuilder.ToString(), [System.Text.UTF8Encoding]::new($false))
}

# ---------------------------------------------------------------------------
# Replace in file (single read/write)
# ---------------------------------------------------------------------------
function ReplaceTextInFile {
    param (
        [string]$FilePath,
        [string]$TextToReplace,
        [string]$ReplacementText
    )
    Write-Host "[+] Replacing Placeholder..." -ForegroundColor Yellow
    $content    = Read-TextFile $FilePath
    $newContent = $content -replace [regex]::Escape($TextToReplace), $ReplacementText
    [System.IO.File]::WriteAllText($FilePath, $newContent, [System.Text.UTF8Encoding]::new($false))
}

function AddFileContentToScript { param ([string]$FilePath) WriteToScript -Content (Read-TextFile $FilePath) }

# ---------------------------------------------------------------------------
# Directory processing
# ---------------------------------------------------------------------------
function ProcessDirectory {
    param (
        [string]$Directory,
        [string[]]$Skip
    )

    try {
        Get-ChildItem $Directory -Recurse -File | ForEach-Object {
            if ($Skip -contains $_.Name) {
                Write-Host "[-] Skip $($_.Name) from Process Directory." -ForegroundColor Yellow
                return
            }
            if ($_.DirectoryName -ne $Directory) {
                AddFileContentToScript -FilePath $_.FullName
            }
        }
    }
    catch {
        Write-Host "[!] Failed to add '$($_.Name)' to the final output." -ForegroundColor Red
        Write-Host "Error: $_" -ForegroundColor Red
        break
    }
}

# ---------------------------------------------------------------------------
# Generate Checkboxes
# ---------------------------------------------------------------------------
function GenerateCheckboxes {
    param (
        [array]$Database,
        [string]$DatabaseName,
        [string]$ContentField,
        [string]$TagField  = "",
        [string]$TipsField = "",
        [string]$IsCheckedField = "",
        [string]$ToggleField    = "",
        [string]$NameField      = ""
    )

    Write-Host "[+] Generating Listview Checkboxes..." -ForegroundColor Yellow

    $sb = [System.Text.StringBuilder]::new()

    foreach ($Item in $Database) {
        $CleanedDescription = $Item.Description -replace '[^\w\s./]', ''
        $CleanedCategory    = $Item.Category    -replace '[^\w\s]', ''
        $CleanedName        = $Item.Name        -replace '[^a-zA-Z0-9]', ''
        $Content            = $Item.$ContentField

        switch ($DatabaseName.ToLower()) {
            "applications" { $Tag = "$($Item.Choco)|$($Item.Scoop)|$($Item.Winget)|$($Item.ITT)" }
            "tweaks"       { $Tag = "$($Item.Script)" }
            default        { $Tag = "" }
        }

        $Name   = if ($NameField)   { "Name=`"$CleanedName`"" } else { "" }
        $Toggle = if ($ToggleField) { "Style=`"{StaticResource ToggleSwitchStyle}`"" } else { "" }

        [void]$sb.AppendLine(@"
        <StackPanel Orientation="Vertical" Margin="0">
                <CheckBox Content="$Content" FontSize="15" Margin="5,8,0,15" Tag="$Tag" $Toggle $Name ToolTip="$CleanedDescription"/>
        </StackPanel>
"@)
    }
    return $sb.ToString()
}

# ---------------------------------------------------------------------------
# JSON sync
# ---------------------------------------------------------------------------
function Sync-JsonFiles {
    param (
        [Parameter(Mandatory = $true)][string]$DatabaseDirectory,
        [Parameter(Mandatory = $true)][string]$OutputScriptPath,
        [string[]]$Skip
    )
    Get-ChildItem $DatabaseDirectory | Where-Object { $_.Extension -eq ".json" } | ForEach-Object {
        if ($Skip -contains $_.Name) {
            Write-Host "[-] Skip $($_.Name) from ProcessDirectory." -ForegroundColor Yellow
            return
        }

        $json = Read-TextFile $_.FullName
        $itt.database.($_.BaseName) = $json | ConvertFrom-Json

        $output = "`$itt.database.$($_.BaseName) = @'`n$json`n'@ | ConvertFrom-Json"
        WriteToScript -Content $output
    }
}

# ---------------------------------------------------------------------------
# README update
# ---------------------------------------------------------------------------
function Update-Readme {
    param (
        [string]$OriginalReadmePath = "Templates\README.md",
        [string]$NewReadmePath      = "README.md"
    )
    Write-Host "[+] Updating README..." -ForegroundColor Yellow

    $readmeContent = Read-TextFile $OriginalReadmePath
    $badgeUrl      = "![Version](https://img.shields.io/badge/Version-$(Get-Date -Format 'y.M.d')-blue?logo=git&logoColor=white&style=flat-square)"

    $applicationsCount = $itt.database.Applications.Count
    $tweaksCount       = $itt.database.Tweaks.Count
    $quotesCount       = (Get-Content -Path ".\static\Database\Quotes.json" -Raw | ConvertFrom-Json).Quotes.Count
    $settingsCount     = $itt.database.Settings.Count
    $localesCount      = ((Get-Content ".\static\Database\locales.json" -Raw | ConvertFrom-Json).Controls.PSObject.Properties | Measure-Object).Count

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

    [System.IO.File]::WriteAllText($NewReadmePath, $updatedContent, [System.Text.UTF8Encoding]::new($false))
    Write-Host `n`
    Write-Host "🔸$applicationsCount Apps`n🔸$tweaksCount Tweaks`n🔸$quotesCount Quotes`n🔸$settingsCount Settings`n🔸$localesCount Locales"
}

# ---------------------------------------------------------------------------
# Contributors
# ---------------------------------------------------------------------------
function NewCONTRIBUTOR {
    $gitFolder  = ".git"
    $contribFile = ".github/CONTRIBUTOR.md"

    function Get-GitHubUsername {
        $configFile = Join-Path $gitFolder "config"
        if (Test-Path $configFile) {
            $configContent = Read-TextFile $configFile
            if ($configContent -match 'url\s*=\s*https?://github.com/([^/]+)/') { return $matches[1] }
        }
        return $null
    }

    $username = Get-GitHubUsername
    if (-not $username) {
        Write-Error "GitHub username not found in .git/config." -ForegroundColor Red
        exit 1
    }

    if (Test-Path $contribFile) {
        $contribLines = Get-Content $contribFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" } | Sort-Object -Unique
        if ($username -notin $contribLines) {
            Add-Content $contribFile $username
            $contribLines += $username
        }
    }
    else {
        Set-Content $contribFile $username
        $contribLines = @($username)
    }

    $sb = [System.Text.StringBuilder]::new()
    foreach ($name in $contribLines) {
        [void]$sb.AppendLine("<TextBlock Text=`"$name`" Margin=`"1`" Foreground=`"{DynamicResource PrimaryTextColor}`" />")
    }
    return $sb.ToString()
}

# ---------------------------------------------------------------------------
# CHANGELOG -> XAML
# ---------------------------------------------------------------------------
function ConvertTo-Xaml {
    param (
        [string]$text,
        [string]$HeadlineFontSize    = 20,
        [string]$DescriptionFontSize = 15
    )
    Write-Host "[+] Generating Events Window Content..." -ForegroundColor Yellow
    $sb = [System.Text.StringBuilder]::new()

    foreach ($line in $text -split "`n") {
        switch -Regex ($line) {
            "^###### (.+)" {
                $global:DateContent += $matches[1].Trim()
            }
            "!\[itt\.xName:(.+?)\s*\[(.+?)\]\]\((.+?)\)" {
                $name = $matches[1].Trim()
                $link = $matches[2].Trim()
                $uri  = $matches[3].Trim()
                [void]$sb.AppendLine(
                    "<Image x:Name=''$name'' Cursor=''Hand'' ToolTip=''Click to visit'' Margin=''15,0,0,15'' Height=''Auto'' Width=''388'' HorizontalAlignment=''Left''>
                    <Image.Source>
                        <BitmapImage UriSource=''$uri'' CacheOption=''OnLoad''/>
                    </Image.Source>
                </Image>")
                $global:imageLinkMap[$name] = $link
            }
            "^# (.+)" {
                $Headline = $matches[1].Trim()
                [void]$sb.AppendLine("<TextBlock Text=''$Headline'' FontSize=''$HeadlineFontSize'' Padding=''10 25 0 20'' Foreground=''{DynamicResource PrimaryTextColor}'' TextWrapping=''Wrap''/>")
            }
            "^### (.+)" {
                $t = $matches[1].Trim()
                [void]$sb.AppendLine("<TextBlock Text=''$t'' FontSize=''$DescriptionFontSize'' HorizontalAlignment=''Left'' Padding=''10 0 0 10'' Foreground=''{DynamicResource PrimaryTextColor}'' TextWrapping=''Wrap'' MaxWidth=''500''/>")
            }
            "^- (.+)" {
                $list = $matches[1].Trim()
                [void]$sb.AppendLine(
                    "<StackPanel Orientation=''Vertical''>
                    <TextBlock Text=''• $list'' Padding=''35,0,0,0'' FontSize=''$DescriptionFontSize'' HorizontalAlignment=''Left'' Width=''Auto'' Height=''Auto'' Foreground=''{DynamicResource PrimaryTextColor}'' TextWrapping=''Wrap''/>
                </StackPanel>")
            }
        }
    }
    return $sb.ToString()
}

# ---------------------------------------------------------------------------
# Themes/Locales menu items
# ---------------------------------------------------------------------------
function GenerateThemesKeys {
    param ([string]$ThemesPath = "themes")
    Write-Host "[+] Generating Themes Keys..." -ForegroundColor Yellow
    if (-Not (Test-Path $ThemesPath)) {
        Write-Host "The specified path does not exist: $ThemesPath" -ForegroundColor Red
        return
    }
    $sb = [System.Text.StringBuilder]::new()
    Get-ChildItem -Path $ThemesPath -File | ForEach-Object {
        $content = Read-TextFile $_.FullName
        $header  = if ($content -match '\{(.*?)\}')       { $matches[1] } else { "Unknown" }
        $name    = if ($content -match 'x:Key="(.*?)"')   { $matches[1] } else { "No Key" }
        [void]$sb.AppendFormat("<MenuItem Name=`"{0}`" Header=`"{1}`"/>`n", $name, $header)
    }
    return $sb.ToString().TrimEnd("`n".ToCharArray())
}

function GenerateLocalesKeys {
    param ([string]$localesPath = "locales")
    Write-Host "[+] Generating Locales Keys..." -ForegroundColor Yellow
    if (-Not (Test-Path $localesPath)) {
        Write-Host "The specified path does not exist: $localesPath"
        return
    }
    $sb = [System.Text.StringBuilder]::new()
    Get-ChildItem -Path $localesPath -Filter *.csv | ForEach-Object {
        $csvData  = Import-Csv -Path $_.FullName
        $language = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
        $name     = ($csvData | Where-Object { $_.Key -eq 'name' } | Select-Object -First 1).Text
        [void]$sb.AppendFormat("<MenuItem Name=`"{0}`" Header=`"{1}`"/>`n", "$language", "$name")
    }
    return $sb.ToString().TrimEnd("`n".ToCharArray())
}

# ---------------------------------------------------------------------------
# Switch statements
# ---------------------------------------------------------------------------
function GenerateThemesSwitch {
    $sb = [System.Text.StringBuilder]::new()
    Get-ChildItem -Path "themes" -Filter *.xaml | ForEach-Object {
        [void]$sb.AppendLine("            `"$($_.BaseName)`" {`"$($_.BaseName)`"}")
    }
    return $sb.ToString()
}

function GenerateLanguageSwitch {
    $sb = [System.Text.StringBuilder]::new()
    Get-ChildItem -Path "locales" -Filter *.csv | ForEach-Object {
        [void]$sb.AppendLine("                `"$($_.BaseName)`" {`"$($_.BaseName)`"}")
    }
    return $sb.ToString()
}

# ---------------------------------------------------------------------------
# Click handlers / Invoke buttons
# ---------------------------------------------------------------------------
function GenerateClickEventHandlers {
    Write-Host "[+] Generating Click Event Handlers..." -ForegroundColor Yellow
    try {
        $EventWindowScript = Read-TextFile "scripts/UI/Show-Event.ps1"
        $sb = [System.Text.StringBuilder]::new()
        foreach ($name in $global:imageLinkMap.Keys) {
            $url = $imageLinkMap[$name]
            [void]$sb.AppendLine("`$itt['window'].FindName('$name').add_MouseLeftButtonDown({ Start-Process('$url') })")
        }
        $EventWindowScript = $EventWindowScript -replace '#{contorlshandler}', $sb.ToString()
        $EventWindowScript = $EventWindowScript -replace '#{title}', "`$itt['window'].FindName('date').text = '$global:DateContent'.Trim()"
        WriteToScript -Content $EventWindowScript
    }
    catch {
        Write-Host $_.Exception.Message
        break
    }
}



function GenerateInvokeButtons {
    Write-Host "[+] Generating Invoke-Buttons..." -ForegroundColor Yellow
    try {
        $InvokeContent = Read-TextFile "scripts/Invoke/Invoke-Button.ps1"

        $menuItems = (Get-ChildItem -Path "themes" -File | ForEach-Object {
            $Key = ([System.IO.Path]::GetFileNameWithoutExtension($_.Name)) -replace '[^\w]', ''
            "            `"$Key`" {
                Set-Theme -Theme `$action
                # debug start
                Debug-Message
                # debug end
            }"
        }) -join "`n"

        $LanguageItems = (Get-ChildItem -Path "locales" -File | ForEach-Object {
            $Key = ([System.IO.Path]::GetFileNameWithoutExtension($_.Name)) -replace '[^\w]', ''
            "            `"$Key`" {
                Set-Language -lang `"$Key`"
                # debug start
                Debug-Message `$action
                # debug end
            }"
        }) -join "`n"

        $InvokeContent = $InvokeContent -replace '#{locales}', $LanguageItems
        $InvokeContent = $InvokeContent -replace '#{themes}',  $menuItems
        WriteToScript -Content $InvokeContent
    }
    catch {
        Write-Host $_.Exception.Message
        break
    }
}


# ---------------------------------------------------------------------------
# Load initial data
# ---------------------------------------------------------------------------
$itt.database = @{
    Applications = (Read-TextFile "./static/Database/Applications.json") | ConvertFrom-Json
    Settings     = (Read-TextFile "./static/Database/Settings.json")     | ConvertFrom-Json
    Tweaks       = (Read-TextFile "./static/Database/Tweaks.json")       | ConvertFrom-Json
    locales      = Convert-Locales
}

# ---------------------------------------------------------------------------
# Main script generation
# ---------------------------------------------------------------------------
try {
    WriteToScript -Content @"
<#
    .NOTES
    Devloper  : @emadadeldev
    Github    : https://github.com/emadadeldev
#>
"@

    WriteToScript -Content @"
param (
#debug start
    [switch]`$Debug,
#debug end
    [string]`$i
)
"@

    # --- Splash Window ---
    WriteToScript -Content "#===========================================================================`n#region Begin WPF Splach Window`n#==========================================================================="
    $SplashContent = (Read-TextFile (Join-Path $windows "SplashWindow.xaml")) -replace "'", "''"
    WriteToScript -Content "`$SplashWindowContent = @`"`n$SplashContent`n`"@"
    WriteToScript -Content "#===========================================================================`n#endregion End WPF Splach Window`n#==========================================================================="

    # --- Start ---
    WriteToScript -Content "#===========================================================================`n#region Begin Start`n#==========================================================================="
    $StartContent = Read-TextFile $StartScript
    WriteToScript -Content $StartContent
    WriteToScript -Content "#===========================================================================`n#endregion End Start`n#==========================================================================="

    # --- Localization ---
    WriteToScript -Content "#===========================================================================`n#region Begin localization`n#==========================================================================="
    Sync-JsonFiles -DatabaseDirectory $DatabaseDirectory -OutputScriptPath $OutputScript -Skip @("OST.json", "Quotes.json", "Applications.json", "Settings.json", "tweaks.json")
    WriteToScript -Content "#===========================================================================`n#endregion End localization`n#==========================================================================="

    # --- Main functions ---
    WriteToScript -Content "#===========================================================================`n#region Begin Main Functions`n#==========================================================================="
    GenerateInvokeButtons
    ProcessDirectory -Directory $ScritsDirectory -Skip @("Invoke-Button.ps1", "Show-Event.ps1")
    WriteToScript -Content "#===========================================================================`n#endregion End Main Functions`n#==========================================================================="

    # --- Main Window ---
    WriteToScript -Content "#===========================================================================`n#region Begin WPF Main Window`n#==========================================================================="

    $SettingsCheckboxes = GenerateCheckboxes -Database $itt.database.Settings -ContentField "Name" -NameField "Name" -ToggleField "Style=""{StaticResource ToggleSwitchStyle}"""

    $ThemeFilesContent = (Get-ChildItem -Path $Themes -File | ForEach-Object { Read-TextFile $_.FullName }) -join "`n"

    try {
        $MainXamlContent    = (Read-TextFile (Join-Path $windows  "MainWindow.xaml")) -replace "'", "''"
        $AppXamlContent     = Read-TextFile (Join-Path $Controls "tabs.xaml")
        $StyleXamlContent   = Read-TextFile (Join-Path $Assets   "Styles/Styles.xaml")
        $MenuXamlContent    = Read-TextFile (Join-Path $Controls "menu.xaml")
        $ButtonsXamlContent = Read-TextFile (Join-Path $Controls "buttons.xaml")
        $searchXamlContent  = Read-TextFile (Join-Path $Controls "search.xaml")
        $AboutWindowContent = Read-TextFile (Join-Path $windows  "AboutWindow.xaml")

        $replacementMap = [ordered]@{
            "<!-- {{Tabs}} -->"         = $AppXamlContent
            "<!-- {{Style}} -->"        = $StyleXamlContent
            "<!-- {{menu}} -->"         = $MenuXamlContent
            "<!-- {{buttons}} -->"      = $ButtonsXamlContent
            "<!-- {{search}} -->"       = $searchXamlContent
            "<!-- {{Apps}} -->"         = ""
            "<!-- {{Tweaks}} -->"       = ""
            "<!-- {{Settings}} -->"     = $SettingsCheckboxes
            "<!-- {{ThemesKeys}} -->"   = (GenerateThemesKeys)
            "<!-- {{LocalesKeys}} -->"  = (GenerateLocalesKeys)
            "<!-- {{ThemesColors}} -->" = $ThemeFilesContent
            "<!-- {{AboutWindow}} -->"  = $AboutWindowContent
        }

        foreach ($k in $replacementMap.Keys) {
            $MainXamlContent = $MainXamlContent -replace [regex]::Escape($k), $replacementMap[$k]
        }

        # Changelog -> XAML
        $ChanglogContent   = Read-TextFile $Changlog
        $xamlContent       = ConvertTo-Xaml -text $ChanglogContent
        $ChanglogFilterd   = $xamlContent -replace "''", "'"

        $MainXamlContent = $MainXamlContent -replace "<!-- UpdateContent -->", $ChanglogFilterd
        $MainXamlContent = $MainXamlContent -replace "<!-- names -->",         (NewCONTRIBUTOR)

        GenerateClickEventHandlers

        WriteToScript -Content "`$MainWindowXaml = @`"`n$MainXamlContent`n`"@"
    }
    catch {
        Write-Error "An error occurred while processing the XAML content: $($_.Exception.Message)"
        break
    }

    WriteToScript -Content "#===========================================================================`n#endregion End WPF Main Window`n#==========================================================================="

    # --- LoadXaml ---
    WriteToScript -Content "#===========================================================================`n#region Begin loadXmal`n#==========================================================================="
    $XamlContent = Read-TextFile $LoadXamlScript
    $XamlContent = $XamlContent -replace "#{ThemesSwitch}",   (GenerateThemesSwitch)
    $XamlContent = $XamlContent -replace "#{LangagesSwitch}", (GenerateLanguageSwitch)
    WriteToScript -Content $XamlContent
    WriteToScript -Content "#===========================================================================`n#endregion End loadXmal`n#==========================================================================="

    # --- Main ---
    WriteToScript -Content "#===========================================================================`n#region Begin Main`n#==========================================================================="
    AddFileContentToScript -FilePath $MainScript
    WriteToScript -Content "#===========================================================================`n#endregion End Main`n#==========================================================================="

    # --- Flush once ---
    Flush-Script

    Update-Readme
    Write-Host "`n✅ Build Successful.`n" -ForegroundColor Yellow

    try {
        $param = if ($Debug) { "-Debug" } elseif ($Realsee) { "-Realsee" } else { "" }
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