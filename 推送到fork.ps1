<#
  【备用通道】平时请直接用 git push（仓库已与上游共享历史，跟踪已配好，实测 2-3 秒）。
  本脚本只在 git push 被网络 reset 卡死时兜底用。

  把本地已提交（git add + git commit）的状态推送到自己的 fork 分支，不依赖 git 协议上传对象。

  当初为什么写它：本机到 github.com 的 443 常被 reset，推送需要上传约 64MB 的对象
  （本地是 zip 快照建库，与上游没有共同历史），实测推不动。这里改用 GitHub API：
  只把与远端分支不同的文件做成一个 commit 提交上去，通常几十 KB。
  现在仓库历史已经接到上游（浅拉 + --filter=blob:none），git push 只需几十 KB，正常可用。

  fork : https://github.com/zarek-zhao/Strata
  分支 : custom/portable-build（基于上游 715c2c3，即 0.2.40 那份源码）

  用法：
    pwsh -File 推送到fork.ps1 -Message "改了什么"
    pwsh -File 推送到fork.ps1 -Message "改了什么" -DryRun
#>
param(
  [Parameter(Mandatory=$true)][string]$Message,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$R  = 'zarek-zhao/Strata'
$BR = 'custom/portable-build'
Set-Location -LiteralPath $PSScriptRoot

function Get-RawBlobSha([string]$relPath) {
  $bytes = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $relPath))
  $prefix = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)`0")
  $sha1 = [Security.Cryptography.SHA1]::Create()
  $null = $sha1.TransformBlock($prefix, 0, $prefix.Length, $null, 0)
  $null = $sha1.TransformFinalBlock($bytes, 0, $bytes.Length)
  ([BitConverter]::ToString($sha1.Hash) -replace '-','').ToLowerInvariant()
}

Write-Host "读取远端分支 $BR ..."
$headSha = (gh api "repos/$R/git/ref/heads/$BR" --jq '.object.sha' 2>&1 | Select-Object -First 1)
if ($headSha -notmatch '^[0-9a-f]{40}$') { throw "取不到远端分支：$headSha" }
$treeSha = (gh api "repos/$R/git/commits/$headSha" --jq '.tree.sha' 2>&1 | Select-Object -First 1)

$remote = @{}
$lines = gh api "repos/$R/git/trees/$treeSha" -X GET -f recursive=1 --jq '.tree[] | select(.type=="blob") | .path + "|" + .sha' 2>&1
foreach ($l in $lines) {
  if ($l -match '^(.+)\|([0-9a-f]{40})$') { $remote[$Matches[1]] = $Matches[2] }
}
Write-Host "远端文件数：$($remote.Count)"

# 本地索引：mode sha stage<TAB>path
$raw = git ls-files -s -z
$records = $raw -split "`0" | Where-Object { $_ }
# 注意两种 blob 约定：上游是 git 存的（经 .gitattributes 换行归一，* .cmd/*.bat/*.ps1 为 eol=crlf），
# 而本脚本用 API 直传的是磁盘原始字节。只要远端 blob 等于「归一后的 sha」或「原始字节 sha」之一，就算没变，
# 否则会把所有 .bat/.ps1 反复当成改动。
$changed = @(); $deleted = @(); $seen = @{}
foreach ($rec in $records) {
  if ($rec -notmatch '^(\d{6}) ([0-9a-f]{40}) \d\t(.+)$') { continue }
  $mode = $Matches[1]; $indexSha = $Matches[2]; $path = $Matches[3]
  $seen[$path] = $true
  $rawSha = Get-RawBlobSha $path
  if ($remote[$path] -eq $indexSha -or $remote[$path] -eq $rawSha) { continue }
  $changed += [pscustomobject]@{ path=$path; mode=$mode; sha=$rawSha }
}
# 删除只认「磁盘上真的没有了」：本地仓库是 zip 快照建的，.gitignore 里的文件（日志、构建产物）本就
# 没进索引，不能因此把上游的同名文件删掉。
foreach ($p in $remote.Keys) {
  if ($seen.ContainsKey($p)) { continue }
  if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $p))) { $deleted += $p }
}

if ($changed.Count -eq 0 -and $deleted.Count -eq 0) { Write-Host "没有变化，远端已是最新。"; exit 0 }
Write-Host "改动 $($changed.Count) 个，删除 $($deleted.Count) 个："
$changed | ForEach-Object { Write-Host ("  M " + $_.path) }
$deleted | ForEach-Object { Write-Host ("  D " + $_) }
if ($DryRun) { exit 0 }

$entries = @()
foreach ($c in $changed) {
  $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $c.path)))
  $body = @{ content = $b64; encoding = 'base64' } | ConvertTo-Json -Compress
  $pf = Join-Path $env:TEMP 'strata-blob.json'
  [IO.File]::WriteAllText($pf, $body, (New-Object Text.UTF8Encoding($false)))
  $blob = (gh api --method POST "repos/$R/git/blobs" --input $pf --jq '.sha' 2>&1 | Select-Object -First 1)
  if ($blob -notmatch '^[0-9a-f]{40}$') { throw "创建 blob 失败：$($c.path) -> $blob" }
  $entries += [pscustomobject]@{ path = $c.path; mode = $c.mode; type = 'blob'; sha = $blob }
}
foreach ($d in $deleted) {
  $entries += [pscustomobject]@{ path = $d; mode = '100644'; type = 'blob'; sha = $null }
}

$treeBody = @{ base_tree = $treeSha; tree = $entries } | ConvertTo-Json -Depth 5 -Compress
$pf = Join-Path $env:TEMP 'strata-tree.json'
[IO.File]::WriteAllText($pf, $treeBody, (New-Object Text.UTF8Encoding($false)))
$newTree = (gh api --method POST "repos/$R/git/trees" --input $pf --jq '.sha' 2>&1 | Select-Object -First 1)
if ($newTree -notmatch '^[0-9a-f]{40}$') { throw "创建 tree 失败：$newTree" }

$commitBody = @{ message = $Message; tree = $newTree; parents = @($headSha) } | ConvertTo-Json -Depth 5 -Compress
$pf = Join-Path $env:TEMP 'strata-commit.json'
[IO.File]::WriteAllText($pf, $commitBody, (New-Object Text.UTF8Encoding($false)))
$newCommit = (gh api --method POST "repos/$R/git/commits" --input $pf --jq '.sha' 2>&1 | Select-Object -First 1)
if ($newCommit -notmatch '^[0-9a-f]{40}$') { throw "创建 commit 失败：$newCommit" }

$refBody = @{ sha = $newCommit; force = $false } | ConvertTo-Json -Compress
$pf = Join-Path $env:TEMP 'strata-ref.json'
[IO.File]::WriteAllText($pf, $refBody, (New-Object Text.UTF8Encoding($false)))
$null = gh api --method PATCH "repos/$R/git/refs/heads/$BR" --input $pf 2>&1

Write-Host ""
Write-Host "已推送：https://github.com/$R/tree/$BR"
Write-Host "提交：$($newCommit.Substring(0,7))  $Message"
