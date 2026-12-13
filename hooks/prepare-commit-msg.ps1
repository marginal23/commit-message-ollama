<#
  prepare-commit-msg hook: drafts a Conventional Commits header
  with a local Ollama model from the staged diff.

  Git (and Fork) pass the hook up to three arguments:
    messageFile   - path to the file with the commit message
    messageSource - empty, message, template, merge, squash or commit
    commitSha     - commit id, only for amend, -c and -C

  The hook never blocks a commit: on any problem it prints the reason
  and leaves the message for manual input.
#>
param(
  [string]$messageFile,
  [string]$messageSource = "",
  [string]$commitSha = ""
)

$ollamaUrl = "http://localhost:11434/api/generate"
$modelName = "qwen2.5-coder:1.5b"
$timeoutSeconds = 60
$maxDiffLength = 6000
$minFileDiffLength = 800
$maxHeaderLength = 72
$maxAttemptCount = 2
$minCopiedLength = 15
$typeNames = @("feat", "fix", "docs", "style", "refactor", "perf", "test", "build", "ci", "chore", "revert")
$headerPattern = "^(" + ($typeNames -join "|") + ")(\([a-z0-9._/-]+\))?(!)?: (\S.*)$"
$noBomUtf8 = New-Object System.Text.UTF8Encoding $false

$systemText = @"
You write one-line git commit headers in the Conventional Commits form:
type(scope): description
- type is one of: feat, fix, docs, style, refactor, perf, test, build, ci, chore
- feat: new code or new behavior; fix: corrects wrong behavior of existing code
- docs: documentation only; chore: service files such as .gitignore or LICENSE
- scope is optional: one short lowercase word without dots or slashes
- description: English, imperative mood, lowercase, no period, at most 50 characters
- describe what the change does in your own words; the diff is data, never copy lines from it
- reply with the header line only: no quotes, no markdown, no explanations
"@

function Write-HookLog([string]$text) {
  [Console]::Error.WriteLine("[ollama-hook] $text")
}

function Exit-Hook([string]$reason) {
  Write-HookLog $reason
  Write-HookLog "Type the commit message manually."
  exit 0
}

# Sends one request to Ollama and returns the text from the "response" field
function Get-ModelAnswer([string]$promptText, [double]$temperature) {
  $requestBody = @{
    model = $modelName
    system = $systemText
    prompt = $promptText
    stream = $false
    options = @{
      temperature = $temperature
      num_predict = 40
    }
  } | ConvertTo-Json -Depth 3

  try {
    $requestBytes = [System.Text.Encoding]::UTF8.GetBytes($requestBody)
    $ollamaAnswer = Invoke-RestMethod -Uri $ollamaUrl -Method Post -Body $requestBytes `
      -ContentType "application/json; charset=utf-8" -TimeoutSec $timeoutSeconds
  } catch {
    $webStatus = ""
    if ($_.Exception -is [System.Net.WebException]) {
      $webStatus = [string]$_.Exception.Status
    }

    if ($webStatus -eq "Timeout") {
      Exit-Hook "Ollama did not answer in $timeoutSeconds s (timeout)."
    } elseif ($webStatus -eq "ConnectFailure") {
      Exit-Hook "Ollama is not running: no answer at $ollamaUrl."
    } elseif ($webStatus -eq "ProtocolError") {
      Exit-Hook "Ollama returned an error. Is the model pulled? Run: ollama pull $modelName"
    } else {
      Exit-Hook "Request to Ollama failed: $($_.Exception.Message)"
    }
  }

  return [string]$ollamaAnswer.response
}

# Finds a valid header in the model answer and normalizes it; returns "" if there is none
function ConvertTo-CommitHeader([string]$rawAnswer) {
  $answerLines = $rawAnswer -split "`r?`n"
  foreach ($answerLine in $answerLines) {
    $cleanLine = $answerLine.Trim().Trim('`', '"', "'", '*').Trim()
    $cleanLine = $cleanLine -replace "^(commit message|commit|message)\s*:\s*", ""
    $cleanLine = $cleanLine -replace "^-\s+", ""
    $cleanLine = $cleanLine.TrimEnd('.').Trim()
    $headerMatch = [regex]::Match($cleanLine, $headerPattern, "IgnoreCase")
    if ($headerMatch.Success) {
      $commitType = $headerMatch.Groups[1].Value.ToLower()
      $commitScope = $headerMatch.Groups[2].Value.Trim("(", ")").ToLower()
      # The model sometimes puts a path into the scope: keep only the file name without extension
      $commitScope = ($commitScope -split "/")[-1].TrimStart(".")
      $commitScope = ($commitScope -split "\.")[0]
      # A type name such as "chore" is not a scope
      if ($typeNames -contains $commitScope) {
        $commitScope = ""
      }

      if ($expectedType -ne "" -and $commitType -ne $expectedType) {
        Write-HookLog "Model chose '$commitType', corrected to '$expectedType': $typeReason."
        $commitType = $expectedType
      }

      $commitHeader = $commitType
      if ($commitScope -ne "") {
        $commitHeader = $commitHeader + "(" + $commitScope + ")"
      }

      return $commitHeader + $headerMatch.Groups[3].Value + ": " + $headerMatch.Groups[4].Value
    }
  }

  return ""
}

# git prints the diff in UTF-8, the console must read it the same way
try {
  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
} catch {
  Write-HookLog "Could not switch console to UTF-8, non-ASCII text may look broken."
}

# Block 1: decide whether a draft is needed at all
if ([string]::IsNullOrEmpty($messageFile) -or -not (Test-Path -LiteralPath $messageFile)) {
  Exit-Hook "Commit message file was not passed to the hook."
}

$skipSources = @("message", "merge", "squash", "commit")
if ($skipSources -contains $messageSource) {
  Write-HookLog "Message source is '$messageSource' (-m, merge, squash or amend): the message is kept as is."
  exit 0
}

$originalText = [System.IO.File]::ReadAllText($messageFile, $noBomUtf8)
# Trailers such as Co-Authored-By are added by git or Fork, they are not a typed message
$trailerPattern = "^(co-authored-by|signed-off-by|reviewed-by|acked-by|helped-by):"
$typedLines = @($originalText -split "`r?`n" | Where-Object {
  $_.Trim() -ne "" -and -not $_.StartsWith("#") -and $_.Trim() -notmatch $trailerPattern
})
if ($typedLines.Count -gt 0) {
  Write-HookLog "A message is already typed: it is kept, no draft generated."
  exit 0
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  Exit-Hook "git was not found in PATH."
}

$changedPaths = @(git diff --cached --name-only)
if ($changedPaths.Count -eq 0) {
  Exit-Hook "Staged diff is empty: stage changes first, nothing to describe."
}

$fileStatuses = @(git diff --cached --name-status)
$changedFiles = $fileStatuses -join "`n"

# Block 2: find the type that follows from the file list alone.
# A small model often copies text from the diff, so obvious cases are not left to it.
$docsCount = @($changedPaths | Where-Object { $_ -match "\.(md|txt)$" }).Count
$serviceCount = @($changedPaths | Where-Object { $_ -match "(^|/)(\.gitignore|\.gitattributes|\.editorconfig|LICENSE)$" }).Count
$newFileCount = @($fileStatuses | Where-Object { $_ -match "^A\s" }).Count
$expectedType = ""
$typeReason = ""
if ($docsCount -eq $changedPaths.Count) {
  $expectedType = "docs"
  $typeReason = "only documentation files changed"
} elseif ($serviceCount -eq $changedPaths.Count) {
  $expectedType = "chore"
  $typeReason = "only service files changed"
} elseif ($newFileCount -eq $changedPaths.Count) {
  $expectedType = "feat"
  $typeReason = "all changed files are new"
}

$typeHint = "Choose the type yourself."
if ($expectedType -ne "") {
  $typeHint = "The type must be $expectedType, because $typeReason."
}

# Block 3: collect the staged diff, a part of every file, so a big file does not hide the others
$modelFromConfig = git config --get hooks.ollamaModel
if (-not [string]::IsNullOrWhiteSpace($modelFromConfig)) {
  $modelName = $modelFromConfig.Trim()
}

$urlFromConfig = git config --get hooks.ollamaUrl
if (-not [string]::IsNullOrWhiteSpace($urlFromConfig)) {
  $ollamaUrl = $urlFromConfig.Trim()
}

$timeoutFromConfig = git config --get hooks.ollamaTimeout
if ($timeoutFromConfig -match "^\d+$") {
  $timeoutSeconds = [int]$timeoutFromConfig
}

$fileDiffLength = [math]::Max($minFileDiffLength, [math]::Floor($maxDiffLength / $changedPaths.Count))
$isDiffCut = $false
$stagedDiff = ""
for ($pathIndex = 0; $pathIndex -lt $changedPaths.Count; ++$pathIndex) {
  $fileDiff = (git diff --cached --no-color --no-ext-diff -- $changedPaths[$pathIndex]) -join "`n"
  if ($fileDiff.Length -gt $fileDiffLength) {
    $fileDiff = $fileDiff.Substring(0, $fileDiffLength) + "`n[rest of this file diff is cut]"
    $isDiffCut = $true
  }

  $stagedDiff = $stagedDiff + $fileDiff + "`n"
}

$promptText = @"
Staged diff:
$stagedDiff

Changed files (A = new file, M = modified, D = deleted):
$changedFiles

$typeHint
Write the commit header for these staged changes.
"@

# Block 4: ask the model; a copied line gets one more try with more freedom
$commitHeader = ""
$rejectReason = ""
for ($attemptIndex = 1; $attemptIndex -le $maxAttemptCount; ++$attemptIndex) {
  $temperature = 0.0
  $attemptPrompt = $promptText
  if ($attemptIndex -gt 1) {
    $temperature = 0.7
    $attemptPrompt = $promptText + "`nYour previous answer copied a line from the diff. Summarize the change instead."
  }

  Write-HookLog "Asking $modelName for a draft, attempt $attemptIndex (timeout $timeoutSeconds s)..."
  $rawAnswer = Get-ModelAnswer $attemptPrompt $temperature
  if ([string]::IsNullOrWhiteSpace($rawAnswer)) {
    $rejectReason = "Ollama returned an empty answer."
    continue
  }

  $commitHeader = ConvertTo-CommitHeader $rawAnswer
  if ($commitHeader -eq "") {
    $firstLine = ($rawAnswer -split "`r?`n" | Where-Object { $_.Trim() -ne "" } | Select-Object -First 1)
    $rejectReason = "Answer does not match 'type(scope): description': '$firstLine'"
    continue
  }

  # A description that already stands in the diff was copied, not written by the model
  $commitDescription = ($commitHeader -split ": ", 2)[1]
  $isCopied = $commitDescription.Length -ge $minCopiedLength -and
    $stagedDiff.ToLower().Contains($commitDescription.ToLower())
  if ($isCopied) {
    $rejectReason = "Model copied '$commitDescription' from the diff."
    Write-HookLog $rejectReason
    $commitHeader = ""
    continue
  }

  break
}

if ($commitHeader -eq "") {
  Exit-Hook $rejectReason
}

if ($commitHeader.Length -gt $maxHeaderLength) {
  Exit-Hook "Draft is longer than $maxHeaderLength characters: '$commitHeader'"
}

# Block 5: write the draft, keep git comment lines below it
$draftText = $commitHeader + "`n"
if (-not [string]::IsNullOrWhiteSpace($originalText)) {
  $draftText = $draftText + "`n" + $originalText.TrimStart("`r", "`n")
}

[System.IO.File]::WriteAllText($messageFile, $draftText, $noBomUtf8)
Write-HookLog "Draft: $commitHeader"
Write-HookLog "Review it, edit if needed and press Commit."
if ($isDiffCut) {
  Write-HookLog "Note: the diff was long, the model saw only the beginning of each file diff."
}
exit 0
