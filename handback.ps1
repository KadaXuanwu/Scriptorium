# Hand back (docs/QUEUE.md, The usage limit): a ticket whose run a usage limit would hold for long goes back to the
# queue, with its work on its branch on GitHub. Dot-sourced by worker.ps1, checked by tests/handback.test.ps1.

# Whether a run that a usage limit ended hands its ticket back instead of being held: a ticket (a PR's job stays its
# worker's), held for the plan's own limit or at the workers' stop line ($end, what Invoke-Worker returns: not for a
# pause, its account or a model's window), `handBack` set ($hours above 0), and the account full until more than
# $hours after $now ($fullUntil: budget.ps1, Get-FullUntil, 0 with no window at its stop line). For the plan's limit
# the hold's own reset ($resetsAt) is that far away too; a run at the stop line has none.
# The account must be full because a dispatcher reads only the windows: with room in the account's reading, or room
# soon (a window at its ceiling under the stop line, as its guards' reserve shrinks), its workers would take the ticket
# again, stop again and hand it back, with a comment each time. That run is held.
function Test-HandBack($end, [string] $kind, [long] $resetsAt, [long] $fullUntil, [long] $now, [double] $hours) {
    if ($kind -ne 'ticket' -or $hours -le 0 -or $end.LoggedOut -or $end.Stopped -or $end.ModelOut -or -not ($end.Limited -or $end.AtLimit)) {
        return $false
    }
    $far = $now + [long]($hours * 3600)
    return $fullUntil -gt $far -and ($end.AtLimit -or $resetsAt -gt $far)
}

# The window that the plan's refusal says is used up, where the account's reading does not show it: the refusal names
# a reset ($resetsAt, 0 for none) more than a minute after the reading's full windows end ($fullUntil). It is the
# shortest of the account's windows ($seconds: each one's length by its name, shortest first) that is as long as the
# wait: a shorter one would reset sooner. '' when the reading shows the limit, and with no window that long.
# The minute: a refusal's words and a report name the same reset some seconds apart.
function Get-HandBackWindow($seconds, [long] $resetsAt, [long] $fullUntil, [long] $now) {
    if ($resetsAt -le $now -or $fullUntil + 60 -ge $resetsAt) {
        return ''
    }
    return [string](@($seconds.Keys) | Where-Object { [long]$seconds[$_] -ge $resetsAt - $now } | Select-Object -First 1)
}

# Puts what the checkout $dir holds of a ticket's run on the ticket's branch $branch on GitHub: every change that is
# not committed, as one commit with $message, and every commit that is not pushed. Returns the commit that GitHub's
# branch then holds, '' when the ticket has no work (no branch on GitHub and nothing to push). Throws when the work is
# not safe on GitHub, and the caller then keeps the run: changes on another branch than the ticket's, a commit that a
# hook of the repo refuses, a push that GitHub refuses. Never a forced push.
# shortcut: `git add -A` takes every file that .gitignore does not leave out, also one the run would not have
# committed; take the run's own list of files if a stray one is ever pushed.
function Save-TicketWork([string] $dir, [string] $branch, [string] $message) {
    $changes = @(& git -C $dir status --porcelain)
    if ($LASTEXITCODE -ne 0) {
        throw "git status failed in $dir"
    }
    $head = "$(& git -C $dir branch --show-current)"
    if ($head -ne $branch) {
        if ($changes) {
            throw "$dir holds changes on '$head', not on $branch"
        }
        return ''
    }
    if ($changes) {
        & git -C $dir add -A | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "git add failed in $dir"
        }
        & git -C $dir commit -q -m $message | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "git commit failed in $dir"
        }
    }
    $commit = "$(& git -C $dir rev-parse HEAD)"
    if ([int]"$(& git -C $dir rev-list --count HEAD --not --remotes)" -gt 0) {
        & git -C $dir push -q origin "${branch}:refs/heads/$branch" | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "GitHub refused the push of $branch"
        }
    }
    $pushed = "$(& git -C $dir rev-parse -q --verify "refs/remotes/origin/$branch")"
    if (-not $pushed) {
        return ''
    }
    if ($pushed -ne $commit) {
        throw "GitHub's $branch is not the copy's: $pushed, not $commit"
    }
    return $commit
}
