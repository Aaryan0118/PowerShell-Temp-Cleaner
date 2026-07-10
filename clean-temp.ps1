<#
.SYNOPSIS
    Cleans temporary files from Windows Temp, User Temp, and optional extra locations.

.DESCRIPTION
    TEMP CLEANER is a PowerShell utility that safely removes temporary files from common
    Windows locations. It reports items found/deleted/remaining, files vs folders deleted,
    total disk space freed, and per-exception-type error counts, then writes a timestamped
    log file for every run so history is preserved across runs.

.PARAMETER VerboseOutput
    Show a per-item "Deleted" / "Skipped" line during cleanup.

.PARAMETER Auto
    Skip the Y/N confirmation prompt and start cleanup immediately.

.PARAMETER SkipPrompt
    Same effect as -Auto; skip the Y/N confirmation prompt.

.PARAMETER IncludePrefetch
    Also clean C:\Windows\Prefetch (Administrator required). Off by default.

.PARAMETER IncludeRecent
    Also clean the current user's Recent Items folder. Off by default.

.PARAMETER IncludeWindowsUpdateCache
    Also clean C:\Windows\SoftwareDistribution\Download (Administrator required).
    Off by default. For a completely clean removal, consider stopping the
    Windows Update service (wuauserv) before running with this switch.

.PARAMETER IncludeRecycleBin
    Also empty the Recycle Bin. This is destructive and off by default.

.PARAMETER Version
    Print version information and exit without cleaning anything.

.EXAMPLE
    .\TempCleaner.ps1
    Runs interactively, asking for confirmation before cleaning Windows Temp and User Temp.

.EXAMPLE
    .\TempCleaner.ps1 -Auto -VerboseOutput
    Runs without prompting and shows per-item detail.

.EXAMPLE
    .\TempCleaner.ps1 -Auto -IncludePrefetch -IncludeRecent
    Runs without prompting and also cleans Prefetch and Recent Items.

.EXAMPLE
    .\TempCleaner.ps1 -Version
    Prints version information and exits.

.NOTES
    Author        : Your Name
    Version       : 2.0
    Last Updated  : 2026-07-10
#>

param
(
    [switch]$VerboseOutput,
    [switch]$Auto,
    [switch]$SkipPrompt,
    [switch]$IncludePrefetch,
    [switch]$IncludeRecent,
    [switch]$IncludeWindowsUpdateCache,
    [switch]$IncludeRecycleBin,
    [switch]$Version
)

# ------------------------------------------
# Version Information
# ------------------------------------------

$ScriptVersion = "2.0"
$BuildDate     = "2026.07"
$Author        = "Your Name"

if ($Version)
{
    Write-Host ""
    Write-Host "TEMP CLEANER" -ForegroundColor Green
    Write-Host "Version : $ScriptVersion"
    Write-Host "Build   : $BuildDate"
    Write-Host "Author  : $Author"
    Write-Host ""
    return
}

# ------------------------------------------
# Function : Format-Size
# Converts a byte count into a readable string
# ------------------------------------------

function Format-Size
{
    param
    (
        [double]$Bytes
    )

    if ($Bytes -ge 1GB)
    {
        return ("{0:N2} GB" -f ($Bytes / 1GB))
    }
    elseif ($Bytes -ge 1MB)
    {
        return ("{0:N2} MB" -f ($Bytes / 1MB))
    }
    elseif ($Bytes -ge 1KB)
    {
        return ("{0:N2} KB" -f ($Bytes / 1KB))
    }
    else
    {
        return "$Bytes Bytes"
    }
}

# ------------------------------------------
# Function : Clean-TempFolder
# Cleans a single folder location and returns
# a result object with full statistics.
# ------------------------------------------

function Clean-TempFolder
{
    param
    (
        [string]$FolderPath,
        [string]$FolderName,
        [bool]$RequireAdmin,
        [bool]$IsAdmin,
        [bool]$VerboseMode,
        [int]$StepNumber,
        [int]$TotalSteps
    )

    $total          = 0
    $deleted        = 0
    $filesDeleted   = 0
    $foldersDeleted = 0
    $sizeFreed      = 0
    $remaining      = 0
    $status         = ""
    $errorCount     = 0
    $errorBreakdown = @{}

    $overallPercent = [Math]::Round((($StepNumber - 1) / $TotalSteps) * 100)
    Write-Progress -Id 1 -Activity "Temp Cleaner - Overall Progress" `
        -Status "$FolderName ($StepNumber of $TotalSteps)" -PercentComplete $overallPercent

    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host $FolderName -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Cyan

    if (Test-Path $FolderPath)
    {
        Write-Host "Folder Status : Found" -ForegroundColor Green
        Write-Host "Path          : $FolderPath"

        $items = Get-ChildItem $FolderPath -Force -ErrorAction SilentlyContinue
        $total = $items.Count

        Write-Host "Items Found   : $total"

        if ($RequireAdmin -and (-not $IsAdmin))
        {
            $status = "Skipped (Administrator required)"
            Write-Host "Status        : $status" -ForegroundColor Yellow
        }
        else
        {
            $current = 0

            foreach ($item in $items)
            {
                $current++

                if ($total -gt 0)
                {
                    $innerPercent = [Math]::Round(($current / $total) * 100)
                }
                else
                {
                    $innerPercent = 100
                }

                Write-Progress -Id 2 -ParentId 1 -Activity "Cleaning $FolderName" `
                    -Status $item.Name -PercentComplete $innerPercent

                try
                {
                    $itemSize = 0

                    if ($item.PSIsContainer)
                    {
                        $sizeResult = Get-ChildItem $item.FullName -Recurse -Force -File -ErrorAction SilentlyContinue |
                            Measure-Object -Property Length -Sum

                        if ($sizeResult.Sum)
                        {
                            $itemSize = $sizeResult.Sum
                        }
                    }
                    else
                    {
                        $itemSize = $item.Length
                    }

                    Remove-Item -LiteralPath $item.FullName -Force -Recurse -ErrorAction Stop

                    $deleted++
                    $sizeFreed += $itemSize

                    if ($item.PSIsContainer)
                    {
                        $foldersDeleted++
                    }
                    else
                    {
                        $filesDeleted++
                    }

                    if ($VerboseMode)
                    {
                        Write-Host "Deleted  : $($item.Name)" -ForegroundColor DarkGray
                    }
                }
                catch
                {
                    $errorCount++
                    $errType = $_.Exception.GetType().Name

                    if ($errorBreakdown.ContainsKey($errType))
                    {
                        $errorBreakdown[$errType]++
                    }
                    else
                    {
                        $errorBreakdown[$errType] = 1
                    }

                    if ($VerboseMode)
                    {
                        Write-Host "Skipped  : $($item.Name) ($errType)" -ForegroundColor DarkYellow
                    }
                }
            }

            Write-Progress -Id 2 -Activity "Cleaning $FolderName" -Completed

            if ($errorCount -gt 0)
            {
                Write-Host ""
                Write-Host "ERROR SUMMARY" -ForegroundColor Red
                Write-Host "Folder      : $FolderName" -ForegroundColor Yellow
                Write-Host "Item Errors : $errorCount" -ForegroundColor Yellow

                foreach ($key in $errorBreakdown.Keys)
                {
                    Write-Host "  $key : $($errorBreakdown[$key])" -ForegroundColor Yellow
                }

                Write-Host "Action      : Cleanup will continue..." -ForegroundColor Cyan
            }

            # Remove any empty folders left behind
            Get-ChildItem $FolderPath -Recurse -Force -Directory -ErrorAction SilentlyContinue |
                Sort-Object -Property FullName -Descending |
                Where-Object { (Get-ChildItem $_.FullName -Force -ErrorAction SilentlyContinue).Count -eq 0 } |
                Remove-Item -Force -ErrorAction SilentlyContinue

            $remaining = (Get-ChildItem $FolderPath -Force -Recurse -ErrorAction SilentlyContinue).Count

            Write-Host "Deleted       : $deleted" -ForegroundColor Green
            Write-Host "Remaining     : $remaining" -ForegroundColor Yellow

            if ($remaining -gt 0)
            {
                $status = "Some files are currently in use."
                Write-Host "Status        : $status" -ForegroundColor Yellow
            }
            else
            {
                $status = "Cleaned successfully."
                Write-Host "Status        : $status" -ForegroundColor Green
            }
        }
    }
    else
    {
        $status = "Folder Not Found"
        Write-Host "Folder Status : Not Found" -ForegroundColor Red
    }

    $percentCleaned = 100
    if ($total -gt 0)
    {
        $percentCleaned = [Math]::Round(($deleted / $total) * 100, 0)
    }

    return [PSCustomObject]@{
        Total          = $total
        Deleted        = $deleted
        FilesDeleted   = $filesDeleted
        FoldersDeleted = $foldersDeleted
        SizeFreed      = $sizeFreed
        Remaining      = $remaining
        Status         = $status
        PercentCleaned = $percentCleaned
        ErrorCount     = $errorCount
        ErrorBreakdown = $errorBreakdown
    }
}

# ------------------------------------------
# Function : Clean-RecycleBin
# Empties the Recycle Bin. Kept separate from
# Clean-TempFolder since it is not a plain
# filesystem folder and uses its own APIs.
# NOTE: precise per-item size freed is not
# available from the Recycle Bin COM interface,
# so SizeFreed is reported as 0 for this step.
# ------------------------------------------

function Clean-RecycleBin
{
    param
    (
        [bool]$VerboseMode,
        [int]$StepNumber,
        [int]$TotalSteps
    )

    $status  = ""
    $total   = 0
    $deleted = 0

    $overallPercent = [Math]::Round((($StepNumber - 1) / $TotalSteps) * 100)
    Write-Progress -Id 1 -Activity "Temp Cleaner - Overall Progress" `
        -Status "RECYCLE BIN ($StepNumber of $TotalSteps)" -PercentComplete $overallPercent

    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "RECYCLE BIN" -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Cyan

    try
    {
        $shell = New-Object -ComObject Shell.Application
        $recycleBin = $shell.Namespace(0xA)
        $total = $recycleBin.Items().Count

        Write-Host "Items Found   : $total"

        Clear-RecycleBin -Force -ErrorAction Stop

        $deleted = $total
        $status = "Cleaned successfully."
        Write-Host "Status        : $status" -ForegroundColor Green
    }
    catch
    {
        $status = "Skipped: $($_.Exception.Message)"
        Write-Host "Status        : $status" -ForegroundColor Yellow

        if ($VerboseMode)
        {
            Write-Host "Detail        : $($_.Exception.GetType().Name)" -ForegroundColor DarkYellow
        }
    }

    $percentCleaned = 100
    if ($total -gt 0)
    {
        $percentCleaned = [Math]::Round(($deleted / $total) * 100, 0)
    }

    return [PSCustomObject]@{
        Total          = $total
        Deleted        = $deleted
        FilesDeleted   = $deleted
        FoldersDeleted = 0
        SizeFreed      = 0
        Remaining      = ($total - $deleted)
        Status         = $status
        PercentCleaned = $percentCleaned
        ErrorCount     = 0
        ErrorBreakdown = @{}
    }
}

# ==========================================
# MAIN SCRIPT
# ==========================================

Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "          TEMP CLEANER v$ScriptVersion" -ForegroundColor Green
Write-Host "==========================================" -ForegroundColor Cyan

$tempFolder  = $env:TEMP
$windowsTemp = "C:\Windows\Temp"

# ------------------------------------------
# Log File (rotated: one timestamped file per run)
# ------------------------------------------

if ($PSScriptRoot)
{
    $logDir = $PSScriptRoot
}
else
{
    $logDir = Get-Location
}

$logFile = Join-Path $logDir "cleanup-$(Get-Date -Format 'yyyy-MM-dd-HH-mm').txt"

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

"" | Out-File $logFile -Encoding UTF8

Write-Host "Date : $(Get-Date -Format 'dd-MMM-yyyy')" -ForegroundColor White
Write-Host "Time : $(Get-Date -Format 'hh:mm:ss tt')" -ForegroundColor White
Write-Host ""

"==========================================" | Out-File $logFile -Append -Encoding UTF8
"TEMP CLEANER v$ScriptVersion" | Out-File $logFile -Append -Encoding UTF8
"==========================================" | Out-File $logFile -Append -Encoding UTF8
"Date : $(Get-Date -Format 'dd-MMM-yyyy')" | Out-File $logFile -Append -Encoding UTF8
"Time : $(Get-Date -Format 'hh:mm:ss tt')" | Out-File $logFile -Append -Encoding UTF8
"" | Out-File $logFile -Append -Encoding UTF8

# ------------------------------------------
# Confirmation Prompt (skipped with -Auto / -SkipPrompt)
# ------------------------------------------

if ($Auto -or $SkipPrompt)
{
    Write-Host "Do you want to start cleanup? (Y/N) : Auto-confirmed (-Auto/-SkipPrompt)" -ForegroundColor Cyan
    $choice = "Y"
}
else
{
    $choice = (Read-Host "Do you want to start cleanup? (Y/N)").Trim().ToUpper()
}

if ($choice -ne "Y")
{
    Write-Host ""
    Write-Host "Cleanup Cancelled." -ForegroundColor Yellow
    Read-Host "Press Enter to Exit"
    return
}

Write-Host ""
Write-Host "Starting cleanup process..." -ForegroundColor Cyan
Write-Host ""

# ------------------------------------------
# Administrator Check
# ------------------------------------------

$currentUser = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal   = New-Object Security.Principal.WindowsPrincipal($currentUser)
$admin       = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($admin)
{
    Write-Host "Administrator : YES" -ForegroundColor Green
}
else
{
    Write-Host "Administrator : NO" -ForegroundColor Red
}

# ------------------------------------------
# Run Cleanup Across All Enabled Locations
# ------------------------------------------

$stepTotal = 2
if ($IncludePrefetch)            { $stepTotal++ }
if ($IncludeRecent)              { $stepTotal++ }
if ($IncludeWindowsUpdateCache)  { $stepTotal++ }
if ($IncludeRecycleBin)          { $stepTotal++ }

$stepCurrent = 1
$results = @()

Write-Host ""
Write-Host "Checking Windows Temp..." -ForegroundColor Cyan
$windowsResult = Clean-TempFolder -FolderPath $windowsTemp -FolderName "WINDOWS TEMP" `
    -RequireAdmin $true -IsAdmin $admin -VerboseMode $VerboseOutput.IsPresent `
    -StepNumber $stepCurrent -TotalSteps $stepTotal
$results += [PSCustomObject]@{ Name = "Windows Temp"; Result = $windowsResult }
$stepCurrent++

Write-Host ""
Write-Host "Cleaning User Temp..." -ForegroundColor Cyan
$userResult = Clean-TempFolder -FolderPath $tempFolder -FolderName "USER TEMP" `
    -RequireAdmin $false -IsAdmin $admin -VerboseMode $VerboseOutput.IsPresent `
    -StepNumber $stepCurrent -TotalSteps $stepTotal
$results += [PSCustomObject]@{ Name = "User Temp"; Result = $userResult }
$stepCurrent++

if ($IncludePrefetch)
{
    Write-Host ""
    Write-Host "Cleaning Prefetch..." -ForegroundColor Cyan
    $prefetchResult = Clean-TempFolder -FolderPath "C:\Windows\Prefetch" -FolderName "PREFETCH" `
        -RequireAdmin $true -IsAdmin $admin -VerboseMode $VerboseOutput.IsPresent `
        -StepNumber $stepCurrent -TotalSteps $stepTotal
    $results += [PSCustomObject]@{ Name = "Prefetch"; Result = $prefetchResult }
    $stepCurrent++
}

if ($IncludeRecent)
{
    Write-Host ""
    Write-Host "Cleaning Recent Items..." -ForegroundColor Cyan
    $recentPath = Join-Path $env:APPDATA "Microsoft\Windows\Recent"
    $recentResult = Clean-TempFolder -FolderPath $recentPath -FolderName "RECENT ITEMS" `
        -RequireAdmin $false -IsAdmin $admin -VerboseMode $VerboseOutput.IsPresent `
        -StepNumber $stepCurrent -TotalSteps $stepTotal
    $results += [PSCustomObject]@{ Name = "Recent Items"; Result = $recentResult }
    $stepCurrent++
}

if ($IncludeWindowsUpdateCache)
{
    Write-Host ""
    Write-Host "Cleaning Windows Update Cache..." -ForegroundColor Cyan
    $wuResult = Clean-TempFolder -FolderPath "C:\Windows\SoftwareDistribution\Download" -FolderName "WINDOWS UPDATE CACHE" `
        -RequireAdmin $true -IsAdmin $admin -VerboseMode $VerboseOutput.IsPresent `
        -StepNumber $stepCurrent -TotalSteps $stepTotal
    $results += [PSCustomObject]@{ Name = "Windows Update Cache"; Result = $wuResult }
    $stepCurrent++
}

if ($IncludeRecycleBin)
{
    Write-Host ""
    Write-Host "Emptying Recycle Bin..." -ForegroundColor Cyan
    $recycleResult = Clean-RecycleBin -VerboseMode $VerboseOutput.IsPresent `
        -StepNumber $stepCurrent -TotalSteps $stepTotal
    $results += [PSCustomObject]@{ Name = "Recycle Bin"; Result = $recycleResult }
    $stepCurrent++
}

Write-Progress -Id 1 -Activity "Temp Cleaner - Overall Progress" -Completed

# ------------------------------------------
# Write Per-Location Details to Log File
# ------------------------------------------

foreach ($entry in $results)
{
    "" | Out-File $logFile -Append -Encoding UTF8
    $entry.Name.ToUpper() | Out-File $logFile -Append -Encoding UTF8
    "Items Found : $($entry.Result.Total)" | Out-File $logFile -Append -Encoding UTF8
    "Deleted     : $($entry.Result.Deleted)" | Out-File $logFile -Append -Encoding UTF8
    "Remaining   : $($entry.Result.Remaining)" | Out-File $logFile -Append -Encoding UTF8
    "Cleaned     : $($entry.Result.PercentCleaned)%" | Out-File $logFile -Append -Encoding UTF8
    "Errors      : $($entry.Result.ErrorCount)" | Out-File $logFile -Append -Encoding UTF8

    foreach ($key in $entry.Result.ErrorBreakdown.Keys)
    {
        "  $key : $($entry.Result.ErrorBreakdown[$key])" | Out-File $logFile -Append -Encoding UTF8
    }

    "Status      : $($entry.Result.Status)" | Out-File $logFile -Append -Encoding UTF8
}

Write-Host ""
Write-Host "Generating Cleanup Report..." -ForegroundColor Cyan
Write-Host ""

# ------------------------------------------
# Aggregate Totals Across All Locations
# ------------------------------------------

$totalFound               = 0
$totalDeletedAll          = 0
$totalFilesDeleted        = 0
$totalFoldersDeleted      = 0
$totalSizeFreed           = 0
$totalRemaining           = 0
$totalErrors              = 0
$aggregatedErrorBreakdown = @{}

foreach ($entry in $results)
{
    $totalFound          += $entry.Result.Total
    $totalDeletedAll     += $entry.Result.Deleted
    $totalFilesDeleted   += $entry.Result.FilesDeleted
    $totalFoldersDeleted += $entry.Result.FoldersDeleted
    $totalSizeFreed      += $entry.Result.SizeFreed
    $totalRemaining      += $entry.Result.Remaining
    $totalErrors         += $entry.Result.ErrorCount

    foreach ($key in $entry.Result.ErrorBreakdown.Keys)
    {
        if ($aggregatedErrorBreakdown.ContainsKey($key))
        {
            $aggregatedErrorBreakdown[$key] += $entry.Result.ErrorBreakdown[$key]
        }
        else
        {
            $aggregatedErrorBreakdown[$key] = $entry.Result.ErrorBreakdown[$key]
        }
    }
}

$overallPercentCleaned = 100
if ($totalFound -gt 0)
{
    $overallPercentCleaned = [Math]::Round(($totalDeletedAll / $totalFound) * 100, 0)
}

$overallStatus = "SUCCESS"
if ($totalRemaining -gt 0 -or $totalErrors -gt 0)
{
    $overallStatus = "COMPLETED WITH WARNINGS"
}

$sizeFreedDisplay = Format-Size -Bytes $totalSizeFreed

# ------------------------------------------
# Console Summary
# ------------------------------------------

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "SUMMARY" -ForegroundColor Magenta
Write-Host "==========================================" -ForegroundColor Cyan

foreach ($entry in $results)
{
    Write-Host ""
    Write-Host $entry.Name -ForegroundColor Yellow
    Write-Host "  Found      : $($entry.Result.Total)"
    Write-Host "  Deleted    : $($entry.Result.Deleted)" -ForegroundColor Green
    Write-Host "  Remaining  : $($entry.Result.Remaining)" -ForegroundColor Yellow
    Write-Host "  Cleaned    : $($entry.Result.PercentCleaned)%" -ForegroundColor Cyan

    if ($entry.Result.ErrorCount -gt 0)
    {
        Write-Host "  Errors     : $($entry.Result.ErrorCount)" -ForegroundColor Yellow

        foreach ($key in $entry.Result.ErrorBreakdown.Keys)
        {
            Write-Host "    $key : $($entry.Result.ErrorBreakdown[$key])" -ForegroundColor Yellow
        }
    }
}

Write-Host ""
Write-Host "Overall" -ForegroundColor Yellow
Write-Host "  Files Deleted    : $totalFilesDeleted" -ForegroundColor Green
Write-Host "  Folders Deleted  : $totalFoldersDeleted" -ForegroundColor Green
Write-Host "  Total Size Freed : $sizeFreedDisplay" -ForegroundColor Green
Write-Host "  Total Found      : $totalFound"
Write-Host "  Total Deleted    : $totalDeletedAll" -ForegroundColor Green
Write-Host "  Total Remaining  : $totalRemaining" -ForegroundColor Yellow
Write-Host "  Cleanup Percent  : $overallPercentCleaned%" -ForegroundColor Cyan

if ($overallStatus -eq "SUCCESS")
{
    Write-Host "  Overall Status   : $overallStatus" -ForegroundColor Green
}
else
{
    Write-Host "  Overall Status   : $overallStatus" -ForegroundColor Yellow
}

# ------------------------------------------
# Write Summary to Log File
# ------------------------------------------

"" | Out-File $logFile -Append -Encoding UTF8
"SUMMARY" | Out-File $logFile -Append -Encoding UTF8
"------------------------------------------" | Out-File $logFile -Append -Encoding UTF8

foreach ($entry in $results)
{
    "$($entry.Name) Found      : $($entry.Result.Total)" | Out-File $logFile -Append -Encoding UTF8
    "$($entry.Name) Deleted    : $($entry.Result.Deleted)" | Out-File $logFile -Append -Encoding UTF8
    "$($entry.Name) Remaining  : $($entry.Result.Remaining)" | Out-File $logFile -Append -Encoding UTF8
    "$($entry.Name) Cleaned    : $($entry.Result.PercentCleaned)%" | Out-File $logFile -Append -Encoding UTF8
    "$($entry.Name) Status     : $($entry.Result.Status)" | Out-File $logFile -Append -Encoding UTF8
    "" | Out-File $logFile -Append -Encoding UTF8
}

"Files Deleted       : $totalFilesDeleted" | Out-File $logFile -Append -Encoding UTF8
"Folders Deleted     : $totalFoldersDeleted" | Out-File $logFile -Append -Encoding UTF8
"Total Size Freed    : $sizeFreedDisplay" | Out-File $logFile -Append -Encoding UTF8
"Total Found         : $totalFound" | Out-File $logFile -Append -Encoding UTF8
"Total Deleted       : $totalDeletedAll" | Out-File $logFile -Append -Encoding UTF8
"Total Remaining     : $totalRemaining" | Out-File $logFile -Append -Encoding UTF8
"Cleanup Percentage  : $overallPercentCleaned%" | Out-File $logFile -Append -Encoding UTF8

if ($totalErrors -gt 0)
{
    "Total Errors        : $totalErrors" | Out-File $logFile -Append -Encoding UTF8

    foreach ($key in $aggregatedErrorBreakdown.Keys)
    {
        "  $key : $($aggregatedErrorBreakdown[$key])" | Out-File $logFile -Append -Encoding UTF8
    }
}

"Overall Status      : $overallStatus" | Out-File $logFile -Append -Encoding UTF8
"------------------------------------------" | Out-File $logFile -Append -Encoding UTF8

# ------------------------------------------
# Execution Time and Log Location
# ------------------------------------------

$stopwatch.Stop()

"" | Out-File $logFile -Append -Encoding UTF8
("Execution Time : {0:N2} Seconds" -f $stopwatch.Elapsed.TotalSeconds) | Out-File $logFile -Append -Encoding UTF8
"Cleanup Completed Successfully!" | Out-File $logFile -Append -Encoding UTF8
"Log File : $logFile" | Out-File $logFile -Append -Encoding UTF8
"" | Out-File $logFile -Append -Encoding UTF8
"==========================================" | Out-File $logFile -Append -Encoding UTF8

# ------------------------------------------
# Log Footer
# ------------------------------------------

"" | Out-File $logFile -Append -Encoding UTF8
"------------------------------------------" | Out-File $logFile -Append -Encoding UTF8
"End of Report" | Out-File $logFile -Append -Encoding UTF8
"Generated by TEMP CLEANER v$ScriptVersion" | Out-File $logFile -Append -Encoding UTF8
"------------------------------------------" | Out-File $logFile -Append -Encoding UTF8

Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Cleanup Completed Successfully!" -ForegroundColor Green
Write-Host ("Execution Time : {0:N2} Seconds" -f $stopwatch.Elapsed.TotalSeconds) -ForegroundColor Cyan
Write-Host ""
Write-Host "Log File Saved :" -ForegroundColor Cyan
Write-Host "Path : $logFile" -ForegroundColor White
Write-Host "==========================================" -ForegroundColor Cyan