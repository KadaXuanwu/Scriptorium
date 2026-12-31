# Checks restart.ps1, what restarts a script: powershell -NoProfile -File tests/restart.test.ps1 (prints ok or throws).
$ErrorActionPreference = 'Stop'

function Assert-Equal($actual, $expected, [string] $what) {
    if ("$actual" -ne "$expected") {
        throw "${what}: expected '$expected', got '$actual'"
    }
}

# Get-CodeStamp reads the folder of restart.ps1 itself, so the install here is a folder with a copy of it. It is
# inside a dot folder, which must not leave the whole install out.
$top = Join-Path ([IO.Path]::GetTempPath()) ".scriptorium-restart-test-$PID"
$root = Join-Path $top 'install'
New-Item -ItemType Directory -Force $root | Out-Null
try {
    Copy-Item (Join-Path (Split-Path $PSScriptRoot) 'restart.ps1') $root
    . (Join-Path $root 'restart.ps1')
    Assert-Equal (Test-CodeChanged) 'False' 'no change yet'

    # A coding tool's worktree of the install is a whole checkout under a dot folder: its scripts are not the install's.
    foreach ($folder in @('.claude/worktrees/one', '.agents/checkouts/two')) {
        $worktree = Join-Path $root $folder
        New-Item -ItemType Directory -Force $worktree | Out-Null
        Set-Content (Join-Path $worktree 'worker.ps1') '# a session''s edit' -Encoding utf8
        Assert-Equal (Test-CodeChanged) 'False' "a script under $folder of the install"
    }

    Set-Content (Join-Path $root 'worker.ps1') '# a pull' -Encoding utf8
    Assert-Equal (Test-CodeChanged) 'True' 'a script of the install'

    if ($env:OS -eq 'Windows_NT') {
        Assert-Equal "$(Test-MemoryHigh) $(Test-MemoryHigh 1MB)" 'False True' 'the memory of this script: under the limit, and over a lower one'
    }
} finally {
    Remove-Item $top -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Output 'ok'
