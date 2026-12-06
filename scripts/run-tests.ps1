$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Push-Location $RepoRoot

try {
    $luaCmd = Get-Command lua, luajit, lua5.1, lua54 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($luaCmd) {
        Write-Host "Running tests with $($luaCmd.Source)..." -ForegroundColor Cyan
        & $luaCmd.Source "tests/run_tests.lua"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        exit 0
    }

    $extRoots = @(
        (Join-Path $env:USERPROFILE ".vscode\extensions"),
        (Join-Path $env:USERPROFILE ".vscode-insiders\extensions"),
        (Join-Path $env:USERPROFILE ".antigravity\extensions")
    )
    foreach ($root in $extRoots) {
        if (Test-Path $root) {
            $luals = Get-ChildItem $root -Filter "lua-language-server.exe" -Recurse -ErrorAction SilentlyContinue |
                Sort-Object FullName -Descending |
                Select-Object -First 1
            if ($luals) {
                Write-Host "Running tests with Sumneko Lua runtime ($($luals.FullName))..." -ForegroundColor Cyan
                & $luals.FullName -e "dofile('tests/run_tests.lua'); os.exit(0)"
                if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
                exit 0
            }
        }
    }

    throw "No Lua runtime found. Install Lua / LuaJIT or the VS Code 'sumneko.lua' extension."
} finally {
    Pop-Location
}
