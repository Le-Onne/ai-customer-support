# Creates the React dashboard from the course's "Admin dashboard" page.
# Run it once from the project folder:
#   powershell -ExecutionPolicy Bypass -File .\setup-dashboard.ps1
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$files = Join-Path $root "dashboard-files"
$dash = Join-Path $root "dashboard"

function Run($what) {
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit code $LASTEXITCODE). Nothing else was changed after this step." }
}

if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
    throw "Node.js is not installed. Run: winget install OpenJS.NodeJS.LTS   then close and reopen the terminal."
}
$major = [int]((node -v).TrimStart("v").Split(".")[0])
if ($major -lt 22) { throw "Node $(node -v) is too old. The course needs Node 22 or later." }
if (-not (Test-Path $files)) { throw "The dashboard-files folder is missing, so the setup already ran." }

Set-Location $root
try {
    # 1. Create the Vite + React + Tailwind + shadcn/ui app (skipped if it already exists).
    if (-not (Test-Path (Join-Path $dash "package.json"))) {
        Write-Host "`n[1/5] Creating the React app in dashboard\ ..." -ForegroundColor Cyan
        npx shadcn@latest init -t vite -n dashboard -b radix -p nova --no-monorepo
        Run "shadcn init"
    } else {
        Write-Host "`n[1/5] dashboard\ already exists, skipping init." -ForegroundColor Cyan
    }
    # The CLI starts its own Git repo inside dashboard\. Remove it so it is part of your main repo.
    if (Test-Path (Join-Path $dash ".git")) { Remove-Item -Recurse -Force (Join-Path $dash ".git") }

    # 2. Add the UI components the pages use.
    Write-Host "`n[2/5] Adding shadcn components ..." -ForegroundColor Cyan
    Set-Location $dash
    npx shadcn@latest add button card input label table tabs textarea badge -y
    Run "shadcn add"

    # 3. Copy the course's files over the generated ones.
    Write-Host "`n[3/5] Copying the dashboard pages ..." -ForegroundColor Cyan
    Get-ChildItem $files -Recurse -File | Where-Object { $_.Name -ne "Dockerfile" } | ForEach-Object {
        $relative = $_.FullName.Substring($files.Length + 1)
        $target = Join-Path $dash $relative
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        Copy-Item $_.FullName $target -Force
        Write-Host "  dashboard\$relative"
    }

    # 4. Check that it compiles.
    Write-Host "`n[4/5] Building (npm run build) ..." -ForegroundColor Cyan
    npm run build
    Run "npm run build"

    # 5. Swap in the Dockerfile that also builds the dashboard, and clean up.
    Write-Host "`n[5/5] Updating the Dockerfile ..." -ForegroundColor Cyan
    Copy-Item (Join-Path $files "Dockerfile") (Join-Path $root "Dockerfile") -Force
    Set-Location $root
    Remove-Item -Recurse -Force $files

    Write-Host "`nDone. The dashboard is in dashboard\ and builds cleanly." -ForegroundColor Green
} finally {
    Set-Location $root
}
