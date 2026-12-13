# Copies the prepare-commit-msg hook from hooks/ into .git/hooks.
# .git/hooks is not cloned, so run this once after every clone.
$repoRoot = Split-Path -Parent $PSScriptRoot
$gitHooksDir = Join-Path $repoRoot ".git\hooks"
$hookFiles = @("prepare-commit-msg", "prepare-commit-msg.ps1")

if (-not (Test-Path -LiteralPath $gitHooksDir)) {
  Write-Host "Folder $gitHooksDir was not found. Run the script inside a cloned repository."
  exit 1
}

for ($fileIndex = 0; $fileIndex -lt $hookFiles.Count; ++$fileIndex) {
  $sourcePath = Join-Path $PSScriptRoot $hookFiles[$fileIndex]
  Copy-Item -LiteralPath $sourcePath -Destination $gitHooksDir -Force
  Write-Host "Copied $($hookFiles[$fileIndex]) to $gitHooksDir"
}

Write-Host "Done. Stage changes in Fork and run the prepare-commit-msg hook."
