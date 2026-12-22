# ---------------------------------------------------------
# [Agent Platform] Auto Deploy & PR Script
# ---------------------------------------------------------

# 1. Get current date
$now = Get-Date -Format "yyyy.MM.dd(HH:mm)"
$path = (Split-Path -Leaf (Split-Path (Get-Location))) + ">" + (Split-Path -Leaf (Get-Location))
$repo = "https://github.com/kuyeol/agent-platform"
$branch = "z13"

gh repo set-default  


Write-Host $now -ForegroundColor Yellow
Write-Host $repo -ForegroundColor Yellow
Write-Host $branch -ForegroundColor Yellow

# 2. Stage changes (to get status)
git add .

# 3. Get changed file list
$changedFiles = (git status -s . | Out-String).Trim()

# Exit if no changes
if ( [string]::IsNullOrWhiteSpace($changedFiles))
{
  Write-Host "No Changes to Commit.'n' [ EXIT ]" -ForegroundColor Red
  exit
}


# 4. Input commit message
Write-Host "------------------------------------------------" -ForegroundColor Cyan
Write-Host "Changed Files:" -ForegroundColor Gray
Write-Host $changedFiles -ForegroundColor Gray
Write-Host $committedFiles -ForegroundColor Gray
Write-Host "------------------------------------------------" -ForegroundColor Cyan

$userMsg = Read-Host "Enter Commit Message (Press Enter for 'Update files')"

if ( [string]::IsNullOrWhiteSpace($userMsg))
{
  $createPr = "n"
  Write-Host "UPATE AND NON-PR" -ForegroundColor Cyan
  $userMsg = "Update files"
}
else
{
  $createPr = Read-Host "Create PR now? (y/n)"
}

$parentName = Split-Path (Split-Path (Get-Location)) -Leaf
$currentName = Split-Path (Get-Location) -Leaf
$path = "$parentName>$currentName"

# 5. Combine message
$finalMsg = "[$path] $userMsg`n`n[Changed Files]`n$changedFiles"

# 6. Commit
Write-Host "`n[1/3] Committing..." -ForegroundColor Cyan
git commit -m "$finalMsg" | Out-Null

# 7. Pull (Rebase)
Write-Host "[2/3] Pulling (Rebase)..." -ForegroundColor Cyan
git pull --rebase

# 8. Push
Write-Host "Pushing to Remote..." -ForegroundColor Cyan
git push

$gitRoot = git rev-parse --show-toplevel
$commitHash = git rev-parse HEAD
$committedFiles = git show --name-only --format="" HEAD

$urlList = @()

foreach ($file in ($committedFiles -split '\r?\n'))
{
  if (-not [string]::IsNullOrWhiteSpace($file))
  {
    $diffOutput = git -C "$gitRoot" show HEAD --unified=0 -- "$file" | Out-String

    $pattern = '@@ \-\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@'
    $match = [regex]::Match($diffOutput, $pattern)
    $lineSuffix = ""
    if ($match.Success)
    {
      $startLine = 1
      # 변경된 줄 수 (없으면 1줄로 간주)
      $lineCount = if ($match.Groups[2].Value)
      {
        [int]$match.Groups[2].Value
      }
      else
      {
        1
      }
      $endLine = $startLine + $lineCount - 1
      $lineSuffix = "#L$startLine-L$endLine"

    }
    $url = "$repo/blob/$commitHash/$file$lineSuffix"

    #   $url = $url -replace "/tree/", "/blob/"
    $urlList += [PSCustomObject]@{
      File = $file
      URL = $url
    }
  }
}

Write-Host "`n---------- GitHub Permalinks ----------" -ForegroundColor Green
$urlList | Format-Table -AutoSize

# 9. Smart PR Logic
if ($createPr -eq 'y')
{
  Write-Host "Checking PR Status..." -ForegroundColor Cyan
  $currentBranch = git branch --show-current
  $existingPr = gh pr list --head $currentBranch --state open --json url --jq '.[0].url'
  if ( [string]::IsNullOrWhiteSpace($existingPr))
  {
    Write-Host "Creating new PR..." -ForegroundColor Green
    $bodyContent = "Automated PR. `n`n## Changed Files & Permalinks`n"
    foreach ($item in $urlList)
    {
      $bodyContent += "`n- [ ] [{0}]({1}) {2} `n" -f $item.File, $item.URL, $item.URL
    }

    gh pr create --title "### [$path] $userMsg" --body  $bodyContent
    Write-Host "PR Created!" -ForegroundColor Green
  }
  else
  {
    # PR exists
    Write-Host "PR Already Exists. Updated Automatically." -ForegroundColor Yellow
    Write-Host "PR Link: $existingPr" -ForegroundColor Gray
  }
}

Write-Host "All Done Successfully." -ForegroundColor Cyan
