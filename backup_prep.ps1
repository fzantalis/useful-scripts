#Requires -Version 5.1
# =============================================================================
#  backup_prep.ps1 — Dynamic 1-Level Depth Backup
#  Scans the root user profile, steps exactly ONE level down into every directory,
#  organizes all loose files found, and preserves all Level-1 subdirectories intact.
# =============================================================================


# =============================================================================
#   ██████╗ ██████╗ ███╗   ██╗███████╗██╗ ██████╗
#  ██╔════╝██╔═══██╗████╗  ██║██╔════╝██║██╔════╝
#  ██║     ██║   ██║██╔██╗ ██║█████╗  ██║██║  ███╗
#  ██║     ██║   ██║██║╚██╗██║██╔══╝  ██║██║   ██║
#  ╚██████╗╚██████╔╝██║ ╚████║██║     ██║╚██████╔╝
#   ╚═════╝ ╚═════╝ ╚═╝  ╚═══╝╚═╝     ╚═╝ ╚═════╝
#
#  Edit the values below before running the script.
# =============================================================================

# --- Operation mode ----------------------------------------------------------
$MODE = "move"

# --- Dry run -----------------------------------------------------------------
$DRY_RUN = $true

# --- Root Directory ----------------------------------------------------------
$ROOT_DIR = $env:USERPROFILE

# --- Destination directory ---------------------------------------------------
$DEST_DIR = Join-Path $env:USERPROFILE "BackupReady"

# --- Destination for whole folders -------------------------------------------
$FOLDERS_DEST_NAME = "Folders"

# --- Folders to SKIP entirely ------------------------------------------------
# Critical system/cache folders that should be ignored to save time/space.
# This applies to folders found at Level 0 or Level 1.
$SKIP_FOLDERS = @(
    "AppData",
    "Application Data",
    "Local Settings",
    "Cookies",
    "NetHood",
    "PrintHood",
    "SendTo",
    "Start Menu",
    "Templates",
    "node_modules",
    ".git",
    "System Volume Information",
    '$Recycle.Bin'
)

# --- File type -> destination folder mapping ---------------------------------
$FILE_TYPES = [ordered]@{
    "Docs"     = @("pdf","doc","docx","odt","xls","xlsx","ods","ppt","pptx","odp",
                   "txt","rtf","md","csv","epub","mobi","pages","numbers","key")
    "Images"   = @("jpg","jpeg","png","gif","bmp","tiff","tif","webp","svg","ico",
                   "heic","heif","raw","cr2","nef","arw","dng","psd","xcf","ai","eps")
    "Videos"   = @("mp4","mkv","avi","mov","wmv","flv","webm","m4v","mpg","mpeg",
                   "3gp","ogv","vob","ts","mts","m2ts")
    "Audio"    = @("mp3","flac","wav","aac","ogg","wma","m4a","opus","aiff","ape",
                   "mid","midi")
    "Archives" = @("zip","tar","gz","bz2","xz","7z","rar","zst","iso","img","cab","msi")
    "Code"     = @("py","js","ts","jsx","tsx","html","css","scss","sass","php","rb",
                   "go","rs","java","c","cpp","h","hpp","cs","swift","kt","sh","bash",
                   "ps1","lua","r","sql","json","xml","yaml","yml","toml","ini","cfg","conf")
    "Fonts"    = @("ttf","otf","woff","woff2","eot")
}


# =============================================================================
#  INTERNALS — no need to edit below this line
# =============================================================================

$script:CountFilesCopied = 0
$script:CountDirsCopied  = 0
$script:CountDupes       = 0
$script:CountErrors      = 0
$script:LogFile          = $null
$script:StartTime        = Get-Date

$script:ExtMap = @{}
foreach ($cat in $FILE_TYPES.Keys) {
    foreach ($ext in $FILE_TYPES[$cat]) {
        $script:ExtMap[$ext] = $cat
    }
}

function Write-Info    ($msg) { Write-Host "[INFO]  $msg" -ForegroundColor Cyan    }
function Write-Ok      ($msg) { Write-Host "[OK]    $msg" -ForegroundColor Green   }
function Write-Warn    ($msg) { Write-Host "[WARN]  $msg" -ForegroundColor Yellow  }
function Write-Err     ($msg) { Write-Host "[ERR]   $msg" -ForegroundColor Red     }
function Write-Dry     ($msg) { Write-Host "[DRY]   $msg" -ForegroundColor Yellow  }
function Write-Section ($msg) { Write-Host "`n--- $msg -------------------------------------------" -ForegroundColor White }

function Write-Log ($msg) {
    if ($script:LogFile) { Add-Content -Path $script:LogFile -Value $msg -Encoding UTF8 }
}

function Get-Category ([string]$ext) {
    if ([string]::IsNullOrEmpty($ext)) { return "Other" }
    $cat = $script:ExtMap[$ext.ToLower()]
    if ($cat) { return $cat } else { return "Other" }
}

function Get-UniqueDest ([string]$destPath) {
    if (-not (Test-Path $destPath)) { return $destPath }
    $dir      = Split-Path $destPath -Parent
    $base     = [System.IO.Path]::GetFileNameWithoutExtension($destPath)
    $ext      = [System.IO.Path]::GetExtension($destPath)
    $counter  = 2
    do {
        $candidate = Join-Path $dir "${base}_${counter}${ext}"
        $counter++
    } while (Test-Path $candidate)
    return $candidate
}

function Format-Bytes ([long]$bytes) {
    if     ($bytes -ge 1GB) { return "{0:N2} GB" -f ($bytes / 1GB) }
    elseif ($bytes -ge 1MB) { return "{0:N2} MB" -f ($bytes / 1MB) }
    elseif ($bytes -ge 1KB) { return "{0:N0} KB" -f ($bytes / 1KB) }
    else                    { return "$bytes B" }
}


# =============================================================================
#  DISK SPACE CHECK
# =============================================================================

function Invoke-DiskSpaceCheck {
    Write-Section "Disk Space Analysis"
    Write-Info "Calculating total size of items (scanning 1 level deep)..."

    [long]$preservedBytes = 0
    [long]$scrapedBytes   = 0

    $L0_Items = Get-ChildItem -Path $ROOT_DIR -Force -ErrorAction SilentlyContinue

    foreach ($L0 in $L0_Items) {
        if ($L0.FullName -like "$DEST_DIR*") { continue }

        if ($L0.PSIsContainer) {
            # --- Level 0 Directory ---
            if ($SKIP_FOLDERS -icontains $L0.Name) { continue }
            
            # Step into Level 1
            $L1_Items = Get-ChildItem -Path $L0.FullName -Force -ErrorAction SilentlyContinue
            foreach ($L1 in $L1_Items) {
                if ($L1.FullName -like "$DEST_DIR*") { continue }
                
                if ($L1.PSIsContainer) {
                    # Level 1 Directory (Kept Intact)
                    if ($SKIP_FOLDERS -icontains $L1.Name) { continue }
                    $size = (Get-ChildItem $L1.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | 
                             Measure-Object -Property Length -Sum).Sum
                    if ($size) { $preservedBytes += $size }
                } else {
                    # Level 1 Loose File
                    $scrapedBytes += $L1.Length
                }
            }
        } else {
            # --- Level 0 Loose File ---
            $scrapedBytes += $L0.Length
        }
    }

    $totalBytes = $preservedBytes + $scrapedBytes

    Write-Host ""
    Write-Info "  Loose files to organize : $(Format-Bytes $scrapedBytes)"
    Write-Info "  Intact folders to copy  : $(Format-Bytes $preservedBytes)"
    Write-Host ("  Total size footprint    : " + (Format-Bytes $totalBytes)) -ForegroundColor White
    Write-Host ""

    $sourceRoot = Split-Path $ROOT_DIR -Qualifier
    $destRoot   = Split-Path $DEST_DIR -Qualifier
    
    try {
        $drive      = Get-PSDrive -Name $destRoot.TrimEnd(':') -ErrorAction Stop
        $freeBytes  = $drive.Free
    } catch {
        $diskInfo  = [System.IO.DriveInfo]::new($destRoot + "\")
        $freeBytes = $diskInfo.AvailableFreeSpace
    }

    Write-Info "  Free space at destination: $(Format-Bytes $freeBytes)"
    
    [long]$requiredFreeSpace = $totalBytes
    
    if ($MODE -eq "move" -and $sourceRoot -eq $destRoot) {
        Write-Ok "Same-drive MOVE detected! Windows will just update the file index."
        Write-Ok "Almost zero extra free space is required for this operation."
        $requiredFreeSpace = 0
    }
    
    Write-Host ""

    if ($freeBytes -lt $requiredFreeSpace) {
        $shortfall = $requiredFreeSpace - $freeBytes
        Write-Err "NOT ENOUGH FREE SPACE!"
        Write-Err "You need $(Format-Bytes $shortfall) more free space on drive $destRoot"
        exit 1
    } elseif ($requiredFreeSpace -gt 0) {
        $headroom = $freeBytes - $requiredFreeSpace
        Write-Ok "Sufficient free space available ($(Format-Bytes $headroom) headroom)."
    } else {
        Write-Ok "Space check passed."
    }
}


# =============================================================================
#  ORGANIZATION HELPERS
# =============================================================================

function Process-LooseFile ($fileItem) {
    $ext      = $fileItem.Extension.TrimStart('.').ToLower()
    $category = Get-Category $ext
    $destFile = Join-Path $DEST_DIR "$category\$($fileItem.Name)"
    $unique   = Get-UniqueDest $destFile

    # Calculate exactly where it's going relative to the Destination (for clean console output)
    $relDest = $unique.Substring($DEST_DIR.Length).TrimStart('\','/')

    if ($unique -ne $destFile) { $script:CountDupes++ }

    if ($DRY_RUN) {
        Write-Dry "Would $($MODE.ToUpper()) file   : $($fileItem.Name)  ->  $relDest"
        Write-Log "[DRY] $MODE file: $($fileItem.FullName)  =>  $unique"
        $script:CountFilesCopied++
        return
    }

    $destDir = Split-Path $unique -Parent
    if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }

    try {
        if ($MODE -eq "copy") {
            Copy-Item -Path $fileItem.FullName -Destination $unique -Force
            Write-Log "[COPY_FILE] $($fileItem.FullName)  =>  $unique"
        } else {
            Move-Item -Path $fileItem.FullName -Destination $unique -Force
            Write-Log "[MOVE_FILE] $($fileItem.FullName)  =>  $unique"
        }
        $script:CountFilesCopied++
    } catch {
        Write-Err "Could not $MODE file: $($fileItem.FullName)"
        Write-Log "[ERROR] Failed to $MODE file: $($fileItem.FullName) | $_"
        $script:CountErrors++
    }
}

function Process-IntactFolder ($dirItem, $L0_Name) {
    $dstFolder = Join-Path $DEST_DIR "$FOLDERS_DEST_NAME\$L0_Name\$($dirItem.Name)"
    
    # Calculate relative path for clean console output
    $relDest = "$FOLDERS_DEST_NAME\$L0_Name\$($dirItem.Name)"

    if ($DRY_RUN) {
        Write-Dry "Would $($MODE.ToUpper()) folder : $($dirItem.Name)  ->  $relDest\"
        Write-Log "[DRY] $MODE folder: $($dirItem.FullName)  =>  $dstFolder"
        $script:CountDirsCopied++
        return
    }

    $dstParent = Split-Path $dstFolder -Parent
    if (-not (Test-Path $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }

    try {
        if ($MODE -eq "copy") {
            Copy-Item -Path $dirItem.FullName -Destination $dstFolder -Recurse -Force
            Write-Ok "Copied folder: $($dirItem.Name)  ->  $relDest\"
            Write-Log "[COPY_DIR] $($dirItem.FullName)  =>  $dstFolder"
        } else {
            Move-Item -Path $dirItem.FullName -Destination $dstFolder -Force
            Write-Ok "Moved folder : $($dirItem.Name)  ->  $relDest\"
            Write-Log "[MOVE_DIR] $($dirItem.FullName)  =>  $dstFolder"
        }
        $script:CountDirsCopied++
    } catch {
        Write-Err "Failed to $MODE folder '$($dirItem.Name)': $_"
        Write-Log "[ERROR] Failed to $MODE folder: $($dirItem.FullName) | $_"
        $script:CountErrors++
    }
}


# =============================================================================
#  MAIN ORGANIZATION LOGIC
# =============================================================================

function Invoke-Organization {
    Write-Section "Processing Items in $ROOT_DIR"

    $L0_Items = Get-ChildItem -Path $ROOT_DIR -Force -ErrorAction SilentlyContinue

    foreach ($L0 in $L0_Items) {
        # Skip destination directory to prevent looping
        if ($L0.FullName -like "$DEST_DIR*") { continue }

        if ($L0.PSIsContainer) {
            # --- LEVEL 0 DIRECTORY ---
            if ($SKIP_FOLDERS -icontains $L0.Name) {
                Write-Info "Skipped folder: $($L0.Name) (matches skip list)"
                Write-Log "[SKIP] Folder matched skip list: $($L0.FullName)"
                continue 
            }

            Write-Info "Stepping into : $($L0.Name)\"
            $L1_Items = Get-ChildItem -Path $L0.FullName -Force -ErrorAction SilentlyContinue

            foreach ($L1 in $L1_Items) {
                if ($L1.FullName -like "$DEST_DIR*") { continue }

                if ($L1.PSIsContainer) {
                    # --- LEVEL 1 DIRECTORY (Copy Intact) ---
                    if ($SKIP_FOLDERS -icontains $L1.Name) { 
                        Write-Log "[SKIP] Folder matched skip list: $($L1.FullName)"
                        continue 
                    }
                    Process-IntactFolder -dirItem $L1 -L0_Name $L0.Name
                } else {
                    # --- LEVEL 1 LOOSE FILE (Organize) ---
                    Process-LooseFile -fileItem $L1
                }
            }
        } else {
            # --- LEVEL 0 LOOSE FILE (Organize) ---
            Process-LooseFile -fileItem $L0
        }
    }
}


# =============================================================================
#  SUMMARY & MAIN
# =============================================================================

function Write-Summary {
    Write-Section "Summary"
    $elapsed = [int]((Get-Date) - $script:StartTime).TotalSeconds

    Write-Host ""
    Write-Host "  Mode            : $($MODE.ToUpper())"   -ForegroundColor White
    Write-Host "  Dry run         : $DRY_RUN"             -ForegroundColor White
    Write-Host "  Root Path       : $ROOT_DIR"            -ForegroundColor White
    Write-Host "  Destination     : $DEST_DIR"            -ForegroundColor White
    Write-Host ""
    Write-Host "  Folders kept intact : $($script:CountDirsCopied)"                       -ForegroundColor Green
    Write-Host "  Loose files sorted  : $($script:CountFilesCopied)"                      -ForegroundColor Green
    Write-Host "  Duplicates found    : $($script:CountDupes)  (renamed with _N suffix)"  -ForegroundColor Yellow
    
    if ($script:CountErrors -gt 0) {
        Write-Host "  Errors              : $($script:CountErrors)  (see log for details)" -ForegroundColor Red
    }
    
    Write-Host "  Elapsed time        : ${elapsed}s"  -ForegroundColor Cyan
    Write-Host ""

    if ($DRY_RUN) {
        Write-Host "  * This was a DRY RUN — nothing was actually changed." -ForegroundColor Yellow
        Write-Host "    Set `$DRY_RUN = `$false to perform the real operation." -ForegroundColor Yellow
    } else {
        Write-Host "  * Done! Your organized backup is at: $DEST_DIR" -ForegroundColor Green
        if ($script:LogFile) {
            Write-Host "    Full log available at: $($script:LogFile)" -ForegroundColor Cyan
        }
    }
    Write-Host ""
}

function Main {
    Clear-Host
    Write-Host ""
    Write-Host "  +==========================================+" -ForegroundColor White
    Write-Host "  |    DYNAMIC 1-LEVEL DEPTH BACKUP SCRIPT   |" -ForegroundColor White
    Write-Host "  +==========================================+" -ForegroundColor White
    Write-Host ""

    if ($MODE -notin @("copy","move")) { Write-Err "MODE must be 'copy' or 'move'."; exit 1 }
    if (-not (Test-Path $ROOT_DIR -PathType Container)) { Write-Err "ROOT_DIR does not exist: $ROOT_DIR"; exit 1 }

    $script:ROOT_DIR_NORM = $ROOT_DIR.TrimEnd('\','/')
    Set-Variable -Name ROOT_DIR -Value $script:ROOT_DIR_NORM -Scope Script

    Write-Info "Root Path   : $ROOT_DIR"
    Write-Info "Destination : $DEST_DIR"
    Write-Info "Mode        : $($MODE.ToUpper())"
    Write-Info "Dry run     : $DRY_RUN"
    Write-Host ""

    if ($MODE -eq "move" -and -not $DRY_RUN) {
        Write-Warn "You are about to MOVE files. Originals will be deleted."
        $confirm = Read-Host "  Are you sure? Type 'yes' to continue"
        if ($confirm -ne "yes") { Write-Info "Aborted."; exit 0 }
    }

    Invoke-DiskSpaceCheck

    if (-not $DRY_RUN) {
        if (-not (Test-Path $DEST_DIR)) { New-Item -ItemType Directory -Path $DEST_DIR -Force | Out-Null }
        $timestamp      = Get-Date -Format "yyyyMMdd_HHmmss"
        $script:LogFile = Join-Path $DEST_DIR "backup_log_$timestamp.txt"
        "Started at $(Get-Date) | MODE=$MODE | ROOT=$ROOT_DIR" | Set-Content -Path $script:LogFile -Encoding UTF8
    }

    Invoke-Organization
    Write-Summary
}

Main
