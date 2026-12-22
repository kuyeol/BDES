param(
  [string]$JsonFile = "curriculum.json",
  [string]$DataDir = "data",
  [switch]$Force
)

$ErrorActionPreference = "Stop"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$BaseDir = (Get-Location).Path

$JsonPath = Join-Path $BaseDir $JsonFile
if (-not (Test-Path $JsonPath)) {
  Write-Error "JSON 파일을 찾을 수 없습니다: $JsonPath"
  exit 1
}

$data = Get-Content -Path $JsonPath -Raw -Encoding UTF8 | ConvertFrom-Json

$emptyTemplate = @'
{
  "domains": [
    {
      "title": "1. 대영역 제목",
      "children": [
        {
          "title": "가. 중영역 제목",
          "children": [
            "1. 소영역 제목"
          ]
        }
      ]
    }
  ],
  "sections": [
    {
      "title": "시험 문제 예시",
      "items": [
        {
          "number": 1,
          "domain": 1,
          "question": "문제 내용을 입력하세요.",
          "choices": [
            "① 보기 1",
            "② 보기 2",
            "③ 보기 3",
            "④ 보기 4"
          ],
          "answer": "①",
          "explanation": ""
        }
      ]
    }
  ]
}
'@

$created = 0
$skipped = 0

foreach ($st in $data.stages) {
  $dirPath = Join-Path $BaseDir "$DataDir/$($st.id)"
  if (-not (Test-Path $dirPath)) {
    New-Item -ItemType Directory -Path $dirPath -Force | Out-Null
  }

  foreach ($p in $st.periods) {
    foreach ($sub in $p.subjects) {
      if ($null -ne $sub.PSObject.Properties["href"]) { continue }

      $filePath = Join-Path $dirPath "$($sub.slug).json"
      if ((Test-Path $filePath) -and -not $Force) {
        $skipped++
        continue
      }

      [System.IO.File]::WriteAllText($filePath, $emptyTemplate, $Utf8NoBom)
      $created++
    }
  }
}

Write-Host "JSON 생성 완료: 신규 ${created}개, 기존 유지 ${skipped}개"