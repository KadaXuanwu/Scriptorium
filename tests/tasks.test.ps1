# Checks tasks.ps1, what a worker's copy holds and its delete: powershell -NoProfile -File tests/tasks.test.ps1
# (prints ok or throws).
$ErrorActionPreference = 'Stop'
# The PC's files of a test are in a folder of its own (pc.ps1): set before anything loads.
$PcDir = Join-Path ([IO.Path]::GetTempPath()) "scriptorium-test-$PID"
$baseDir = Split-Path $PSScriptRoot
. (Join-Path $baseDir 'tasks.ps1')

function Assert-Equal($actual, $expected, [string] $what) {
    if ("$actual" -ne "$expected") {
        throw "${what}: expected '$expected', got '$actual'"
    }
}

# git with a fixed author and no word on the console. Its notes on the error stream do not stop the test.
function Run-Git([string] $dir) {
    $ErrorActionPreference = 'Continue'
    & git -C $dir -c user.name=test -c user.email=test@example.com -c core.autocrlf=false @args 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "git $args failed in $dir"
    }
}

function Commit([string] $dir, [string] $file) {
    Set-Content (Join-Path $dir $file) $file -Encoding utf8
    Run-Git $dir add $file
    Run-Git $dir commit -m $file
}

$root = Join-Path ([IO.Path]::GetTempPath()) "scriptorium-tasks-test-$PID"
$remote = Join-Path $root 'remote.git'
$main = Join-Path $root 'App'
$copy = "$main-w1"
New-Item -ItemType Directory -Force $remote | Out-Null
Run-Git $remote init --bare
Run-Git $remote symbolic-ref HEAD refs/heads/main
Run-Git $root clone $remote $main
Run-Git $main checkout -b main
Commit $main 'first.txt'
Run-Git $main push -u origin main
Run-Git $root clone $remote $copy

# What the copy holds that GitHub does not have.
Assert-Equal (@(Get-CopyWork $copy) -join ' | ') '' 'a fresh copy holds nothing'
# A ticket branch that was pushed and merged: its GitHub branch is gone.
Run-Git $copy checkout -b t1
Commit $copy 't1.txt'
Run-Git $copy push -u origin t1
Run-Git $copy push origin --delete t1
Run-Git $copy fetch --prune
# One that was pushed, with a commit after the push.
Run-Git $copy checkout -b t2 origin/main
Commit $copy 't2.txt'
Run-Git $copy push -u origin t2
Commit $copy 't2b.txt'
# One that another worker rebased after the push: the commit here is ahead of GitHub's branch and holds nothing new.
Run-Git $copy checkout -b t4 origin/main
Commit $copy 't4.txt'
Run-Git $copy push -u origin t4
Run-Git $main fetch
Run-Git $main checkout t4
Run-Git $main commit --amend -m rebased
Run-Git $main push --force origin t4
Run-Git $copy fetch
Assert-Equal "$(& git -C $copy rev-list --count t4 --not origin/t4)" '1' 'the rebased branch here is ahead of GitHub''s branch'
# One that was never pushed.
Run-Git $copy checkout --no-track -b t3 origin/main
Commit $copy 't3.txt'
Commit $copy 't3b.txt'
Run-Git $copy checkout --detach origin/main
Assert-Equal (@(Get-CopyWork $copy) -join ' | ') 'commits not pushed on t2: 1 | commits not pushed on t3: 2' 'a merged branch does not count; a branch ahead of GitHub and one never pushed do'
Commit $copy 'loose.txt'
Assert-Equal (@(Get-CopyWork $copy) -join ' | ') 'commits on no branch: 1 | commits not pushed on t2: 1 | commits not pushed on t3: 2' 'a commit on no branch'
Run-Git $copy checkout --detach origin/main
Set-Content (Join-Path $copy 'first.txt') 'changed' -Encoding utf8
Run-Git $copy stash
foreach ($name in 'a.txt', 'b.txt', 'c.txt', 'd.txt') {
    Set-Content (Join-Path $copy $name) $name -Encoding utf8
}
Set-Content (Join-Path $copy 'first.txt') 'changed again' -Encoding utf8
Assert-Equal @(Get-CopyWork $copy)[0] 'changed files: first.txt, a.txt, b.txt and 2 more' 'the changed files by name, the first three'
Assert-Equal @(Get-CopyWork $copy)[1] 'stashes: 1' 'a stash'
Assert-Equal (@(Get-CopyWork $root) -join ' | ') 'it is no git checkout, so nothing in it was checked' 'a folder that is no checkout'

# Setup's commit (Publish-SetupFiles). From a checkout that is level with GitHub, the checkout takes it.
$hub = Join-Path $root 'hub.git'
$app = Join-Path $root 'Pub'
$other = Join-Path $root 'Pub-other'
New-Item -ItemType Directory -Force $hub | Out-Null
Run-Git $hub init --bare
Run-Git $hub symbolic-ref HEAD refs/heads/main
Run-Git $root clone $hub $app
Run-Git $app checkout -b main
Run-Git $app config user.name test
Run-Git $app config user.email test@example.com
Run-Git $app config core.autocrlf false
Commit $app 'first.txt'
Commit $app 'skill.md'
Run-Git $app push -u origin main
Run-Git $root clone $hub $other
Set-Content (Join-Path $app 'skill.md') 'new rule' -Encoding utf8
Set-Content (Join-Path $app 'new.json') '{}' -Encoding utf8
Assert-Equal "$(Publish-SetupFiles $app @('skill.md', 'new.json'))" '' 'a level checkout: no line for the owner'
Assert-Equal "$(& git -C $app status --porcelain) $((& git -C $app rev-parse HEAD) -eq (& git -C $hub rev-parse main)) $(& git -C $hub log -1 --format=%s main)" ' True Set up Scriptorium' 'the checkout is clean and level with the pushed commit'
# From a checkout that is behind: the commit goes on GitHub's branch with the named files alone, a changed one and a
# removed one (uninstall.ps1), and nothing is pulled.
Run-Git $other pull
Commit $other 'merged.txt'
Run-Git $other push
Set-Content (Join-Path $app 'first.txt') 'the owner at work' -Encoding utf8
Set-Content (Join-Path $app 'skill.md') 'newer rule' -Encoding utf8
Remove-Item (Join-Path $app 'new.json')
$head = & git -C $app rev-parse HEAD
Assert-Equal ("$(Publish-SetupFiles $app @('skill.md', 'new.json') 'Remove it')" -match "^The checkout is behind GitHub's main") $true 'a checkout that is behind: a line for the owner'
Assert-Equal "$((& git -C $app rev-parse HEAD) -eq $head) $(Test-Path (Join-Path $app 'merged.txt')) $(Get-Content (Join-Path $app 'first.txt'))" 'True False the owner at work' 'the checkout keeps its branch, its files and the owner''s change'
Assert-Equal "$(& git -C $hub diff --name-only main~1 main) | $(& git -C $hub log -1 --format=%s main) | $((& git -C $hub show main:skill.md) -match 'newer rule') | $(& git -C $hub ls-tree --name-only main merged.txt new.json)" 'new.json skill.md | Remove it | True | merged.txt' 'GitHub''s branch has the commit on top, with those files alone'
# Again before a pull: the change is on GitHub already, so no second commit.
$tip = & git -C $hub rev-parse main
Publish-SetupFiles $app @('skill.md', 'new.json') | Out-Null
Assert-Equal ((& git -C $hub rev-parse main) -eq $tip) $true 'a second run pushes nothing'
# The owner's pull then goes through, past the staged files, and keeps their change.
Run-Git $app pull --ff-only
Assert-Equal "$(& git -C $app status --porcelain) $(Test-Path (Join-Path $app 'merged.txt'))" ' M first.txt True' 'the pull brings the commits; only the owner''s change is left'

# The rename: only a worker's copy, and never while a program uses a file in it.
Assert-Equal (Rename-CopyToDelete $main '2') '' 'a worker with no copy'
Assert-Equal (Rename-CopyToDelete $main '1\..\App') '' 'a number only: nothing else becomes a path'
# Only Windows refuses to rename a folder while a program has a file in it open.
if ($OnWindows) {
    $open = [System.IO.File]::Open((Join-Path $copy 'a.txt'), 'Open', 'Read', 'None')
    try {
        Assert-Equal (Rename-CopyToDelete $main '1' 1) '' 'a copy that a program uses stays'
    } finally {
        $open.Close()
    }
}
Assert-Equal (Test-Path -LiteralPath $copy) $true 'the used copy has its name still'
$trash = Rename-CopyToDelete $main '1'
Assert-Equal "$(Test-Path -LiteralPath $copy) $(Test-Path -LiteralPath $trash)" 'False True' 'the copy has the name to delete, and its own name is free'
Assert-Equal (Test-CopyToDelete $main (Split-Path $trash -Leaf)) $true 'a folder to delete, by its name'
Assert-Equal "$(Test-CopyToDelete $main 'App-w1') $(Test-CopyToDelete $main 'App-w1.deleting-old') $(Test-CopyToDelete $main 'Other-w1.deleting-20260101000000') $(Test-CopyToDelete $main 'App.deleting-20260101000000')" 'False False False False' 'no other folder is one'

# The delete: a path longer than 260 characters, a read-only file (git's packs are too), and a link out of the tree.
$long = $trash
1..6 | ForEach-Object { $long = Join-Path $long ('d' * 50) }
if ($OnWindows) {
    $long = "\\?\$long"
}
[System.IO.Directory]::CreateDirectory($long) | Out-Null
[System.IO.File]::WriteAllText("$long$([IO.Path]::DirectorySeparatorChar)deep.txt", 'deep')
Set-ItemProperty (Join-Path $trash 'b.txt') IsReadOnly $true
$outside = Join-Path $root 'outside'
New-Item -ItemType Directory -Force $outside | Out-Null
Set-Content (Join-Path $outside 'keep.txt') 'keep' -Encoding utf8
New-Item -ItemType $(if ($OnWindows) { 'Junction' } else { 'SymbolicLink' }) -Path (Join-Path $trash 'link') -Target $outside | Out-Null
Assert-Equal (Test-Path -LiteralPath (Join-Path $trash 'link/keep.txt')) $true 'the link shows the outside file'
Remove-Tree $trash
Assert-Equal (Test-Path -LiteralPath $trash) $false 'the folder is gone'
Assert-Equal (Get-Content (Join-Path $outside 'keep.txt')) 'keep' 'what a link points at stays'
Assert-Equal (Test-Path -LiteralPath $main) $true 'the main checkout stays'

# The task files of macOS and Linux name the task and its arguments, and read back the same, quotes and spaces kept.
$arguments = '-File "/opt/S/worker.ps1" -Project "/home/me/My Game" -Id 3 -Clone "/home/me/My Game-w3"'
Assert-Equal ((Split-Arguments $arguments) -join '|') '-File|/opt/S/worker.ps1|-Project|/home/me/My Game|-Id|3|-Clone|/home/me/My Game-w3' 'the arguments one by one'
foreach ($mac in @($true, $false)) {
    $read = Read-UnitText (Get-UnitText 'Scriptorium Game worker 3' $arguments '/home/me/My Game' '/usr/bin/pwsh' '/usr/bin' $mac)
    Assert-Equal "$($read.TaskName)|$($read.Arguments)" "Scriptorium Game worker 3|$arguments" "a task file reads back (macOS: $mac)"
    Assert-Equal (Get-TaskProject $read.Arguments) '/home/me/My Game' 'and names its project'
}
$service = Get-UnitText 'Scriptorium Game app' '-File "/S/app/server.ps1" -Project "/a"' '/a' '/usr/bin/pwsh' '/bin:/x%y' $false
Assert-Equal ($service -match '(?m)^ExecStart="/usr/bin/pwsh" "-NoProfile" "-File" "/S/app/server.ps1" "-Project" "/a"$') $true 'the service runs pwsh with each argument whole'
Assert-Equal ($service -match '(?m)^Environment="PATH=/bin:/x%%y"$') $true 'with the PATH, a % doubled for systemd'
$plist = Get-UnitText 'Scriptorium Game app' '-File "/S/app/server.ps1" -Project "/a & b"' '/a & b' '/usr/bin/pwsh' '/bin' $true
Assert-Equal ($plist -match '<string>/a &amp; b</string>') $true 'the agent''s arguments in XML'
Assert-Equal ((Read-UnitText $plist).Arguments) '-File "/S/app/server.ps1" -Project "/a & b"' 'and read back'
Assert-Equal (Read-UnitText "[Unit]`nDescription=other") $null 'a file of another kind is no task'

# The process lookup finds this test with its command line, and the tree kill ends a process with the one it started.
Assert-Equal ([bool]((Get-CommandLines | Where-Object { $_.ProcessId -eq $PID }).CommandLine -match 'tasks\.test\.ps1')) $true 'this test''s command line'
$shell = Get-ShellPath
$parent = Start-Process $shell -NoNewWindow -PassThru -ArgumentList "-NoProfile -Command `"& '$shell' -NoProfile -Command 'Start-Sleep 60'`""
$child = $null
for ($try = 0; $try -lt 40 -and -not $child; $try++) {
    Start-Sleep -Milliseconds 250
    $child = Get-CommandLines | Where-Object { $_.ParentProcessId -eq $parent.Id } | Select-Object -First 1
}
Assert-Equal ([bool]$child) $true 'the started process has its child'
Stop-ProcessTree $parent.Id
Start-Sleep -Milliseconds 500
Assert-Equal "$([bool](Get-Process -Id $parent.Id -ErrorAction SilentlyContinue)) $([bool](Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue))" 'False False' 'the kill ends both'

Remove-Tree $root
'ok'
