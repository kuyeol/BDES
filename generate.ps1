param(
  [string]$JsonFile = "curriculum.json",
  [string]$DataDir = "data",
  [switch]$Force
)

$ErrorActionPreference = "Stop"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$BaseDir = (Get-Location).Path

function Write-Utf8File {
  param([string]$RelativePath, [string]$Content)
  $fullPath = Join-Path $BaseDir $RelativePath
  $dir = Split-Path -Parent $fullPath
  if ($dir -and -not (Test-Path $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
  [System.IO.File]::WriteAllText($fullPath, $Content, $Utf8NoBom)
}

function Has-Prop {
  param($Obj, [string]$Name)
  return ($null -ne $Obj) -and ($null -ne $Obj.PSObject.Properties[$Name])
}

function Read-JsonFile {
  param([string]$FullPath)
  return Get-Content -Path $FullPath -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Is-SubjectReady {
  param([string]$StageId, $Sub)
  if ((Has-Prop $Sub "ready") -and ($Sub.ready -eq $true)) { return $true }
  return (Test-Path (Join-Path $BaseDir "$DataDir/$StageId/$($Sub.slug).json"))
}

$JsonPath = Join-Path $BaseDir $JsonFile
if (-not (Test-Path $JsonPath)) {
  Write-Error "JSON 파일을 찾을 수 없습니다: $JsonPath"
  exit 1
}

$data = Read-JsonFile $JsonPath
$siteTitle = $data.siteTitle
$major = $data.major
$footer = $data.footer

$katexBlock = @'
  <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css" />
  <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>
  <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js"
    onload="renderMathInElement(document.body,{delimiters:[{left:'$$',right:'$$',display:true},{left:'$',right:'$',display:false}],throwOnError:false});"></script>
'@

# ---------- 상단 네비바 ----------
function Render-Nav {
  param([string]$Prefix, [string]$ActiveId)
  $lines = New-Object System.Collections.Generic.List[string]
  $homeCls = if ($ActiveId -eq "home") { ' class="active"' } else { "" }
  $schedCls = if ($ActiveId -eq "schedule") { ' class="active"' } else { "" }
  $lines.Add("      <a href=`"${Prefix}index.html`"$homeCls>홈</a>")
  $lines.Add("      <a href=`"${Prefix}schedule.html`"$schedCls>시험 일정</a>")
  foreach ($st in $data.stages) {
    $cls = if ($st.id -eq $ActiveId) { ' class="active"' } else { "" }
    $lines.Add("      <a href=`"${Prefix}$($st.id)/index.html`"$cls>$($st.title)</a>")
  }
  return ($lines -join "`n")
}

# ---------- 과정별 사이드바 (과목 클릭 시 대영역/섹션 펼침) ----------
function Render-Sidebar {
  param($Stage, [string]$ActiveSlug)
  $lines = New-Object System.Collections.Generic.List[string]
  $lines.Add("    <strong class=`"side-title`">$($Stage.title)</strong>")
  $idxCls = if ($ActiveSlug -eq "__index__") { ' class="active"' } else { "" }
  $lines.Add("    <a href=`"index.html`"$idxCls>과정 개요</a>")

  foreach ($p in $Stage.periods) {
    $isBreak = (Has-Prop $p "isBreak") -and ($p.isBreak -eq $true)
    if ($isBreak -or $p.subjects.Count -eq 0) { continue }
    $lines.Add("    <p class=`"side-group`">$($p.label)</p>")

    foreach ($sub in $p.subjects) {
      $href = if (Has-Prop $sub "href") { $sub.href } else { "$($sub.slug).html" }
      $ready = Is-SubjectReady $Stage.id $sub
      $isActive = ($sub.slug -eq $ActiveSlug)

      $subJsonPath = Join-Path $BaseDir "$DataDir/$($Stage.id)/$($sub.slug).json"
      $subData = $null
      $hasSubNav = $false
      if ((Test-Path $subJsonPath) -and -not (Has-Prop $sub "href")) {
        $subData = Read-JsonFile $subJsonPath
        $hasDomains = (Has-Prop $subData "domains") -and $subData.domains.Count -gt 0
        $hasSections = (Has-Prop $subData "sections") -and $subData.sections.Count -gt 0
        $hasSubNav = $hasDomains -or $hasSections
      }

      if ($hasSubNav) {
        $detCls = if ($isActive) { ' class="side-sub active" open' } else { ' class="side-sub"' }
        $lines.Add("    <details$detCls>")
        $lines.Add("      <summary>$($sub.name)</summary>")
        $lines.Add("      <a href=`"$href`">평가 범위</a>")
        if ((Has-Prop $subData "domains") -and $subData.domains.Count -gt 0) {
          $di = 0
          foreach ($d in $subData.domains) {
            $di++
            $dtitle = if ($d -is [string]) { $d } else { $d.title }
            $lines.Add("      <a href=`"$href#domain-$di`">$dtitle</a>")
          }
        }
        if ((Has-Prop $subData "sections") -and $subData.sections.Count -gt 0) {
          $si = 0
          foreach ($sec in $subData.sections) {
            $si++
            if ((Has-Prop $sec "title") -and $sec.title) {
              $lines.Add("      <a href=`"$href#sec-$si`">$($sec.title)</a>")
            }
          }
        }
        $lines.Add("    </details>")
      } else {
        $classes = New-Object System.Collections.Generic.List[string]
        if ($isActive) { $classes.Add("active") }
        if (-not $ready) { $classes.Add("todo") }
        $clsAttr = if ($classes.Count -gt 0) { " class=`"$($classes -join ' ')`"" } else { "" }
        $lines.Add("    <a href=`"$href`"$clsAttr>$($sub.name)</a>")
      }
    }
  }

  $lines.Add("    <a class=`"side-schedule`" href=`"../schedule.html#$($Stage.id)`">이 과정 시험 일정 →</a>")
  return ($lines -join "`n")
}

function Render-ScheduleLinks {
  param([string]$StageId, $Period)
  $items = foreach ($sub in $Period.subjects) {
    $href = if (Has-Prop $sub "href") {
      ($sub.href -replace '^\.\./', '')
    } else {
      "$StageId/$($sub.slug).html"
    }
    $ready = Is-SubjectReady $StageId $sub
    $underlined = (Has-Prop $sub "underlined") -and ($sub.underlined -eq $true)
    $label = if ($underlined) { "<u>$($sub.name)</u>" } else { "$($sub.name)" }
    $cls = if ($ready) { "" } else { ' class="todo"' }
    "<a href=`"$href`"$cls>$label</a>"
  }
  return ($items -join " ")
}

# ---------- 재귀 영역 트리 (대영역에 id="domain-N") ----------
function Render-TreeNodes {
  param($Nodes, [int]$Depth = 0)
  $indent = "  " * ($Depth + 3)
  $lines = New-Object System.Collections.Generic.List[string]
  $di = 0
  foreach ($node in $Nodes) {
    $di++
    $idAttr = if ($Depth -eq 0) { " id=`"domain-$di`"" } else { "" }
    if ($node -is [string]) {
      $lines.Add("$indent<li$idAttr>$node</li>")
    } else {
      $titleHtml = if ($Depth -eq 0) { "<strong>$($node.title)</strong>" } else { "$($node.title)" }
      if ((Has-Prop $node "children") -and $node.children.Count -gt 0) {
        $lines.Add("$indent<li$idAttr>$titleHtml")
        $lines.Add("$indent  <ul>")
        $lines.Add((Render-TreeNodes -Nodes $node.children -Depth ($Depth + 1)))
        $lines.Add("$indent  </ul>")
        $lines.Add("$indent</li>")
      } else {
        $lines.Add("$indent<li$idAttr>$titleHtml</li>")
      }
    }
  }
  return ($lines -join "`n")
}

# ---------- 지문 / 체크형 문제 / 결과 보기 ----------
function Render-Sections {
  param($Sections)
  $out = New-Object System.Collections.Generic.List[string]
  $secIndex = 0
  $qIndex = 0
  $gradableCount = 0

  foreach ($sec in $Sections) {
    $secIndex++
    if ((Has-Prop $sec "title") -and $sec.title) {
      $out.Add("    <h3 id=`"sec-$secIndex`">$($sec.title)</h3>")
    }
    foreach ($item in $sec.items) {
      $type = if (Has-Prop $item "type") { $item.type } else { "question" }

      if ($type -eq "passage") {
        if ((Has-Prop $item "label") -and $item.label) {
          $out.Add("    <p class=`"group-label`">$($item.label)</p>")
        }
        if ((Has-Prop $item "blocks") -and $item.blocks.Count -gt 0) {
          foreach ($blk in $item.blocks) {
            $out.Add("    <div class=`"passage`">")
            if ((Has-Prop $blk "title") -and $blk.title) {
              $out.Add("      <p><strong>$($blk.title)</strong></p>")
            }
            if ((Has-Prop $blk "text") -and $blk.text) {
              $out.Add("      <p>$($blk.text)</p>")
            }
            if ((Has-Prop $blk "cite") -and $blk.cite) {
              $out.Add("      <p class=`"cite`">$($blk.cite)</p>")
            }
            $out.Add("    </div>")
          }
        }
      } else {
        $qIndex++
        $num = if (Has-Prop $item "number") { "$($item.number). " } else { "" }
        $hasAnswer = (Has-Prop $item "answer") -and $item.answer
        $ansAttr = if ($hasAnswer) {
          $gradableCount++
          " data-answer=`"$($item.answer.Trim())`""
        } else { "" }

        $out.Add("    <article class=`"question`"$ansAttr>")
        $out.Add("      <p>$num$($item.question)<span class=`"q-feedback`"></span></p>")
        if ((Has-Prop $item "math") -and $item.math) {
          $out.Add("      <div class=`"math-block`">$($item.math)</div>")
        }
        if ((Has-Prop $item "box") -and $item.box) {
          $out.Add("      <div class=`"q-box`">$($item.box)</div>")
        }
        if ((Has-Prop $item "choices") -and $item.choices.Count -gt 0) {
          $cCls = if ((Has-Prop $item "inline") -and ($item.inline -eq $true)) { ' class="choices inline"' } else { ' class="choices"' }
          $out.Add("      <ol$cCls>")
          $ci = 0
          foreach ($ch in $item.choices) {
            $ci++
            $val = if ($ch.Trim() -match '^([①②③④⑤])') { $matches[1] } else { "$ci" }
            $out.Add("        <li><label><input type=`"radio`" name=`"q-$qIndex`" value=`"$val`" /><span>$ch</span></label></li>")
          }
          $out.Add("      </ol>")
        }
        if ($hasAnswer) {
          $expHtml = if ((Has-Prop $item "explanation") -and $item.explanation) { " $($item.explanation)" } else { "" }
          $out.Add("      <details>")
          $out.Add("        <summary>정답 보기</summary>")
          $out.Add("        <strong>[정답] $($item.answer)</strong>$expHtml")
          $out.Add("      </details>")
        }
        $out.Add("    </article>")
      }
    }
  }

  if ($gradableCount -gt 0) {
    $out.Add('    <div class="quiz-bar">')
    $out.Add('      <button id="gradeQuizBtn" class="primary" type="button">결과 보기</button>')
    $out.Add('      <button id="resetQuizBtn" type="button">다시 풀기</button>')
    $out.Add('      <span id="quizResult" aria-live="polite"></span>')
    $out.Add('    </div>')
  }

  return ($out -join "`n")
}

# ---------- 1. 루트 index.html ----------
$stageItems = ($data.stages | ForEach-Object {
  "      <li><a href=`"$($_.id)/index.html`"><span class=`"step`">$($_.step)</span><strong>$($_.title)</strong><span class=`"desc`">$($_.shortDesc)</span></a></li>"
}) -join "`n"

$rootHtml = @"
<!DOCTYPE html>
<html lang="ko">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>$siteTitle - $major</title>
  <link rel="stylesheet" href="assets/style.css" />
</head>
<body>
  <header>
    <a class="site-title" href="index.html">$siteTitle <small>$major</small></a>
    <button id="themeBtn" type="button">다크</button>
    <nav aria-label="과정 선택">
$(Render-Nav "" "home")
    </nav>
  </header>

  <main>
    <h2>$siteTitle ($major 전공)</h2>
    <p class="muted">상단 네비게이션에서 시험 일정 또는 과정별 학습 페이지로 이동하세요.</p>
    <ul class="stage-list">
$stageItems
      <li><a href="schedule.html"><span class="step">일정</span><strong>전체 시험 일정</strong><span class="desc">연간 일정, 입실시간, 합격기준, 교시별 과목표</span></a></li>
    </ul>
  </main>

  <footer>$footer</footer>
  <script src="assets/app.js"></script>
</body>
</html>
"@
Write-Utf8File "index.html" $rootHtml

# ---------- 2. schedule.html ----------
$annualRows = New-Object System.Collections.Generic.List[string]
foreach ($st in $data.stages) {
  if (-not (Has-Prop $st "schedule")) { continue }
  $sc = $st.schedule
  $scLabel = if (Has-Prop $sc "label") { $sc.label } else { $st.title }
  $annualRows.Add(@"
          <tr>
            <td><strong>$($st.step)</strong></td>
            <td><a href="#$($st.id)">$scLabel</a></td>
            <td class="dates">
              • <strong>온라인 원서접수</strong> : $($sc.apply)<br>
              • <strong>수험표 출력</strong> : $($sc.ticket)<br>
              • <strong>시험일</strong> : $($sc.examDate)<br>
              • <strong>합격자 발표</strong> : $($sc.result)
            </td>
          </tr>
"@)
}

$annualHtml = ""
if ($annualRows.Count -gt 0) {
  $yearTitle = if (Has-Prop $data "scheduleYear") { $data.scheduleYear } else { "연간 시험일정" }
  $annualHtml = @"
    <section class="schedule-block" id="annual-schedule">
      <h3>$yearTitle</h3>
      <table class="annual-schedule">
        <thead><tr><th>과정</th><th>시험명</th><th>일정</th></tr></thead>
        <tbody>
$($annualRows -join "`n")
        </tbody>
      </table>
    </section>
"@
}

$scheduleSections = New-Object System.Collections.Generic.List[string]
foreach ($st in $data.stages) {
  $sid = $st.id
  $stitle = $st.title
  $layout = if (Has-Prop $st "layout") { $st.layout } else { "rows" }
  $passHtml = ($st.passCriteria -join "<br />")
  $heading = if ($sid -eq "01-general") { $stitle } else { "$stitle — $major" }

  $tableLines = New-Object System.Collections.Generic.List[string]
  if ($layout -eq "rows") {
    $tableLines.Add('        <thead><tr><th>교시</th><th>시간</th><th>시험과목명</th></tr></thead>')
    $tableLines.Add('        <tbody>')
    foreach ($p in $st.periods) {
      $isBreak = (Has-Prop $p "isBreak") -and ($p.isBreak -eq $true)
      if ($isBreak) {
        $tableLines.Add("          <tr><td>$($p.label)</td><td>$($p.time)<br>($($p.duration))</td><td></td></tr>")
      } else {
        $noteHtml = if ((Has-Prop $p "note") -and $p.note) { "<small class=`"note`">$($p.note)</small>" } else { "" }
        $linksHtml = Render-ScheduleLinks $sid $p
        $tableLines.Add("          <tr><td>$($p.label)</td><td>$($p.time)<br>($($p.duration))</td><td class=`"left`">$noteHtml$linksHtml</td></tr>")
      }
    }
    $tableLines.Add('        </tbody>')
  } else {
    $ths = ($st.periods | ForEach-Object { "<th>$($_.label)<br><small>$($_.time) ($($_.duration))</small></th>" }) -join ""
    $tableLines.Add("        <thead><tr>$ths</tr></thead>")
    $tableLines.Add('        <tbody><tr>')
    foreach ($p in $st.periods) {
      $isBreak = (Has-Prop $p "isBreak") -and ($p.isBreak -eq $true)
      if ($isBreak) {
        $tableLines.Add("          <td></td>")
      } else {
        $noteHtml = if ((Has-Prop $p "note") -and $p.note) { "<small class=`"note`">$($p.note)</small>" } else { "" }
        $linksHtml = Render-ScheduleLinks $sid $p
        $tableLines.Add("          <td>$noteHtml$linksHtml</td>")
      }
    }
    $tableLines.Add('        </tr></tbody>')
  }

  $footnoteHtml = if ((Has-Prop $st "footnote") -and $st.footnote) {
    "`n      <p class=`"footnote`">$($st.footnote)</p>"
  } else { "" }

  $scheduleSections.Add(@"
    <section class="schedule-block" id="$sid">
      <h3>$heading</h3>
      <ul class="info-list">
        <li><strong>입실시간</strong>: $($st.admission)</li>
        <li><strong>합격기준</strong>: $passHtml</li>
      </ul>
      <table>
$($tableLines -join "`n")
      </table>$footnoteHtml
    </section>
"@)
}

$scheduleHtml = @"
<!DOCTYPE html>
<html lang="ko">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>시험 일정 - $siteTitle</title>
  <link rel="stylesheet" href="assets/style.css" />
</head>
<body>
  <header>
    <a class="site-title" href="index.html">$siteTitle <small>$major</small></a>
    <button id="themeBtn" type="button">다크</button>
    <nav aria-label="과정 선택">
$(Render-Nav "" "schedule")
    </nav>
  </header>

  <main>
    <p class="breadcrumb"><a href="index.html">홈</a> &gt; 시험 일정</p>
    <h2>과정별 시험 일정 ($major)</h2>
$annualHtml
$($scheduleSections -join "`n")
  </main>

  <footer>$footer</footer>
  <script src="assets/app.js"></script>
</body>
</html>
"@
Write-Utf8File "schedule.html" $scheduleHtml

# ---------- 3. 과정별 index.html 및 과목 *.html ----------
$fromJsonCount = 0
$skeletonCount = 0
$skippedCount = 0

foreach ($st in $data.stages) {
  $sid = $st.id
  $stitle = $st.title
  $heading = if ($sid -eq "01-general") { $stitle } else { "$stitle — $major" }

  # 과정 index.html
  $stageIndexPath = "$sid/index.html"
  $stageFullPath = Join-Path $BaseDir $stageIndexPath
  if (-not (Test-Path $stageFullPath) -or $Force) {
    $subjListLines = New-Object System.Collections.Generic.List[string]
    foreach ($p in $st.periods) {
      $isBreak = (Has-Prop $p "isBreak") -and ($p.isBreak -eq $true)
      if ($isBreak -or $p.subjects.Count -eq 0) { continue }
      foreach ($sub in $p.subjects) {
        $href = if (Has-Prop $sub "href") { $sub.href } else { "$($sub.slug).html" }
        $ready = Is-SubjectReady $sid $sub
        $cls = if ($ready) { "" } else { ' class="todo"' }
        $subjListLines.Add("      <li><strong>$($p.label)</strong> · <a href=`"$href`"$cls>$($sub.name)</a></li>")
      }
    }

    $stageHtml = @"
<!DOCTYPE html>
<html lang="ko">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>$stitle - $siteTitle</title>
  <link rel="stylesheet" href="../assets/style.css" />
</head>
<body class="with-sidebar">
  <header>
    <a class="site-title" href="../index.html">$siteTitle <small>$major</small></a>
    <button id="themeBtn" type="button">다크</button>
    <nav aria-label="과정 선택">
$(Render-Nav "../" $sid)
    </nav>
  </header>

  <aside aria-label="$stitle 과목 목록">
$(Render-Sidebar $st "__index__")
  </aside>

  <main>
    <p class="breadcrumb"><a href="../index.html">홈</a> &gt; $stitle</p>
    <h2>$heading</h2>
    <p class="muted">왼쪽 사이드바에서 과목을 클릭하면 대영역과 섹션이 펼쳐집니다.</p>

    <h3>선택 과목</h3>
    <ul class="subject-index">
$($subjListLines -join "`n")
    </ul>

    <h3>과정별 학습 메모</h3>
    <p class="muted">작성 예정</p>
  </main>

  <footer>$footer</footer>
  <script src="../assets/app.js"></script>
</body>
</html>
"@
    Write-Utf8File $stageIndexPath $stageHtml
  }

  # 과목별 *.html
  foreach ($p in $st.periods) {
    foreach ($sub in $p.subjects) {
      if (Has-Prop $sub "href") { continue }

      $relPath = "$sid/$($sub.slug).html"
      $fullPath = Join-Path $BaseDir $relPath
      $subjectJsonPath = Join-Path $BaseDir "$DataDir/$sid/$($sub.slug).json"
      $hasJson = Test-Path $subjectJsonPath

      if (-not $hasJson -and (Test-Path $fullPath) -and -not $Force) {
        $skippedCount++
        continue
      }

      if ($hasJson) {
        $subData = Read-JsonFile $subjectJsonPath

        $domainHtml = if ((Has-Prop $subData "domains") -and $subData.domains.Count -gt 0) {
          "    <h3>영역 구조</h3>`n    <ul class=`"tree`">`n$(Render-TreeNodes -Nodes $subData.domains -Depth 0)`n    </ul>"
        } else {
          "    <h3>영역 구조</h3>`n    <p class=`"muted`">작성 예정</p>"
        }

        $sectionsHtml = if ((Has-Prop $subData "sections") -and $subData.sections.Count -gt 0) {
          Render-Sections -Sections $subData.sections
        } else {
          "    <h3>시험 문제 예시</h3>`n    <p class=`"muted`">작성 예정</p>"
        }
        $fromJsonCount++
      } else {
        $domainHtml = @"
    <h3>영역 구조</h3>
    <p class="muted">작성 예정</p>
"@
        $sectionsHtml = @"
    <h3>시험 문제 예시</h3>
    <p class="muted">작성 예정</p>
"@
        $skeletonCount++
      }

      $useMath = (Has-Prop $sub "math") -and ($sub.math -eq $true)
      $extraHead = if ($useMath) { "`n$katexBlock" } else { "" }

      $subjectHtml = @"
<!DOCTYPE html>
<html lang="ko">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>$($sub.name) - $stitle</title>
  <link rel="stylesheet" href="../assets/style.css" />$extraHead
</head>
<body class="with-sidebar">
  <header>
    <a class="site-title" href="../index.html">$siteTitle <small>$major</small></a>
    <button id="toggleAnswersBtn" type="button">정답 펼치기</button>
    <button id="themeBtn" type="button">다크</button>
    <nav aria-label="과정 선택">
$(Render-Nav "../" $sid)
    </nav>
  </header>

  <aside aria-label="$stitle 과목 목록">
$(Render-Sidebar $st $sub.slug)
  </aside>

  <main>
    <p class="breadcrumb"><a href="../index.html">홈</a> &gt; <a href="index.html">$stitle</a> &gt; $($sub.name)</p>
    <h2>$($sub.name)</h2>

$domainHtml

$sectionsHtml
  </main>

  <footer>$footer</footer>
  <script src="../assets/app.js"></script>
</body>
</html>
"@
      Write-Utf8File $relPath $subjectHtml
    }
  }
}

Write-Host "생성 완료: JSON 반영 ${fromJsonCount}개, 스켈레톤 ${skeletonCount}개, 기존 유지 ${skippedCount}개"