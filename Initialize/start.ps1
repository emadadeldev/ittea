# ================================
#region Elevate first (avoids loading the splash and checking updates twice)
# ================================
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    $psArgs = if ($PSCommandPath) {
        "-ExecutionPolicy Bypass -NoProfile -File `"$PSCommandPath`""
    } else {
        "-ExecutionPolicy Bypass -NoProfile -Command `"$($MyInvocation.MyCommand.Definition)`""
    }
    Start-Process -FilePath "PowerShell" -ArgumentList $psArgs -Verb RunAs
    exit
}
# ================================
#endregion Elevate
# ================================

# Console appearance
$Host.UI.RawUI.BackgroundColor = 'Black'
$Host.UI.RawUI.WindowTitle     = "Install Twaeks Tool"
Clear-Host

# Load assemblies
Add-Type -AssemblyName 'System.Windows.Forms', 'PresentationFramework', 'PresentationCore', 'WindowsBase', 'System.Net.Http'

# Splash window
$reader = New-Object System.Xml.XmlNodeReader ([xml]$SplashWindowContent)
$splash = [Windows.Markup.XamlReader]::Load($reader)
$splash.Show()

# ================================
#region Hashtable
# ================================
$itt = [Hashtable]::Synchronized(@{
    ProcessRunning = $false
    database       = @{}
    api            = $null
    version        = "#{replaceme}"
    registryPath   = "HKCU:\Software\ITT@emadadel"
    Theme          = "default"
    Date           = (Get-Date -Format "MM/dd/yyyy")
    Language       = "default"
    ittDir         = "$env:ProgramData\itt\"
    command        = $MyInvocation.MyCommand.Definition
})
# ================================
#endregion Hashtable
# ================================

# ================================
#region Check for updates
# ================================
if (-not $Debug) {
    Write-Host "`n  Checking everything...`n"

    while ($true) {
        try {
            $latestVersion = (Invoke-RestMethod -Uri "https://raw.githubusercontent.com/emadadeldev/ittea/refs/heads/main/version.txt" -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop).Trim()

            if ($latestVersion -ne $itt.version) {
                $splash.Close()
                Write-Host "  YOU ARE USING AN OLD VERSION OF ITT. PORTABLE SCRIPT IS NOT RECOMMENDED`n  PLEASE USE THE LATEST VERSION FROM THE OFFICIAL COMMANDS AT https://github.com/emadadeldev/ittea" -ForegroundColor Red
                Read-Host "   Press Enter to visit https://github.com/emadadeldev/ittea"
                Start-Process "https://github.com/emadadeldev/ittea"
                exit
            }
            break
        }
        catch {
            Write-Host "  Unstable internet connection detected. Retrying in 10 seconds...`n" -ForegroundColor Yellow
            Start-Sleep -Seconds 10
        }
    }
}
# ================================
#endregion Check for updates
# ================================

Write-Host "  Version [$($itt.version)]" -ForegroundColor Green
Write-Host "  Status [Verified]" -ForegroundColor Green
Write-Host "`n  Relax, good things are loading… almost there!`n"

# ================================
#region Maximize console window
# ================================
if (-not ('Win32' -as [type])) {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32 {
    [DllImport("user32.dll")]
    public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();
}
"@
}
[void][Win32]::ShowWindowAsync([Win32]::GetConsoleWindow(), 3)
# ================================
#endregion Maximize console window
# ================================

# Create directories (logs included) and start transcript
$logDir = Join-Path $itt.ittDir "logs"
if (-not (Test-Path -Path $logDir)) { [void](New-Item -ItemType Directory -Path $logDir -Force) }
Start-Transcript -Path (Join-Path $logDir "log_$(Get-Date -Format 'yyyy-MM-dd').log") -Append -Force *> $null