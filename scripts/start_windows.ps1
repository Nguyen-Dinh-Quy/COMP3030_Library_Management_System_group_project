<#
  Start the Library Management System on Windows.
  Run it through start-windows.bat in the project folder:
      start-windows.bat           start the app (offers setup if needed)
      start-windows.bat -Setup    rebuild the database and demo data first

  Defaults can be overridden with the LIBRARY_* environment variables
  described in README.md (for example LIBRARY_DESK_PASSWORD).
#>
param([switch]$Setup)

# Native programs report failure through exit codes, which are checked
# after each call. 'Stop' would turn their normal stderr output into errors.
$ErrorActionPreference = 'Continue'
Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)

function Stop-Start([string]$Message) {
    Write-Host ''
    Write-Host $Message -ForegroundColor Red
    exit 1
}

function Write-Step([string]$Message) {
    Write-Host ''
    Write-Host "== $Message" -ForegroundColor Cyan
}

# ---------------------------------------------------------------
# 1. Python 3.11+ and the project's virtual environment
# ---------------------------------------------------------------
$venvPython = Join-Path (Get-Location) '.venv\Scripts\python.exe'
if (-not (Test-Path $venvPython)) {
    Write-Step 'First run: creating the Python environment (.venv)'
    $created = $false
    foreach ($launcher in @(@('py', '-3'), @('python'))) {
        if (-not (Get-Command $launcher[0] -ErrorAction SilentlyContinue)) { continue }
        $launcherArgs = @($launcher | Select-Object -Skip 1)
        & $launcher[0] @launcherArgs -c 'import sys; sys.exit(sys.version_info < (3, 11))'
        if ($LASTEXITCODE -ne 0) { continue }
        & $launcher[0] @launcherArgs -m venv .venv
        if ($LASTEXITCODE -eq 0) { $created = $true; break }
    }
    if (-not $created) {
        Stop-Start 'Python 3.11 or newer was not found. Install it from https://www.python.org/downloads/ (tick "Add python.exe to PATH") and run this again.'
    }
}

$stamp = '.venv\requirements.installed'
$wanted = Get-Content -Raw requirements.txt
$installed = if (Test-Path $stamp) { Get-Content -Raw $stamp } else { '' }
if ($wanted -ne $installed) {
    Write-Step 'Installing the Python packages'
    & $venvPython -m pip install --disable-pip-version-check -q -r requirements.txt
    if ($LASTEXITCODE -ne 0) { Stop-Start 'Installing the packages failed. Check your internet connection and try again.' }
    Copy-Item requirements.txt $stamp
}

# ---------------------------------------------------------------
# 2. Settings. Demo passwords match database/05_roles.sql.
# ---------------------------------------------------------------
if (-not $env:LIBRARY_ADMIN_PASSWORD) { $env:LIBRARY_ADMIN_PASSWORD = 'ChangeMe_Admin_123!' }
if (-not $env:LIBRARY_DESK_PASSWORD)  { $env:LIBRARY_DESK_PASSWORD  = 'ChangeMe_Desk_123!' }
if (-not $env:LIBRARY_SECRET_KEY) {
    $env:LIBRARY_SECRET_KEY = & $venvPython -c 'import secrets; print(secrets.token_urlsafe(32))'
}
$port = if ($env:LIBRARY_PORT) { $env:LIBRARY_PORT } else { '5000' }
$url = "http://127.0.0.1:$port"

# ---------------------------------------------------------------
# 3. Database: build and seed it when asked or when needed
# ---------------------------------------------------------------
function Find-MySql {
    $onPath = Get-Command mysql -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }
    $installed = Get-ChildItem 'C:\Program Files\MySQL\MySQL Server *\bin\mysql.exe' -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1
    if ($installed) { return $installed.FullName }
    return $null
}

function Invoke-Setup {
    Write-Host ''
    Write-Host 'Setup DELETES the library_db database (if it exists), rebuilds it and loads demo data.' -ForegroundColor Yellow
    $answer = Read-Host 'Type YES to continue'
    if ($answer -cne 'YES') { Stop-Start 'Setup cancelled. Nothing was changed.' }

    $mysql = Find-MySql
    if (-not $mysql) { Stop-Start 'The MySQL client (mysql.exe) was not found. Install MySQL Server 8.0 and try again.' }
    $dbHost = if ($env:LIBRARY_DB_HOST) { $env:LIBRARY_DB_HOST } else { '127.0.0.1' }
    $dbPort = if ($env:LIBRARY_DB_PORT) { $env:LIBRARY_DB_PORT } else { '3306' }

    Write-Step 'Building the database. Enter the MySQL root password when asked.'
    & $mysql -h $dbHost -P $dbPort -u root -p -e 'source database/build_all.sql'
    if ($LASTEXITCODE -ne 0) { Stop-Start 'Building the database failed (see the message above). Check the root password and that MySQL is running.' }

    Write-Step 'Importing books from Open Library (needs internet)'
    & $venvPython -m scripts.seed_books --query 'subject:computer_science' --limit 30
    if ($LASTEXITCODE -ne 0) { Stop-Start 'Importing books failed. Check your internet connection, then run: start-windows.bat -Setup' }

    Write-Step 'Creating demo borrowers, copies and a year of loans'
    & $venvPython -m scripts.seed_activity --borrowers 80
    if ($LASTEXITCODE -ne 0) { Stop-Start 'Creating demo activity failed (see the message above).' }
}

if ($Setup) { Invoke-Setup }

Write-Step 'Checking the database'
& $venvPython -m scripts.check_database
$status = $LASTEXITCODE
if ($status -eq 2 -and -not $Setup) {
    $answer = Read-Host 'Set up the database now? [y/N]'
    if ($answer -notmatch '^[Yy]') { Stop-Start 'The app needs the database. Run start-windows.bat again when ready.' }
    Invoke-Setup
    & $venvPython -m scripts.check_database
    $status = $LASTEXITCODE
}
if ($status -ne 0) { Stop-Start 'The database is not ready (see the message above).' }

# ---------------------------------------------------------------
# 4. Start the web app and open the browser once it answers
# ---------------------------------------------------------------
Write-Step "Starting the app at $url"
Write-Host 'Librarian: lib_desk   Admin: lib_admin   (passwords as set in MySQL)'
Write-Host 'Keep this window open while you use the app. Press Ctrl+C to stop.'

$server = Start-Process -FilePath $venvPython -NoNewWindow -PassThru `
    -ArgumentList @('-m', 'flask', '--app', 'app', 'run', '--port', $port)
try {
    $ready = $false
    for ($i = 0; $i -lt 40 -and -not $server.HasExited; $i++) {
        try {
            $client = New-Object System.Net.Sockets.TcpClient
            $client.Connect('127.0.0.1', [int]$port)
            $client.Close()
            $ready = $true
            break
        } catch {
            Start-Sleep -Milliseconds 500
        }
    }
    if ($ready -and $env:LIBRARY_NO_BROWSER -ne '1') { Start-Process $url } elseif ($server.HasExited) { Stop-Start "The app stopped. Is port $port already in use? Set LIBRARY_PORT to another port." }
    $server.WaitForExit()
} finally {
    if (-not $server.HasExited) { Stop-Process -Id $server.Id -Force }
}
