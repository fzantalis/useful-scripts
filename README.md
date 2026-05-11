# useful-scripts

A collection of handy utility scripts for automation, file management, and system optimization. 

---

## 📜 Scripts Included

* **[backup_prep.ps1](#backup_prepps1---dynamic-1-level-depth-backup)**: A smart, 1-level deep backup and organization script for cleaning up cluttered directories.

---

## `backup_prep.ps1` - Dynamic 1-Level Depth Backup

This PowerShell script is designed to take a messy root folder (like a user profile) and neatly organize it for backup. Instead of just dumping everything into one folder or recursively digging through thousands of subfolders, it uses a **"1-Level Depth"** logic.

### 🧠 How it Works

1. **Scans Level 0 (Root)**: Any loose files sitting directly in the root folder are sorted into categorized folders (e.g., `Docs`, `Images`, `Code`) based on their file extensions.
2. **Steps into Level 1 (First-tier Folders)**: 
   * Any **loose files** found exactly one level down are pulled out and sorted into the categorized folders.
   * Any **folders** found one level down are **kept completely intact** and moved/copied to a dedicated `Folders` directory.
3. **Skips Junk**: Automatically ignores common system caches and junk folders (like `AppData`, `node_modules`, `.git`) to save time and disk space.

### ✨ Key Features
* **Move or Copy**: Choose whether to copy files to a new location or physically move them (cleaning up the source).
* **Dry Run Mode**: Test the script without actually moving or copying a single file. 
* **Smart Disk Check**: Calculates required space before running. If doing a same-drive move, it recognizes that zero extra space is needed.
* **Auto-Dupe Handling**: Never overwrites your files. If two files have the same name, the script safely renames the duplicate (e.g., `file_2.txt`).
* **Detailed Logging**: Generates a timestamped `.txt` log of every file moved, copied, or skipped.

### 🚀 How to Use

1. **Open the script** in a text editor or PowerShell ISE.
2. **Edit the Configuration Block** at the top of the file to fit your needs:
   ```powershell
   $MODE = "move"                  # Set to "copy" to leave originals untouched
   $DRY_RUN = $false               # HIGHLY RECOMMENDED to set to $true for your first run!
   $ROOT_DIR = $env:USERPROFILE    # The messy folder you want to clean/backup
   $DEST_DIR = "C:\BackupReady"    # Where you want the organized files to go
   ```
3. **Customize the Rules (Optional)**: You can easily add or remove file extensions in the `$FILE_TYPES` dictionary or add directories to the `$SKIP_FOLDERS` array.
4. **Run the script**:
   Open PowerShell and execute the script:
   ```powershell
   .\backup_prep.ps1
   ```

> **⚠️ Warning:** By default, this script is set to `$MODE = "move"`. It will prompt you for confirmation before executing a move operation, but it is highly recommended to run it with `$DRY_RUN = $true` first to review what will happen in the console output!
