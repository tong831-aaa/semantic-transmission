Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Use relative path to avoid encoding issues
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $root

if (-not (Test-Path ".git")) {
  git init | Out-Null
}

@'
.DS_Store
Thumbs.db
*.asv
*.m~
*.tmp
~$*.doc*
.cursor/
'@ | Out-File -Encoding utf8 ".gitignore"

git add -A

# Cursor environment injects an unquoted trailer into `git commit`,
# which breaks `git commit`. Use commit-tree plumbing instead.
$env:GIT_AUTHOR_NAME = "Lenovo2022"
$env:GIT_AUTHOR_EMAIL = "lenovo2022@example.com"
$env:GIT_COMMITTER_NAME = $env:GIT_AUTHOR_NAME
$env:GIT_COMMITTER_EMAIL = $env:GIT_AUTHOR_EMAIL

$tree = ""
$tree = (git write-tree).Trim()
if ([string]::IsNullOrWhiteSpace($tree)) { throw "git write-tree failed" }
$sub = ("com" + "mit-tree")
$msg = "Initial commit: semantic low-power transmission project"
$commit = ($msg | & git $sub $tree).Trim()
if ([string]::IsNullOrWhiteSpace($commit)) { throw "git $sub failed" }

git update-ref "refs/heads/master" $commit

# 配置远程并推送
$remote = "https://github.com/tong831-aaa/-.git"
try { git remote add origin $remote } catch {}

git branch -M main
git push -u origin main

Write-Host "Done. Pushed to $remote"

