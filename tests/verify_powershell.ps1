$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$script:RepoRoot = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath ".."))
$script:BuildScript = Join-Path -Path $script:RepoRoot -ChildPath "build_release.ps1"
$script:InstallScript = Join-Path -Path $script:RepoRoot -ChildPath "install_lmstudio_translator.ps1"
$script:RealSourceAs = Join-Path -Path $script:RepoRoot -ChildPath "SubtitleTranslate - LM Studio.as"
$script:ExpectedZipEntries = @(
	"LICENSE",
	"README.ko.md",
	"README.md",
	"SubtitleTranslate - LM Studio.as",
	"install_lmstudio_translator.ps1"
)
[System.Array]::Sort($script:ExpectedZipEntries, [System.StringComparer]::Ordinal)

$script:PassCount = 0
$script:FailCount = 0
$script:SkipCount = 0
$script:Failures = New-Object System.Collections.Generic.List[string]
$script:SkipPrefix = "__TEST_SKIP__:"

function Assert-True {
	param(
		[bool]$Condition,
		[string]$Message
	)

	if (-not $Condition) {
		throw $Message
	}
}

function Assert-Equal {
	param(
		$Expected,
		$Actual,
		[string]$Message
	)

	if ($Expected -ne $Actual) {
		throw "$Message (expected: '$Expected', actual: '$Actual')"
	}
}

function Skip-Test {
	param(
		[string]$Reason
	)

	throw ($script:SkipPrefix + $Reason)
}

function Invoke-Test {
	param(
		[string]$Name,
		[scriptblock]$Action
	)

	try {
		& $Action
		$script:PassCount++
		Write-Host "[PASS] $Name"
	}
	catch {
		$msg = $_.Exception.Message
		if ($null -ne $msg -and $msg.StartsWith($script:SkipPrefix, [System.StringComparison]::Ordinal)) {
			$reason = $msg.Substring($script:SkipPrefix.Length)
			$script:SkipCount++
			Write-Host "[SKIP] $Name - $reason"
		}
		else {
			$script:FailCount++
			$script:Failures.Add("${Name}: $msg")
			Write-Host "[FAIL] $Name - $msg"
		}
	}
}

function Format-WindowsArgument {
	param(
		[string]$Arg
	)

	if ($null -eq $Arg) {
		return '""'
	}

	if ($Arg.Length -eq 0) {
		return '""'
	}

	$needsQuotes = $false
	foreach ($ch in $Arg.ToCharArray()) {
		if ($ch -eq ' ' -or $ch -eq "`t" -or $ch -eq '"') {
			$needsQuotes = $true
			break
		}
	}

	if (-not $needsQuotes) {
		return $Arg
	}

	$sb = New-Object System.Text.StringBuilder
	[void]$sb.Append('"')
	$backslashCount = 0
	for ($i = 0; $i -lt $Arg.Length; $i++) {
		$ch = $Arg[$i]
		if ($ch -eq '\') {
			$backslashCount++
		}
		elseif ($ch -eq '"') {
			if ($backslashCount -gt 0) {
				[void]$sb.Append('\', $backslashCount * 2)
				$backslashCount = 0
			}
			[void]$sb.Append('\"')
		}
		else {
			if ($backslashCount -gt 0) {
				[void]$sb.Append('\', $backslashCount)
				$backslashCount = 0
			}
			[void]$sb.Append($ch)
		}
	}
	if ($backslashCount -gt 0) {
		[void]$sb.Append('\', $backslashCount * 2)
	}
	[void]$sb.Append('"')
	return $sb.ToString()
}

function Invoke-PowerShellProcess {
	param(
		[string[]]$Arguments,
		[string]$WorkingDirectory = ""
	)

	$psExe = Join-Path -Path $PSHOME -ChildPath "powershell.exe"
	$psi = New-Object System.Diagnostics.ProcessStartInfo
	$psi.FileName = $psExe
	$quoted = New-Object System.Collections.Generic.List[string]
	foreach ($a in $Arguments) {
		$quoted.Add((Format-WindowsArgument -Arg $a))
	}
	$psi.Arguments = ($quoted.ToArray() -join " ")
	$psi.UseShellExecute = $false
	$psi.RedirectStandardOutput = $true
	$psi.RedirectStandardError = $true
	$psi.CreateNoWindow = $true
	if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory)) {
		$psi.WorkingDirectory = $WorkingDirectory
	}

	$proc = New-Object System.Diagnostics.Process
	$proc.StartInfo = $psi
	[void]$proc.Start()
	$stdoutTask = $proc.StandardOutput.ReadToEndAsync()
	$stderrTask = $proc.StandardError.ReadToEndAsync()
	$proc.WaitForExit()
	$stdout = $stdoutTask.GetAwaiter().GetResult()
	$stderr = $stderrTask.GetAwaiter().GetResult()
	$exitCode = $proc.ExitCode
	$proc.Dispose()

	return [pscustomobject]@{
		ExitCode = $exitCode
		StdOut   = $stdout
		StdErr   = $stderr
		Combined = ($stdout + "`r`n" + $stderr)
	}
}

function Invoke-ScriptFile {
	param(
		[string]$ScriptPath,
		[string[]]$ScriptArgs = @(),
		[string]$WorkingDirectory = ""
	)

	$allArgs = New-Object System.Collections.Generic.List[string]
	$allArgs.Add("-NoProfile")
	$allArgs.Add("-ExecutionPolicy")
	$allArgs.Add("Bypass")
	$allArgs.Add("-File")
	$allArgs.Add($ScriptPath)
	foreach ($a in $ScriptArgs) {
		$allArgs.Add($a)
	}

	return Invoke-PowerShellProcess -Arguments $allArgs.ToArray() -WorkingDirectory $WorkingDirectory
}

function Invoke-PowerShellCommand {
	param(
		[string]$Command,
		[string]$WorkingDirectory = ""
	)

	$allArgs = @(
		"-NoProfile",
		"-ExecutionPolicy",
		"Bypass",
		"-Command",
		$Command
	)
	return Invoke-PowerShellProcess -Arguments $allArgs -WorkingDirectory $WorkingDirectory
}

function Invoke-BestEffortCollisionPathProbe {
	param(
		[string[]]$Paths,
		[string]$PowerShellLocation = "",
		[string]$WorkingDirectory = ""
	)

	$installScriptLiteral = $script:InstallScript.Replace("'", "''")
	$lines = New-Object System.Collections.Generic.List[string]
	$lines.Add("`$ErrorActionPreference = 'Stop'")
	$lines.Add("`$tokens = `$null")
	$lines.Add("`$errors = `$null")
	$lines.Add("`$ast = [System.Management.Automation.Language.Parser]::ParseFile('$installScriptLiteral', [ref]`$tokens, [ref]`$errors)")
	$lines.Add("if (`$errors.Count -ne 0) { throw 'Install script parse errors detected during collision helper extraction' }")
	$lines.Add("`$funcs = `$ast.FindAll({ param(`$n) `$n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, `$false)")
	$lines.Add("`$wanted = @('Initialize-NativePathHelper', 'Remove-TrailingDirectorySeparators', 'Test-UnresolvableDeviceAlias', 'Get-ComparablePath', 'Get-BestEffortCollisionPath')")
	$lines.Add("foreach (`$f in `$funcs) { if (`$wanted -contains `$f.Name) { Invoke-Expression `$f.Extent.Text } }")
	if (-not [string]::IsNullOrWhiteSpace($PowerShellLocation)) {
		$locLiteral = $PowerShellLocation.Replace("'", "''")
		$lines.Add("Set-Location -LiteralPath '$locLiteral'")
		if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory)) {
			$lines.Add("`$psLoc = `$ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath")
			$lines.Add("`$netLoc = [System.IO.Directory]::GetCurrentDirectory()")
			$lines.Add("if ([System.StringComparer]::OrdinalIgnoreCase.Equals(`$psLoc, `$netLoc)) { throw 'Test setup failed: PowerShell location equals .NET current directory' }")
		}
	}
	foreach ($p in $Paths) {
		$pLiteral = $p.Replace("'", "''")
		$lines.Add("Write-Output ('CASE|' + (Get-BestEffortCollisionPath -Path '$pLiteral'))")
	}
	$cmd = $lines -join "`r`n"
	$res = Invoke-PowerShellCommand -Command $cmd -WorkingDirectory $WorkingDirectory
	if ($res.ExitCode -ne 0) {
		throw "Collision path probe failed with exit code $($res.ExitCode): $($res.Combined)"
	}
	$results = New-Object System.Collections.Generic.List[string]
	foreach ($line in ($res.StdOut -split '\r?\n')) {
		if ($line.StartsWith("CASE|", [System.StringComparison]::Ordinal)) {
			$results.Add($line.Substring(5))
		}
	}
	if ($results.Count -ne $Paths.Length) {
		throw "Expected $($Paths.Length) collision probe results, got $($results.Count). Output: $($res.Combined)"
	}
	return $results.ToArray()
}

function Invoke-UnresolvableDeviceAliasProbe {
	param(
		[string[]]$Paths
	)

	$installScriptLiteral = $script:InstallScript.Replace("'", "''")
	$lines = New-Object System.Collections.Generic.List[string]
	$lines.Add("`$ErrorActionPreference = 'Stop'")
	$lines.Add("`$tokens = `$null")
	$lines.Add("`$errors = `$null")
	$lines.Add("`$ast = [System.Management.Automation.Language.Parser]::ParseFile('$installScriptLiteral', [ref]`$tokens, [ref]`$errors)")
	$lines.Add("if (`$errors.Count -ne 0) { throw 'Install script parse errors detected during device alias helper extraction' }")
	$lines.Add("`$funcs = `$ast.FindAll({ param(`$n) `$n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, `$false)")
	$lines.Add("foreach (`$f in `$funcs) { if (`$f.Name -eq 'Test-UnresolvableDeviceAlias') { Invoke-Expression `$f.Extent.Text } }")
	foreach ($p in $Paths) {
		$pLiteral = $p.Replace("'", "''")
		$lines.Add("Write-Output ('ALIAS|' + (Test-UnresolvableDeviceAlias -Path '$pLiteral'))")
	}
	$cmd = $lines -join "`r`n"
	$res = Invoke-PowerShellCommand -Command $cmd
	if ($res.ExitCode -ne 0) {
		throw "Device alias probe failed with exit code $($res.ExitCode): $($res.Combined)"
	}
	$results = New-Object System.Collections.Generic.List[string]
	foreach ($line in ($res.StdOut -split '\r?\n')) {
		if ($line.StartsWith("ALIAS|", [System.StringComparison]::Ordinal)) {
			$results.Add($line.Substring(6))
		}
	}
	if ($results.Count -ne $Paths.Length) {
		throw "Expected $($Paths.Length) device alias probe results, got $($results.Count). Output: $($res.Combined)"
	}
	return $results.ToArray()
}

function Get-Sha256 {
	param(
		[string]$Path
	)

	return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash
}

function Assert-ZipExactEntries {
	param(
		[string]$ZipPath,
		[string]$SourceRoot = ""
	)

	if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
		$SourceRoot = $script:RepoRoot
	}

	Assert-True (Test-Path -LiteralPath $ZipPath -PathType Leaf) "Expected ZIP archive to exist: $ZipPath"
	$sha256 = [System.Security.Cryptography.SHA256]::Create()
	$archive = $null
	try {
		$archive = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
		$actualNames = [string[]]@($archive.Entries | ForEach-Object { $_.FullName })
		Assert-Equal $script:ExpectedZipEntries.Length $actualNames.Length "ZIP entry count mismatch in $ZipPath"
		[System.Array]::Sort($actualNames, [System.StringComparer]::Ordinal)
		for ($i = 0; $i -lt $script:ExpectedZipEntries.Length; $i++) {
			if ($actualNames[$i] -cne $script:ExpectedZipEntries[$i]) {
				throw "ZIP entry mismatch at index ${i}: expected '$($script:ExpectedZipEntries[$i])', found '$($actualNames[$i])'"
			}
		}

		foreach ($entry in $archive.Entries) {
			$sourceFile = Join-Path -Path $SourceRoot -ChildPath $entry.FullName
			Assert-True (Test-Path -LiteralPath $sourceFile -PathType Leaf) "Expected source file for ZIP entry not found: $sourceFile"
			$expectedHash = Get-Sha256 -Path $sourceFile
			$stream = $entry.Open()
			try {
				$entryHash = [System.BitConverter]::ToString($sha256.ComputeHash($stream)).Replace("-", "")
			}
			finally {
				$stream.Dispose()
			}
			Assert-True ([System.StringComparer]::OrdinalIgnoreCase.Equals($entryHash, $expectedHash)) "ZIP entry SHA-256 mismatch for '$($entry.FullName)' in $ZipPath (expected: '$expectedHash', actual: '$entryHash')"
		}
	}
	finally {
		if ($null -ne $archive) {
			$archive.Dispose()
		}
		$sha256.Dispose()
	}
}

function Assert-NoTempFilesInDir {
	param(
		[string]$DirectoryPath
	)

	if (-not (Test-Path -LiteralPath $DirectoryPath -PathType Container)) {
		return
	}
	$files = [System.IO.Directory]::GetFiles($DirectoryPath)
	foreach ($f in $files) {
		$name = [System.IO.Path]::GetFileName($f)
		if ($name -like "*.tmp-codex-*" -or $name -like "*.tmp-*.zip") {
			throw "Stray temporary file left behind: $f"
		}
	}
}

function Assert-StaticScriptIntegrity {
	param(
		[string]$ScriptPath
	)

	Assert-True (Test-Path -LiteralPath $ScriptPath -PathType Leaf) "Script not found: $ScriptPath"

	$tokens = $null
	$parseErrors = $null
	[void][System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$tokens, [ref]$parseErrors)
	Assert-Equal 0 $parseErrors.Count "Expected 0 parse errors for $ScriptPath"

	$bytes = [System.IO.File]::ReadAllBytes($ScriptPath)
	Assert-True ($bytes.Length -gt 0) "Script is empty: $ScriptPath"

	$hasUtf8Bom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
	Assert-True (-not $hasUtf8Bom) "Script must not have a UTF-8 BOM: $ScriptPath"

	$nonAsciiCount = 0
	$bareLfCount = 0
	$bareCrCount = 0
	for ($i = 0; $i -lt $bytes.Length; $i++) {
		$b = $bytes[$i]
		if ($b -ge 0x80) {
			$nonAsciiCount++
		}
		if ($b -eq 0x0A) {
			if ($i -eq 0 -or $bytes[$i - 1] -ne 0x0D) {
				$bareLfCount++
			}
		}
		elseif ($b -eq 0x0D) {
			if ($i -eq ($bytes.Length - 1) -or $bytes[$i + 1] -ne 0x0A) {
				$bareCrCount++
			}
		}
	}

	Assert-Equal 0 $nonAsciiCount "Script must be pure ASCII (< 0x80): $ScriptPath"
	Assert-Equal 0 $bareLfCount "Script must have 0 bare LF bytes: $ScriptPath"
	Assert-Equal 0 $bareCrCount "Script must have 0 bare CR bytes: $ScriptPath"
}

function Remove-ReparseOrDirectorySafe {
	param(
		[string]$Path
	)

	if ([string]::IsNullOrWhiteSpace($Path)) {
		return
	}

	$exists = $false
	$attrs = $null
	try {
		$attrs = [System.IO.File]::GetAttributes($Path)
		$exists = $true
	}
	catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
		$exists = $false
	}

	if (-not $exists) {
		return
	}

	$isReparse = (($attrs -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
	$isDir = (($attrs -band [System.IO.FileAttributes]::Directory) -ne 0)

	if ($isReparse) {
		if ($isDir) {
			try {
				[System.IO.Directory]::Delete($Path, $false)
			}
			catch {
				& cmd.exe /c rmdir "$Path" | Out-Null
			}
		}
		else {
			[System.IO.File]::Delete($Path)
		}
		return
	}

	if (-not $isDir) {
		$clearMask = [System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System
		if (($attrs -band $clearMask) -ne 0) {
			[System.IO.File]::SetAttributes($Path, ($attrs -band (-bnot $clearMask)))
		}
		[System.IO.File]::Delete($Path)
		return
	}

	foreach ($subDir in [System.IO.Directory]::GetDirectories($Path)) {
		Remove-ReparseOrDirectorySafe -Path $subDir
	}
	foreach ($file in [System.IO.Directory]::GetFiles($Path)) {
		Remove-ReparseOrDirectorySafe -Path $file
	}

	$clearDirMask = [System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System
	if (($attrs -band $clearDirMask) -ne 0) {
		[System.IO.File]::SetAttributes($Path, ($attrs -band (-bnot $clearDirMask)))
	}
	[System.IO.Directory]::Delete($Path, $false)
}

function Try-CreateFileSymlink {
	param(
		[string]$LinkPath,
		[string]$TargetPath
	)

	try {
		New-Item -ItemType SymbolicLink -Path $LinkPath -Target $TargetPath -ErrorAction Stop | Out-Null
		return $true
	}
	catch {
		return $false
	}
}

function Get-ShortPathViaCmd {
	param(
		[string]$LongPath
	)

	$psi = New-Object System.Diagnostics.ProcessStartInfo
	$psi.FileName = "cmd.exe"
	$psi.Arguments = "/c for %I in (`"$LongPath`") do @echo %~sI"
	$psi.UseShellExecute = $false
	$psi.RedirectStandardOutput = $true
	$psi.RedirectStandardError = $true
	$psi.CreateNoWindow = $true
	$proc = New-Object System.Diagnostics.Process
	$proc.StartInfo = $psi
	[void]$proc.Start()
	$stdoutTask = $proc.StandardOutput.ReadToEndAsync()
	$stderrTask = $proc.StandardError.ReadToEndAsync()
	$proc.WaitForExit()
	$out = $stdoutTask.GetAwaiter().GetResult().Trim()
	[void]$stderrTask.GetAwaiter().GetResult()
	$proc.Dispose()
	return $out
}

function Get-RepoArtifactSnapshot {
	$distDir = Join-Path -Path $script:RepoRoot -ChildPath "dist"
	$repoLog = Join-Path -Path $script:RepoRoot -ChildPath "install_lmstudio_translator.log"
	$distZip = Join-Path -Path $distDir -ChildPath "potplayer-lmstudio-translate.zip"

	return [pscustomobject]@{
		RepoLogExists = (Test-Path -LiteralPath $repoLog -PathType Leaf)
		RepoLogHash   = $(if (Test-Path -LiteralPath $repoLog -PathType Leaf) { Get-Sha256 -Path $repoLog } else { "" })
		DistZipExists = (Test-Path -LiteralPath $distZip -PathType Leaf)
		DistZipHash   = $(if (Test-Path -LiteralPath $distZip -PathType Leaf) { Get-Sha256 -Path $distZip } else { "" })
	}
}

$tempRoot = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ("potplayer-ps-verify-" + [guid]::NewGuid().ToString("N"))
[System.IO.Directory]::CreateDirectory($tempRoot) | Out-Null

$repoSnapshotBefore = Get-RepoArtifactSnapshot

try {
	# -------------------------------------------------------------------------
	# 1. Static checks on build_release.ps1 and install_lmstudio_translator.ps1
	# -------------------------------------------------------------------------
	Invoke-Test "Static: build_release.ps1 parses cleanly, pure ASCII, no BOM, CRLF only" {
		Assert-StaticScriptIntegrity -ScriptPath $script:BuildScript
	}

	Invoke-Test "Static: install_lmstudio_translator.ps1 parses cleanly, pure ASCII, no BOM, CRLF only" {
		Assert-StaticScriptIntegrity -ScriptPath $script:InstallScript
	}

	# -------------------------------------------------------------------------
	# 2. build_release.ps1 end-to-end tests
	# -------------------------------------------------------------------------
	$buildBase = Join-Path -Path $tempRoot -ChildPath "build"
	[System.IO.Directory]::CreateDirectory($buildBase) | Out-Null

	Invoke-Test "Build: valid build into isolated temp dir produces exact 5 case-sensitive entries" {
		$outDir = Join-Path -Path $buildBase -ChildPath "valid"
		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $outDir)
		Assert-Equal 0 $res.ExitCode "Expected exit 0. Output: $($res.Combined)"
		$zipPath = Join-Path -Path $outDir -ChildPath "potplayer-lmstudio-translate.zip"
		Assert-ZipExactEntries -ZipPath $zipPath
		Assert-NoTempFilesInDir -DirectoryPath $outDir
	}

	Invoke-Test "Build: Hidden OutputDir rejected before archive creation" {
		$outDir = Join-Path -Path $buildBase -ChildPath "hidden-out-dir"
		[System.IO.Directory]::CreateDirectory($outDir) | Out-Null
		[System.IO.File]::SetAttributes($outDir, [System.IO.FileAttributes]::Hidden)
		try {
			$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $outDir)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when OutputDir is Hidden"
			$unwrapped = $res.Combined -replace '\r?\n', ''
			Assert-True ($unwrapped -match "Refusing to write release archive into Hidden or System output directory") "Expected Hidden OutputDir rejection message. Output: $($res.Combined)"
			Assert-True (-not (Test-Path -LiteralPath (Join-Path -Path $outDir -ChildPath "potplayer-lmstudio-translate.zip") -PathType Leaf)) "No archive must be created inside Hidden OutputDir"
		}
		finally {
			[System.IO.File]::SetAttributes($outDir, [System.IO.FileAttributes]::Normal)
		}
	}

	Invoke-Test "Build: Hidden source file rejected before archive creation" {
		$sandboxDir = Join-Path -Path $buildBase -ChildPath "hidden-source-sandbox"
		$outDir = Join-Path -Path $buildBase -ChildPath "hidden-source-out"
		[System.IO.Directory]::CreateDirectory($sandboxDir) | Out-Null
		foreach ($rel in @("build_release.ps1", "SubtitleTranslate - LM Studio.as", "install_lmstudio_translator.ps1", "README.md", "README.ko.md", "LICENSE")) {
			Copy-Item -LiteralPath (Join-Path -Path $script:RepoRoot -ChildPath $rel) -Destination (Join-Path -Path $sandboxDir -ChildPath $rel)
		}
		$hiddenLicense = Join-Path -Path $sandboxDir -ChildPath "LICENSE"
		[System.IO.File]::SetAttributes($hiddenLicense, [System.IO.FileAttributes]::Hidden)

		$sandboxBuildScript = Join-Path -Path $sandboxDir -ChildPath "build_release.ps1"
		$res = Invoke-ScriptFile -ScriptPath $sandboxBuildScript -ScriptArgs @("-OutputDir", $outDir)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when packaging a Hidden source file"
		$unwrapped = $res.Combined -replace '\r?\n', ''
		Assert-True ($unwrapped -match "Refusing to package Hidden or System source file") "Expected Hidden source rejection message. Output: $($res.Combined)"
		Assert-True (-not (Test-Path -LiteralPath (Join-Path -Path $outDir -ChildPath "potplayer-lmstudio-translate.zip") -PathType Leaf)) "No archive must be created when a source file is Hidden"
		Assert-NoTempFilesInDir -DirectoryPath $outDir
	}

	Invoke-Test "Build: sandboxed archive hash mismatch fails safely and preserves existing ZIP" {
		$sandboxDir = Join-Path -Path $buildBase -ChildPath "hash-mismatch-sandbox"
		$outDir = Join-Path -Path $buildBase -ChildPath "hash-mismatch-out"
		[System.IO.Directory]::CreateDirectory($sandboxDir) | Out-Null
		[System.IO.Directory]::CreateDirectory($outDir) | Out-Null
		foreach ($rel in @("SubtitleTranslate - LM Studio.as", "install_lmstudio_translator.ps1", "README.md", "README.ko.md", "LICENSE")) {
			Copy-Item -LiteralPath (Join-Path -Path $script:RepoRoot -ChildPath $rel) -Destination (Join-Path -Path $sandboxDir -ChildPath $rel)
		}
		$scriptText = [System.IO.File]::ReadAllText($script:BuildScript)
		$needle = '$entryHash = [System.BitConverter]::ToString($verifySha256.ComputeHash($stream)).Replace("-", "")'
		$occurrences = ([regex]::Matches($scriptText, [regex]::Escape($needle))).Count
		Assert-Equal 1 $occurrences "Expected exactly 1 archive entry hash computation in build_release.ps1"
		$injectedText = $scriptText.Replace($needle, '$entryHash = ("0" * 64)')
		$sandboxBuildScript = Join-Path -Path $sandboxDir -ChildPath "build_release.ps1"
		[System.IO.File]::WriteAllText($sandboxBuildScript, $injectedText, (New-Object System.Text.UTF8Encoding($false)))

		$seedZip = Join-Path -Path (Join-Path -Path $buildBase -ChildPath "valid") -ChildPath "potplayer-lmstudio-translate.zip"
		$existingZip = Join-Path -Path $outDir -ChildPath "potplayer-lmstudio-translate.zip"
		Copy-Item -LiteralPath $seedZip -Destination $existingZip
		$beforeHash = Get-Sha256 -Path $existingZip

		$res = Invoke-ScriptFile -ScriptPath $sandboxBuildScript -ScriptArgs @("-OutputDir", $outDir)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit on simulated archive hash mismatch"
		$unwrapped = $res.Combined -replace '\r?\n', ''
		Assert-True ($unwrapped -match "Archive SHA-256 verification failed") "Expected archive hash mismatch error. Output: $($res.Combined)"
		Assert-True (Test-Path -LiteralPath $existingZip -PathType Leaf) "Existing valid ZIP must still exist"
		Assert-Equal $beforeHash (Get-Sha256 -Path $existingZip) "Existing valid ZIP hash must be unchanged after failed build"
		Assert-NoTempFilesInDir -DirectoryPath $outDir
	}

	Invoke-Test "Build: valid build into bracketed literal dir out[1]" {
		$outDir = Join-Path -Path $buildBase -ChildPath "out[1]"
		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $outDir)
		Assert-Equal 0 $res.ExitCode "Expected exit 0. Output: $($res.Combined)"
		$zipPath = Join-Path -Path $outDir -ChildPath "potplayer-lmstudio-translate.zip"
		Assert-ZipExactEntries -ZipPath $zipPath
		Assert-NoTempFilesInDir -DirectoryPath $outDir
	}

	Invoke-Test "Build: existing ReadOnly archive is replaced atomically" {
		$outDir = Join-Path -Path $buildBase -ChildPath "readonly"
		[System.IO.Directory]::CreateDirectory($outDir) | Out-Null
		$zipPath = Join-Path -Path $outDir -ChildPath "potplayer-lmstudio-translate.zip"
		[System.IO.File]::WriteAllText($zipPath, "old readonly placeholder")
		$oldHash = Get-Sha256 -Path $zipPath
		[System.IO.File]::SetAttributes($zipPath, [System.IO.FileAttributes]::ReadOnly)

		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $outDir)
		Assert-Equal 0 $res.ExitCode "Expected exit 0. Output: $($res.Combined)"
		Assert-ZipExactEntries -ZipPath $zipPath
		$newHash = Get-Sha256 -Path $zipPath
		Assert-True ($newHash -ne $oldHash) "Expected ReadOnly archive to be replaced with new ZIP"
		Assert-NoTempFilesInDir -DirectoryPath $outDir
	}

	Invoke-Test "Build: existing Hidden archive is rejected and preserved intact" {
		$outDir = Join-Path -Path $buildBase -ChildPath "hidden"
		[System.IO.Directory]::CreateDirectory($outDir) | Out-Null
		$zipPath = Join-Path -Path $outDir -ChildPath "potplayer-lmstudio-translate.zip"
		[System.IO.File]::WriteAllText($zipPath, "precious hidden bytes")
		$oldHash = Get-Sha256 -Path $zipPath
		[System.IO.File]::SetAttributes($zipPath, [System.IO.FileAttributes]::Hidden)

		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $outDir)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when archive is Hidden"
		Assert-True (Test-Path -LiteralPath $zipPath -PathType Leaf) "Hidden archive should still exist"
		$attrs = [System.IO.File]::GetAttributes($zipPath)
		Assert-True (($attrs -band [System.IO.FileAttributes]::Hidden) -ne 0) "Hidden attribute should be preserved"
		Assert-Equal $oldHash (Get-Sha256 -Path $zipPath) "Hidden archive contents must remain unchanged"
		Assert-NoTempFilesInDir -DirectoryPath $outDir
	}

	Invoke-Test "Build: non-FileSystem PSDrive (Env:\TEMP and relative path from HKCU:\) rejected" {
		$resEnv = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", "Env:\TEMP")
		Assert-True ($resEnv.ExitCode -ne 0) "Expected non-zero exit for Env:\TEMP"

		$cmd = "Push-Location HKCU:\; & '$($script:BuildScript.Replace("'", "''"))' -OutputDir 'Software'"
		$resHkcu = Invoke-PowerShellCommand -Command $cmd
		Assert-True ($resHkcu.ExitCode -ne 0) "Expected non-zero exit for relative path from HKCU:\"
	}

	Invoke-Test "Build: UNC and network paths rejected" {
		$badOutputs = @(
			"\\server\share\out",
			"\\server\share",
			"\\server\share\",
			"//server/share/out"
		)
		foreach ($bad in $badOutputs) {
			$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $bad)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for UNC OutputDir '$bad'"
			$unwrapped = $res.Combined -replace '\r?\n', ''
			Assert-True ($unwrapped -match "UNC or network path") "Expected UNC path rejection for '$bad'. Output: $($res.Combined)"
		}
	}

	Invoke-Test "Build: isDriveRoot guard only exempts local Windows drive roots" {
		$buildText = [System.IO.File]::ReadAllText($script:BuildScript)
		Assert-True ($buildText -match "\`$isDriveRoot\s*=\s*\(\`$OutputDir -match '\^\[A-Za-z\]:\\\\\$'\)") "Expected build_release.ps1 to restrict isDriveRoot exemption to ^[A-Za-z]:\\$"
		foreach ($root in @("C:\", "d:\")) {
			$pRoot = [System.IO.Path]::GetPathRoot($root)
			Assert-True (($root -match '^[A-Za-z]:\\$') -and (-not [string]::IsNullOrEmpty($pRoot)) -and [System.StringComparer]::OrdinalIgnoreCase.Equals($root, $pRoot)) "Expected '$root' to match isDriveRoot"
		}
		foreach ($nonRoot in @("\", "\\server\share", "\\server\share\", "C:\dir", "C:")) {
			$pRoot = [System.IO.Path]::GetPathRoot($nonRoot)
			$matched = ($nonRoot -match '^[A-Za-z]:\\$') -and (-not [string]::IsNullOrEmpty($pRoot)) -and [System.StringComparer]::OrdinalIgnoreCase.Equals($nonRoot, $pRoot)
			Assert-True (-not $matched) "Expected '$nonRoot' NOT to match isDriveRoot"
		}
	}

	Invoke-Test "Build: -OutputDir '.\LICENSE\' (trailing slash on existing file) rejected" {
		$licensePath = Join-Path -Path $script:RepoRoot -ChildPath "LICENSE"
		$licenseHashBefore = Get-Sha256 -Path $licensePath
		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", ".\LICENSE\") -WorkingDirectory $script:RepoRoot
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for -OutputDir '.\LICENSE\'"
		Assert-Equal $licenseHashBefore (Get-Sha256 -Path $licensePath) "LICENSE file must remain untouched"
	}

	Invoke-Test "Build: directory existing at zipPath rejected and preserved" {
		$outDir = Join-Path -Path $buildBase -ChildPath "dir-at-zip"
		$zipDir = Join-Path -Path $outDir -ChildPath "potplayer-lmstudio-translate.zip"
		[System.IO.Directory]::CreateDirectory($zipDir) | Out-Null
		$sentinel = Join-Path -Path $zipDir -ChildPath "keep.txt"
		[System.IO.File]::WriteAllText($sentinel, "do not delete")

		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $outDir)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when directory exists at zipPath"
		Assert-True (Test-Path -LiteralPath $zipDir -PathType Container) "Directory at zipPath must be preserved"
		Assert-True (Test-Path -LiteralPath $sentinel -PathType Leaf) "Sentinel inside directory must be preserved"
		Assert-NoTempFilesInDir -DirectoryPath $outDir
	}

	Invoke-Test "Build: failure preserves pre-existing valid ZIP (sandbox missing LICENSE)" {
		$sandboxDir = Join-Path -Path $buildBase -ChildPath "sandbox-missing-license"
		$sandboxOut = Join-Path -Path $buildBase -ChildPath "sandbox-out"
		[System.IO.Directory]::CreateDirectory($sandboxDir) | Out-Null
		[System.IO.Directory]::CreateDirectory($sandboxOut) | Out-Null

		foreach ($rel in @("build_release.ps1", "SubtitleTranslate - LM Studio.as", "install_lmstudio_translator.ps1", "README.md", "README.ko.md")) {
			Copy-Item -LiteralPath (Join-Path -Path $script:RepoRoot -ChildPath $rel) -Destination (Join-Path -Path $sandboxDir -ChildPath $rel)
		}

		$seedZip = Join-Path -Path (Join-Path -Path $buildBase -ChildPath "valid") -ChildPath "potplayer-lmstudio-translate.zip"
		$existingZip = Join-Path -Path $sandboxOut -ChildPath "potplayer-lmstudio-translate.zip"
		Copy-Item -LiteralPath $seedZip -Destination $existingZip
		$beforeBytes = [System.IO.File]::ReadAllBytes($existingZip)
		$beforeHash = Get-Sha256 -Path $existingZip

		$sandboxBuildScript = Join-Path -Path $sandboxDir -ChildPath "build_release.ps1"
		$res = Invoke-ScriptFile -ScriptPath $sandboxBuildScript -ScriptArgs @("-OutputDir", $sandboxOut)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when LICENSE is missing"
		Assert-True (Test-Path -LiteralPath $existingZip -PathType Leaf) "Existing valid ZIP must still exist"
		Assert-Equal $beforeHash (Get-Sha256 -Path $existingZip) "Existing valid ZIP hash must be unchanged"
		$afterBytes = [System.IO.File]::ReadAllBytes($existingZip)
		Assert-Equal $beforeBytes.Length $afterBytes.Length "Existing valid ZIP length must be unchanged"
		Assert-NoTempFilesInDir -DirectoryPath $sandboxOut
	}

	Invoke-Test "Build: wildcards, NTFS ADS, extended prefix, trailing dot, and reserved device name rejected" {
		$badOutputs = @(
			(Join-Path -Path $buildBase -ChildPath "out*"),
			(Join-Path -Path $buildBase -ChildPath "out?"),
			(Join-Path -Path $buildBase -ChildPath "out:stream"),
			("\\?\" + (Join-Path -Path $buildBase -ChildPath "ext")),
			(Join-Path -Path $buildBase -ChildPath "out."),
			(Join-Path -Path $buildBase -ChildPath "CON")
		)
		foreach ($bad in $badOutputs) {
			$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $bad)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for OutputDir '$bad'"
		}
	}

	Invoke-Test "Build: mid-path trailing space (dir \out) rejected by Assert-SafePathSyntax and leaves nothing created" {
		$caseDir = Join-Path -Path $buildBase -ChildPath "mid-space"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$badOut = Join-Path -Path $caseDir -ChildPath "dir \out"

		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $badOut)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for mid-path trailing space OutputDir '$badOut'"
		$unwrapped = $res.Combined -replace '\r?\n', ''
		Assert-True ($unwrapped -match "path segment ending with a dot or space") "Expected Assert-SafePathSyntax rejection message. Output: $($res.Combined)"
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($caseDir).Length) "Nothing must be created under '$caseDir' when mid-path trailing space is rejected"
	}

	Invoke-Test "Build: junction reparse point as OutputDir and as OutputDir parent rejected" {
		$targetDir = Join-Path -Path $buildBase -ChildPath "junc-target"
		$juncDir = Join-Path -Path $buildBase -ChildPath "junc-link"
		[System.IO.Directory]::CreateDirectory($targetDir) | Out-Null
		New-Item -ItemType Junction -Path $juncDir -Target $targetDir | Out-Null

		$resDirect = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $juncDir)
		Assert-True ($resDirect.ExitCode -ne 0) "Expected non-zero exit when OutputDir is a junction"
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($targetDir).Length) "Junction target dir must remain empty after direct junction rejection"

		$childThroughJunc = Join-Path -Path $juncDir -ChildPath "nested"
		$resParent = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $childThroughJunc)
		Assert-True ($resParent.ExitCode -ne 0) "Expected non-zero exit when OutputDir parent is a junction"
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($targetDir).Length) "Junction target dir must remain empty after parent junction rejection"
	}

	Invoke-Test "Build: file symlink at zipPath rejected (if symlink creation permitted)" {
		$symDir = Join-Path -Path $buildBase -ChildPath "file-symlink"
		[System.IO.Directory]::CreateDirectory($symDir) | Out-Null
		$realTarget = Join-Path -Path $symDir -ChildPath "real-target.dat"
		[System.IO.File]::WriteAllText($realTarget, "symlink target untouched")
		$targetHash = Get-Sha256 -Path $realTarget
		$symZip = Join-Path -Path $symDir -ChildPath "potplayer-lmstudio-translate.zip"

		if (-not (Try-CreateFileSymlink -LinkPath $symZip -TargetPath $realTarget)) {
			Skip-Test "File symlink creation not permitted for current user/session"
		}

		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $symDir)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when zipPath is a file symlink"
		Assert-Equal $targetHash (Get-Sha256 -Path $realTarget) "Symlink target must remain untouched"
		Assert-NoTempFilesInDir -DirectoryPath $symDir
	}

	Invoke-Test "Build: drive-relative dot path (<drive>:.\reldist) succeeds and produces valid 5-entry ZIP" {
		$workDir = Join-Path -Path $buildBase -ChildPath "drive-relative-dot"
		[System.IO.Directory]::CreateDirectory($workDir) | Out-Null
		$driveRoot = [System.IO.Path]::GetPathRoot($workDir)
		Assert-True ($driveRoot -match '^[A-Za-z]:\\') "Expected rooted drive path for workDir: $workDir"
		$driveLetter = $driveRoot.Substring(0, 1)
		$driveRelOut = "${driveLetter}:.\reldist"

		$cmd = "Push-Location -LiteralPath '$($workDir.Replace("'", "''"))'; try { & '$($script:BuildScript.Replace("'", "''"))' -OutputDir '$driveRelOut' } finally { Pop-Location }"
		$res = Invoke-PowerShellCommand -Command $cmd
		Assert-Equal 0 $res.ExitCode "Expected exit 0 for drive-relative dot OutputDir '$driveRelOut'. Output: $($res.Combined)"

		$resolvedOutDir = Join-Path -Path $workDir -ChildPath "reldist"
		$zipPath = Join-Path -Path $resolvedOutDir -ChildPath "potplayer-lmstudio-translate.zip"
		Assert-ZipExactEntries -ZipPath $zipPath
		Assert-NoTempFilesInDir -DirectoryPath $resolvedOutDir
	}

	Invoke-Test "Build: expanded Windows reserved device names (CONIN$, CONOUT$, COM-superscript-1, NUL .dir) rejected" {
		$caseDir = Join-Path -Path $buildBase -ChildPath "reserved-device-expanded"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$comSup1 = "COM" + [char]0x00B9
		$badOutputs = @(
			(Join-Path -Path $caseDir -ChildPath 'CONIN$'),
			(Join-Path -Path $caseDir -ChildPath 'CONOUT$'),
			(Join-Path -Path $caseDir -ChildPath $comSup1),
			(Join-Path -Path $caseDir -ChildPath "NUL .dir")
		)
		foreach ($bad in $badOutputs) {
			$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $bad)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for reserved OutputDir '$bad'"
			$unwrapped = $res.Combined -replace '\r?\n', ''
			Assert-True ($unwrapped -match "Windows reserved device name") "Expected reserved device name rejection for '$bad'. Output: $($res.Combined)"
		}
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($caseDir).Length) "Nothing must be created under '$caseDir' when reserved device names are rejected"
	}

	Invoke-Test "Build: deep file ancestor (blocker.txt\nested\out) rejected" {
		$caseDir = Join-Path -Path $buildBase -ChildPath "deep-file-ancestor"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$blocker = Join-Path -Path $caseDir -ChildPath "blocker.txt"
		[System.IO.File]::WriteAllText($blocker, "file ancestor blocker")
		$blockerHash = Get-Sha256 -Path $blocker
		$badOut = Join-Path -Path $blocker -ChildPath "nested\out"

		$res = Invoke-ScriptFile -ScriptPath $script:BuildScript -ScriptArgs @("-OutputDir", $badOut)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for deep file ancestor OutputDir '$badOut'"
		$unwrapped = $res.Combined -replace '\r?\n', ''
		Assert-True ($unwrapped -match "ancestor points to an existing file") "Expected file ancestor rejection message. Output: $($res.Combined)"
		Assert-True (Test-Path -LiteralPath $blocker -PathType Leaf) "Blocker file must remain intact"
		Assert-Equal $blockerHash (Get-Sha256 -Path $blocker) "Blocker file hash must remain unchanged"
	}

	# -------------------------------------------------------------------------
	# 3. install_lmstudio_translator.ps1 end-to-end tests
	# -------------------------------------------------------------------------
	$instBase = Join-Path -Path $tempRoot -ChildPath "install"
	[System.IO.Directory]::CreateDirectory($instBase) | Out-Null

	$sampleSource = Join-Path -Path $instBase -ChildPath "source.as"
	Copy-Item -LiteralPath $script:RealSourceAs -Destination $sampleSource
	$sampleSourceHash = Get-Sha256 -Path $sampleSource

	Invoke-Test "Install: fresh install verifies SHA-256 and log fields" {
		$caseDir = Join-Path -Path $instBase -ChildPath "fresh"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$destPath = Join-Path -Path $destDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-Equal 0 $res.ExitCode "Expected exit 0. Output: $($res.Combined)"
		Assert-True (Test-Path -LiteralPath $destPath -PathType Leaf) "Destination file must exist"
		Assert-Equal $sampleSourceHash (Get-Sha256 -Path $destPath) "Installed file SHA-256 must match source"

		Assert-True (Test-Path -LiteralPath $logPath -PathType Leaf) "Install log must exist"
		$logLines = Get-Content -LiteralPath $logPath
		Assert-True ($logLines -contains "OK") "Log must contain OK"
		Assert-True ($logLines -contains "SourceHash=$sampleSourceHash") "Log must contain SourceHash="
		Assert-True ($logLines -contains "InstalledHash=$sampleSourceHash") "Log must contain InstalledHash="
		Assert-True ($logLines -contains "Backup=None") "Log must contain Backup=None"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Install: upgrade install over existing .as creates matching backup and logs BackupPath=" {
		$caseDir = Join-Path -Path $instBase -ChildPath "upgrade"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$destPath = Join-Path -Path $destDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"
		[System.IO.File]::WriteAllText($destPath, "// previous version content")
		$origHash = Get-Sha256 -Path $destPath

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-Equal 0 $res.ExitCode "Expected exit 0. Output: $($res.Combined)"
		Assert-Equal $sampleSourceHash (Get-Sha256 -Path $destPath) "Upgraded file SHA-256 must match source"

		$backups = @(Get-ChildItem -LiteralPath $destDir -Force | Where-Object { $_.Name -like "*.bak-codex-*" })
		Assert-Equal 1 $backups.Count "Expected exactly one .bak-codex-* backup file"
		Assert-Equal $origHash (Get-Sha256 -Path $backups[0].FullName) "Backup SHA-256 must match original destination file"

		$logLines = Get-Content -LiteralPath $logPath
		Assert-True ($logLines -contains "OK") "Log must contain OK"
		Assert-True ($logLines -contains ("BackupPath=" + $backups[0].FullName)) "Log must contain BackupPath="
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Install: upgrade install over ReadOnly existing .as succeeds and creates backup" {
		$caseDir = Join-Path -Path $instBase -ChildPath "upgrade-readonly"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$destPath = Join-Path -Path $destDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"
		[System.IO.File]::WriteAllText($destPath, "// readonly previous version")
		$origHash = Get-Sha256 -Path $destPath
		[System.IO.File]::SetAttributes($destPath, [System.IO.FileAttributes]::ReadOnly)

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-Equal 0 $res.ExitCode "Expected exit 0. Output: $($res.Combined)"
		Assert-Equal $sampleSourceHash (Get-Sha256 -Path $destPath) "Destination SHA-256 must match source"

		$backups = @(Get-ChildItem -LiteralPath $destDir -Force | Where-Object { $_.Name -like "*.bak-codex-*" })
		Assert-Equal 1 $backups.Count "Expected exactly one backup file"
		Assert-Equal $origHash (Get-Sha256 -Path $backups[0].FullName) "Backup SHA-256 must match original ReadOnly file"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Install: upgrade install over Hidden existing .as rejected and untouched" {
		$caseDir = Join-Path -Path $instBase -ChildPath "upgrade-hidden"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$destPath = Join-Path -Path $destDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"
		[System.IO.File]::WriteAllText($destPath, "// hidden previous version")
		$origHash = Get-Sha256 -Path $destPath
		[System.IO.File]::SetAttributes($destPath, [System.IO.FileAttributes]::Hidden)

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for Hidden destination"
		Assert-Equal $origHash (Get-Sha256 -Path $destPath) "Hidden destination content must remain untouched"
		$attrs = [System.IO.File]::GetAttributes($destPath)
		Assert-True (($attrs -band [System.IO.FileAttributes]::Hidden) -ne 0) "Hidden attribute must remain set"

		$backups = @(Get-ChildItem -LiteralPath $destDir -Force | Where-Object { $_.Name -like "*.bak-codex-*" })
		Assert-Equal 0 $backups.Count "No backup should be created on Hidden rejection"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Install: bracketed literal path dest[1]\sub[2].as succeeds" {
		$caseDir = Join-Path -Path $instBase -ChildPath "brackets"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest[1]"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$destPath = Join-Path -Path $destDir -ChildPath "sub[2].as"
		$logPath = Join-Path -Path $destDir -ChildPath "install[3].log"

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-Equal 0 $res.ExitCode "Expected exit 0. Output: $($res.Combined)"
		Assert-True (Test-Path -LiteralPath $destPath -PathType Leaf) "Bracketed destination file must exist"
		Assert-Equal $sampleSourceHash (Get-Sha256 -Path $destPath) "Bracketed destination SHA-256 must match source"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Install: same-file collisions (Log==Source, Log==Dest, Source==Dest) rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "collisions"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$src = Join-Path -Path $caseDir -ChildPath "src.as"
		$dst = Join-Path -Path $caseDir -ChildPath "dst.as"
		$log = Join-Path -Path $caseDir -ChildPath "ok.log"
		[System.IO.File]::WriteAllText($src, "// collision source content")
		$srcHash = Get-Sha256 -Path $src

		$r1 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $src, "-DestinationPath", $dst, "-LogPath", $src)
		Assert-True ($r1.ExitCode -ne 0) "Expected non-zero exit when LogPath == SourcePath"
		Assert-Equal $srcHash (Get-Sha256 -Path $src) "Source file must remain untouched (Log==Source)"
		Assert-True (-not (Test-Path -LiteralPath $dst -PathType Leaf)) "Destination should not be created when Log==Source"

		[System.IO.File]::WriteAllText($dst, "// collision existing dest")
		$dstHash = Get-Sha256 -Path $dst
		$r2 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $src, "-DestinationPath", $dst, "-LogPath", $dst)
		Assert-True ($r2.ExitCode -ne 0) "Expected non-zero exit when LogPath == DestinationPath"
		Assert-Equal $srcHash (Get-Sha256 -Path $src) "Source file must remain untouched (Log==Dest)"
		Assert-Equal $dstHash (Get-Sha256 -Path $dst) "Destination file must remain untouched (Log==Dest)"

		$r3 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $src, "-DestinationPath", $src, "-LogPath", $log)
		Assert-True ($r3.ExitCode -ne 0) "Expected non-zero exit when SourcePath == DestinationPath"
		Assert-Equal $srcHash (Get-Sha256 -Path $src) "Source file must remain untouched (Source==Dest)"
		Assert-NoTempFilesInDir -DirectoryPath $caseDir
	}

	Invoke-Test "Install: same-file alias collisions (trailing space, trailing dot, extended prefix) rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "collision-aliases"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$src = Join-Path -Path $caseDir -ChildPath "src.as"
		$dst = Join-Path -Path $caseDir -ChildPath "dst.as"
		$log = Join-Path -Path $caseDir -ChildPath "ok.log"
		[System.IO.File]::WriteAllText($src, "// alias source content")
		$srcHash = Get-Sha256 -Path $src

		$aliases = @(
			("$src "),
			("$src."),
			("\\?\$src")
		)

		foreach ($alias in $aliases) {
			$rLog = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $src, "-DestinationPath", $dst, "-LogPath", $alias)
			Assert-True ($rLog.ExitCode -ne 0) "Expected non-zero exit for LogPath alias '$alias'"
			Assert-Equal $srcHash (Get-Sha256 -Path $src) "Source untouched for LogPath alias '$alias'"

			$rDst = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $src, "-DestinationPath", $alias, "-LogPath", $log)
			Assert-True ($rDst.ExitCode -ne 0) "Expected non-zero exit for DestinationPath alias '$alias'"
			Assert-Equal $srcHash (Get-Sha256 -Path $src) "Source untouched for DestinationPath alias '$alias'"
		}
		Assert-NoTempFilesInDir -DirectoryPath $caseDir
	}

	Invoke-Test "Install: 8.3 short-name alias collision rejected (when 8.3 names enabled on temp volume)" {
		$caseDir = Join-Path -Path $instBase -ChildPath "Long Directory Name For Short Path"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$longSrc = Join-Path -Path $caseDir -ChildPath "Long Source Script Name.as"
		$otherDst = Join-Path -Path $caseDir -ChildPath "OtherDest.as"
		$log = Join-Path -Path $caseDir -ChildPath "ok.log"
		[System.IO.File]::WriteAllText($longSrc, "// long filename source")
		$srcHash = Get-Sha256 -Path $longSrc

		$shortSrc = Get-ShortPathViaCmd -LongPath $longSrc
		if ([string]::IsNullOrWhiteSpace($shortSrc) -or [System.StringComparer]::OrdinalIgnoreCase.Equals($shortSrc, $longSrc)) {
			Skip-Test "8.3 short filenames are disabled on the temp volume"
		}

		$rLog = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $longSrc, "-DestinationPath", $otherDst, "-LogPath", $shortSrc)
		Assert-True ($rLog.ExitCode -ne 0) "Expected non-zero exit when LogPath is 8.3 short-name alias of SourcePath"
		Assert-Equal $srcHash (Get-Sha256 -Path $longSrc) "Source untouched for 8.3 LogPath alias"

		$rDst = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $longSrc, "-DestinationPath", $shortSrc, "-LogPath", $log)
		Assert-True ($rDst.ExitCode -ne 0) "Expected non-zero exit when DestinationPath is 8.3 short-name alias of SourcePath"
		Assert-Equal $srcHash (Get-Sha256 -Path $longSrc) "Source untouched for 8.3 DestinationPath alias"
		Assert-NoTempFilesInDir -DirectoryPath $caseDir
	}

	Invoke-Test "Install: Get-ComparablePath expands C:\PROGRA~1 short path prefix" {
		if (-not (Test-Path -LiteralPath "C:\PROGRA~1" -PathType Container)) {
			Skip-Test "C:\PROGRA~1 does not exist on this system"
		}

		$probeScript = @"
`$ErrorActionPreference = 'Stop'
`$tokens = `$null
`$errors = `$null
`$ast = [System.Management.Automation.Language.Parser]::ParseFile('$($script:InstallScript.Replace("'", "''"))', [ref]`$tokens, [ref]`$errors)
`$funcs = `$ast.FindAll({ param(`$n) `$n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, `$false)
foreach (`$f in `$funcs) {
	if (`$f.Name -in @('Initialize-NativePathHelper', 'Remove-TrailingDirectorySeparators', 'Get-ComparablePath')) {
		Invoke-Expression `$f.Extent.Text
	}
}
`$expanded = Get-ComparablePath -Path 'C:\PROGRA~1\DAUM\PotPlayer\NonExistent\SubtitleTranslate - LM Studio.as'
Write-Output `$expanded
"@
		$res = Invoke-PowerShellCommand -Command $probeScript
		Assert-Equal 0 $res.ExitCode "Expected helper probe to exit 0. Output: $($res.Combined)"
		$expanded = $res.StdOut.Trim()
		$expected = "C:\Program Files\DAUM\PotPlayer\NonExistent\SubtitleTranslate - LM Studio.as"
		Assert-True ([System.StringComparer]::OrdinalIgnoreCase.Equals($expanded, $expected)) "Expected '$expected', got '$expanded'"
	}

	Invoke-Test "Install: Get-BestEffortCollisionPath rejects device UNC prefixes and non-FileSystem providers" {
		$caseDir = Join-Path -Path $instBase -ChildPath "collision-provider-prefix"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$paths = @(
			"\\.\UNC\server\share\file.as",
			"FileSystem::\\.\UNC\server\share\file.as",
			"\\?\UNC\server\share\file.as",
			"FileSystem::\\?\UNC\server\share\file.as",
			"Registry::HKEY_LOCAL_MACHINE\SOFTWARE\target.as",
			"Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\target.as",
			"Env::TEMP",
			"FooBar::C:\foo.as",
			"UnknownProvider::target.as"
		)
		$results = Invoke-BestEffortCollisionPathProbe -Paths $paths -WorkingDirectory $caseDir
		for ($i = 0; $i -lt $paths.Length; $i++) {
			Assert-Equal "" $results[$i] "Expected empty collision path for '$($paths[$i])'"
		}
	}

	Invoke-Test "Install: Test-UnresolvableDeviceAlias flags non-drive Win32 device aliases" {
		$paths = @(
			'\\?\Volume{00000000-0000-0000-0000-000000000000}\file.as',
			'\\.\Volume{00000000-0000-0000-0000-000000000000}\file.as',
			'\\?\GLOBALROOT\Device\HarddiskVolume1\file.as',
			'\\.\GLOBALROOT\Device\HarddiskVolume1\file.as',
			'FileSystem::\\?\Volume{00000000-0000-0000-0000-000000000000}\file.as',
			'Microsoft.PowerShell.Core\FileSystem::\\.\Volume{00000000-0000-0000-0000-000000000000}\file.as',
			('\\?\' + '\\?\' + 'Volume{00000000-0000-0000-0000-000000000000}\file.as'),
			'//?/GLOBALROOT/Device/HarddiskVolume1/file.as',
			'\\.\DosDevices\C:\src.as',
			'\\?\DosDevices\C:\src.as',
			'\\.\GLOBAL\C:\src.as',
			'\\?\HarddiskVolume1\src.as',
			'\\?\BootPartition\src.as',
			'\\.\PhysicalDrive0',
			'\\.\pipe\foo',
			'FileSystem::\\.\DosDevices\C:\src.as',
			'\\?\UNC\server\share\file.as',
			'\\.\UNC\server\share\file.as',
			'C:\tmp\Volume{test}\file.as',
			'\\?\C:\tmp\Volume{1}\file.as',
			'C:\tmp\GLOBALROOT\file.as'
		)
		$expected = @('True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'True', 'False', 'False', 'False', 'False', 'False')
		$results = Invoke-UnresolvableDeviceAliasProbe -Paths $paths
		for ($i = 0; $i -lt $paths.Length; $i++) {
			Assert-Equal $expected[$i] $results[$i] "Unexpected Test-UnresolvableDeviceAlias result for '$($paths[$i])'"
		}
	}

	Invoke-Test "Install: Get-BestEffortCollisionPath returns empty for unresolvable device aliases" {
		$caseDir = Join-Path -Path $instBase -ChildPath "collision-device-alias"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$paths = @(
			'\\?\Volume{00000000-0000-0000-0000-000000000000}\file.as',
			'\\.\Volume{00000000-0000-0000-0000-000000000000}\file.as',
			'\\?\GLOBALROOT\Device\HarddiskVolume1\file.as',
			'\\.\GLOBALROOT\Device\HarddiskVolume1\file.as',
			'FileSystem::\\?\Volume{00000000-0000-0000-0000-000000000000}\file.as',
			'//?/Volume{00000000-0000-0000-0000-000000000000}/file.as',
			('\\?\' + '\\?\' + 'GLOBALROOT\Device\HarddiskVolume1\file.as'),
			'\\.\DosDevices\C:\src.as',
			'\\.\GLOBAL\C:\src.as',
			'\\?\HarddiskVolume1\src.as',
			'\\.\pipe\foo',
			'FileSystem::\\.\DosDevices\C:\src.as'
		)
		$results = Invoke-BestEffortCollisionPathProbe -Paths $paths -WorkingDirectory $caseDir
		for ($i = 0; $i -lt $paths.Length; $i++) {
			Assert-Equal "" $results[$i] "Expected empty collision path for '$($paths[$i])'"
		}

		$normalDir = Join-Path -Path $caseDir -ChildPath "Volume{test}"
		[System.IO.Directory]::CreateDirectory($normalDir) | Out-Null
		$normalFile = Join-Path -Path $normalDir -ChildPath "file.as"
		[System.IO.File]::WriteAllText($normalFile, "// ordinary file in Volume{test} folder")
		$normalResults = Invoke-BestEffortCollisionPathProbe -Paths @($normalFile, "relative.as") -PowerShellLocation $caseDir
		$expectedNormal = [System.IO.Path]::GetFullPath($normalFile)
		$expectedRelative = [System.IO.Path]::GetFullPath((Join-Path -Path $caseDir -ChildPath "relative.as"))
		Assert-True ([System.StringComparer]::OrdinalIgnoreCase.Equals($normalResults[0], $expectedNormal)) "Expected ordinary Volume{test} path '$expectedNormal', got '$($normalResults[0])'"
		Assert-True ([System.StringComparer]::OrdinalIgnoreCase.Equals($normalResults[1], $expectedRelative)) "Expected relative CWD path '$expectedRelative', got '$($normalResults[1])'"
	}

	Invoke-Test "Install: Get-BestEffortCollisionPath resolves FileSystem:: relative to PowerShell location" {
		$caseDir = Join-Path -Path $instBase -ChildPath "collision-ps-location"
		$psDir = Join-Path -Path $caseDir -ChildPath "ps-dir"
		$cwdDir = Join-Path -Path $caseDir -ChildPath "cwd-dir"
		[System.IO.Directory]::CreateDirectory($psDir) | Out-Null
		[System.IO.Directory]::CreateDirectory($cwdDir) | Out-Null
		$paths = @(
			"FileSystem::target.as",
			"Microsoft.PowerShell.Core\FileSystem::target.as"
		)
		$results = Invoke-BestEffortCollisionPathProbe -Paths $paths -PowerShellLocation $psDir -WorkingDirectory $cwdDir
		$expected = [System.IO.Path]::GetFullPath((Join-Path -Path $psDir -ChildPath "target.as"))
		$wrong = [System.IO.Path]::GetFullPath((Join-Path -Path $cwdDir -ChildPath "target.as"))
		for ($i = 0; $i -lt $paths.Length; $i++) {
			Assert-True ([System.StringComparer]::OrdinalIgnoreCase.Equals($results[$i], $expected)) "Expected '$expected' for '$($paths[$i])', got '$($results[$i])'"
			Assert-True (-not [System.StringComparer]::OrdinalIgnoreCase.Equals($results[$i], $wrong)) "Collision path for '$($paths[$i])' must not resolve against .NET current directory '$wrong'"
		}
	}

	Invoke-Test "Install: Get-BestEffortCollisionPath normalizes post-resolution extended prefix and mocked relative/UNC results" {
		$caseDir = Join-Path -Path $instBase -ChildPath "collision-post-resolution"
		$psDir = Join-Path -Path $caseDir -ChildPath "ps-dir"
		[System.IO.Directory]::CreateDirectory($psDir) | Out-Null
		$probePath = Join-Path -Path $caseDir -ChildPath "post-resolution-probe.ps1"
		$probeTemplate = @'
$ErrorActionPreference = 'Stop'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile('__INSTALL_SCRIPT__', [ref]$tokens, [ref]$errors)
if ($errors.Count -ne 0) { throw 'Install script parse errors detected during post-resolution probe extraction' }
$funcs = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)
$wanted = @('Initialize-NativePathHelper', 'Remove-TrailingDirectorySeparators', 'Test-UnresolvableDeviceAlias', 'Get-ComparablePath', 'Get-BestEffortCollisionPath')
foreach ($f in $funcs) {
	if ($wanted -contains $f.Name) {
		Invoke-Expression $f.Extent.Text
	}
}
Set-Location -LiteralPath '__PS_DIR__'
$extRoot = '\\?\' + '__PS_DIR__'
New-PSDrive -Name ExtCollisionTest -PSProvider FileSystem -Root $extRoot -Scope Global | Out-Null
try {
	$extResult = Get-BestEffortCollisionPath -Path 'ExtCollisionTest:\target.as'
	Write-Output ('EXT|' + $extResult)
}
finally {
	Remove-PSDrive -Name ExtCollisionTest -ErrorAction SilentlyContinue
}
$realFunc = $funcs | Where-Object { $_.Name -eq 'Get-BestEffortCollisionPath' } | Select-Object -First 1
$callText = '$resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($candidate, [ref]$provider, [ref]$drive)'
$q = [char]39
$mockRelativeReplacement = '$provider = Get-PSProvider -PSProvider FileSystem; $resolved = ' + $q + 'mock-relative.as' + $q
$mockRelativeText = $realFunc.Extent.Text.Replace('function Get-BestEffortCollisionPath', 'function Get-BestEffortCollisionPathMockRelative').Replace($callText, $mockRelativeReplacement)
Invoke-Expression $mockRelativeText
$mockRelativeResult = Get-BestEffortCollisionPathMockRelative -Path 'any.as'
Write-Output ('MOCKREL|' + $mockRelativeResult)
$mockExtendedTarget = Join-Path -Path '__PS_DIR__' -ChildPath 'mock-extended.as'
$mockExtendedReplacement = '$provider = Get-PSProvider -PSProvider FileSystem; $resolved = ' + $q + '\\?\' + $q + ' + $mockExtendedTarget'
$mockExtendedText = $realFunc.Extent.Text.Replace('function Get-BestEffortCollisionPath', 'function Get-BestEffortCollisionPathMockExtended').Replace($callText, $mockExtendedReplacement)
Invoke-Expression $mockExtendedText
$mockExtendedResult = Get-BestEffortCollisionPathMockExtended -Path 'any.as'
Write-Output ('MOCKEXT|' + $mockExtendedResult)
$mockUncReplacement = '$provider = Get-PSProvider -PSProvider FileSystem; $resolved = ' + $q + '\\?\UNC\server\share\file.as' + $q
$mockUncText = $realFunc.Extent.Text.Replace('function Get-BestEffortCollisionPath', 'function Get-BestEffortCollisionPathMockUnc').Replace($callText, $mockUncReplacement)
Invoke-Expression $mockUncText
$mockUncResult = Get-BestEffortCollisionPathMockUnc -Path 'any.as'
Write-Output ('MOCKUNC|' + $mockUncResult)
$mockDriveUncReplacement = '$provider = Get-PSProvider -PSProvider FileSystem; $resolved = ' + $q + '\\.\UNC\server\share\file.as' + $q
$mockDriveUncText = $realFunc.Extent.Text.Replace('function Get-BestEffortCollisionPath', 'function Get-BestEffortCollisionPathMockDriveUnc').Replace($callText, $mockDriveUncReplacement)
Invoke-Expression $mockDriveUncText
$mockDriveUncResult = Get-BestEffortCollisionPathMockDriveUnc -Path 'any.as'
Write-Output ('MOCKDRIVEUNC|' + $mockDriveUncResult)
'@
		$probeText = $probeTemplate.Replace("__INSTALL_SCRIPT__", $script:InstallScript.Replace("'", "''")).Replace("__PS_DIR__", $psDir.Replace("'", "''"))
		[System.IO.File]::WriteAllText($probePath, $probeText, (New-Object System.Text.UTF8Encoding($false)))
		$res = Invoke-ScriptFile -ScriptPath $probePath
		Assert-Equal 0 $res.ExitCode "Expected post-resolution probe to exit 0. Output: $($res.Combined)"
		$lines = @($res.StdOut -split '\r?\n')
		$extLine = @($lines | Where-Object { $_.StartsWith("EXT|", [System.StringComparison]::Ordinal) }) | Select-Object -First 1
		$mockRelLine = @($lines | Where-Object { $_.StartsWith("MOCKREL|", [System.StringComparison]::Ordinal) }) | Select-Object -First 1
		$mockExtLine = @($lines | Where-Object { $_.StartsWith("MOCKEXT|", [System.StringComparison]::Ordinal) }) | Select-Object -First 1
		$mockUncLine = @($lines | Where-Object { $_.StartsWith("MOCKUNC|", [System.StringComparison]::Ordinal) }) | Select-Object -First 1
		$mockDriveUncLine = @($lines | Where-Object { $_.StartsWith("MOCKDRIVEUNC|", [System.StringComparison]::Ordinal) }) | Select-Object -First 1
		Assert-True ($null -ne $extLine) "Missing EXT probe output. Output: $($res.Combined)"
		Assert-True ($null -ne $mockRelLine) "Missing MOCKREL probe output. Output: $($res.Combined)"
		Assert-True ($null -ne $mockExtLine) "Missing MOCKEXT probe output. Output: $($res.Combined)"
		Assert-True ($null -ne $mockUncLine) "Missing MOCKUNC probe output. Output: $($res.Combined)"
		Assert-True ($null -ne $mockDriveUncLine) "Missing MOCKDRIVEUNC probe output. Output: $($res.Combined)"
		$expectedTarget = [System.IO.Path]::GetFullPath((Join-Path -Path $psDir -ChildPath "target.as"))
		$expectedMockRelative = [System.IO.Path]::GetFullPath((Join-Path -Path $psDir -ChildPath "mock-relative.as"))
		$expectedMockExtended = [System.IO.Path]::GetFullPath((Join-Path -Path $psDir -ChildPath "mock-extended.as"))
		$extResult = $extLine.Substring(4)
		$mockRelResult = $mockRelLine.Substring(8)
		$mockExtResult = $mockExtLine.Substring(8)
		$mockUncResult = $mockUncLine.Substring(8)
		$mockDriveUncResult = $mockDriveUncLine.Substring(13)
		Assert-True ([System.StringComparer]::OrdinalIgnoreCase.Equals($extResult, $expectedTarget)) "Expected post-resolution extended prefix '$expectedTarget', got '$extResult'"
		Assert-True ([System.StringComparer]::OrdinalIgnoreCase.Equals($mockRelResult, $expectedMockRelative)) "Expected mocked non-rooted resolution '$expectedMockRelative', got '$mockRelResult'"
		Assert-True ([System.StringComparer]::OrdinalIgnoreCase.Equals($mockExtResult, $expectedMockExtended)) "Expected mocked extended resolution '$expectedMockExtended', got '$mockExtResult'"
		Assert-Equal "" $mockUncResult "Expected mocked post-resolution \\?\UNC\ result to be empty"
		Assert-Equal "" $mockDriveUncResult "Expected mocked post-resolution \\.\UNC\ result to be empty"
	}

	Invoke-Test "Install: non-.as destination rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "non-as"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$badDest = Join-Path -Path $caseDir -ChildPath "foo.txt"
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $badDest, "-LogPath", $logPath)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for .txt destination"
		Assert-True (-not (Test-Path -LiteralPath $badDest -PathType Leaf)) "Non-.as destination must not be created"
	}

	Invoke-Test "Install: trailing slash and trailing slash+space on LogPath and DestinationPath rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "trailing-slash"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$goodDest = Join-Path -Path $caseDir -ChildPath "good.as"
		$goodLog = Join-Path -Path $caseDir -ChildPath "good.log"

		$badLogs = @(
			(Join-Path -Path $caseDir -ChildPath "bad.log\"),
			(Join-Path -Path $caseDir -ChildPath "bad.log/ ")
		)
		foreach ($bl in $badLogs) {
			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $goodDest, "-LogPath", $bl)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for trailing-slash LogPath '$bl'"
			Assert-True (-not (Test-Path -LiteralPath $goodDest -PathType Leaf)) "Destination must not be created for invalid LogPath '$bl'"
		}

		$badDests = @(
			(Join-Path -Path $caseDir -ChildPath "bad.as\"),
			(Join-Path -Path $caseDir -ChildPath "bad.as/ ")
		)
		foreach ($bd in $badDests) {
			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $bd, "-LogPath", $goodLog)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for trailing-slash DestinationPath '$bd'"
		}
	}

	Invoke-Test "Install: non-FileSystem PSDrive paths rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "non-fs-drive"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"
		$goodDest = Join-Path -Path $caseDir -ChildPath "good.as"

		foreach ($p in @("HKCU:\Software\test.as", "Env:\test.as")) {
			$rDest = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $p, "-LogPath", $logPath)
			Assert-True ($rDest.ExitCode -ne 0) "Expected non-zero exit for DestinationPath '$p'"

			$rLog = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $goodDest, "-LogPath", $p)
			Assert-True ($rLog.ExitCode -ne 0) "Expected non-zero exit for LogPath '$p'"
		}
	}

	Invoke-Test "Install: UNC paths rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "unc"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"
		$goodDest = Join-Path -Path $caseDir -ChildPath "good.as"

		foreach ($u in @("\\server\share\file.as", "//server/share/file.as")) {
			$rDest = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $u, "-LogPath", $logPath)
			Assert-True ($rDest.ExitCode -ne 0) "Expected non-zero exit for UNC DestinationPath '$u'"

			$rLog = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $goodDest, "-LogPath", $u)
			Assert-True ($rLog.ExitCode -ne 0) "Expected non-zero exit for UNC LogPath '$u'"
		}
	}

	Invoke-Test "Install: wildcards, NTFS ADS, and reserved device names rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "syntax-reject"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"
		$goodDest = Join-Path -Path $caseDir -ChildPath "good.as"

		$badDests = @(
			(Join-Path -Path $caseDir -ChildPath "test*.as"),
			(Join-Path -Path $caseDir -ChildPath "test?.as"),
			(Join-Path -Path $caseDir -ChildPath "test.as:ads"),
			(Join-Path -Path $caseDir -ChildPath "CON.as")
		)
		foreach ($bd in $badDests) {
			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $bd, "-LogPath", $logPath)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for DestinationPath '$bd'"
		}

		$badLogs = @(
			(Join-Path -Path $caseDir -ChildPath "NUL.log"),
			(Join-Path -Path $caseDir -ChildPath "log*.log"),
			(Join-Path -Path $caseDir -ChildPath "log.log:ads")
		)
		foreach ($bl in $badLogs) {
			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $goodDest, "-LogPath", $bl)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for LogPath '$bl'"
		}
		Assert-True (-not (Test-Path -LiteralPath $goodDest -PathType Leaf)) "Good destination must not be created when LogPath is rejected"
	}

	Invoke-Test "Install: mid-path trailing space (dir \sub.as and dir \install.log) rejected and leaves nothing created" {
		$caseDir = Join-Path -Path $instBase -ChildPath "mid-space"
		$destScope = Join-Path -Path $caseDir -ChildPath "dest-scope"
		$logScope = Join-Path -Path $caseDir -ChildPath "log-scope"
		$badLogScope = Join-Path -Path $caseDir -ChildPath "bad-log-scope"
		$goodDestScope = Join-Path -Path $caseDir -ChildPath "good-dest-scope"
		[System.IO.Directory]::CreateDirectory($destScope) | Out-Null
		[System.IO.Directory]::CreateDirectory($logScope) | Out-Null
		[System.IO.Directory]::CreateDirectory($badLogScope) | Out-Null
		[System.IO.Directory]::CreateDirectory($goodDestScope) | Out-Null

		$badDest = Join-Path -Path $destScope -ChildPath "dir \sub.as"
		$validLog = Join-Path -Path $logScope -ChildPath "install.log"
		$rDest = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $badDest, "-LogPath", $validLog)
		Assert-True ($rDest.ExitCode -ne 0) "Expected non-zero exit for mid-path trailing space DestinationPath '$badDest'"
		$unwrappedDest = $rDest.Combined -replace '\r?\n', ''
		Assert-True ($unwrappedDest -match "path segment ending with a dot or space") "Expected Assert-SafePathSyntax rejection for DestinationPath. Output: $($rDest.Combined)"
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($destScope).Length) "Nothing must be created under '$destScope' when mid-path trailing space DestinationPath is rejected"

		$badLog = Join-Path -Path $badLogScope -ChildPath "dir \install.log"
		$goodDest = Join-Path -Path $goodDestScope -ChildPath "sub.as"
		$rLog = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $goodDest, "-LogPath", $badLog)
		Assert-True ($rLog.ExitCode -ne 0) "Expected non-zero exit for mid-path trailing space LogPath '$badLog'"
		$unwrappedLog = $rLog.Combined -replace '\r?\n', ''
		Assert-True ($unwrappedLog -match "path segment ending with a dot or space") "Expected Assert-SafePathSyntax rejection for LogPath. Output: $($rLog.Combined)"
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($badLogScope).Length) "Nothing must be created under '$badLogScope' when mid-path trailing space LogPath is rejected"
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($goodDestScope).Length) "Destination must not be created when mid-path trailing space LogPath is rejected"
	}

	Invoke-Test "Install: junction reparse point as LogPath parent and DestinationPath parent rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "junctions"
		$targetDir = Join-Path -Path $caseDir -ChildPath "target"
		$juncDir = Join-Path -Path $caseDir -ChildPath "junc"
		$normalDir = Join-Path -Path $caseDir -ChildPath "normal"
		[System.IO.Directory]::CreateDirectory($targetDir) | Out-Null
		[System.IO.Directory]::CreateDirectory($normalDir) | Out-Null
		New-Item -ItemType Junction -Path $juncDir -Target $targetDir | Out-Null

		$destInNormal = Join-Path -Path $normalDir -ChildPath "sub.as"
		$logInJunc = Join-Path -Path $juncDir -ChildPath "install.log"
		$rLog = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destInNormal, "-LogPath", $logInJunc)
		Assert-True ($rLog.ExitCode -ne 0) "Expected non-zero exit when LogPath parent is a junction"
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($targetDir).Length) "Junction target dir must remain untouched (LogPath parent)"
		Assert-True (-not (Test-Path -LiteralPath $destInNormal -PathType Leaf)) "Destination must not be written when LogPath parent is a junction"

		$destInJunc = Join-Path -Path $juncDir -ChildPath "sub.as"
		$logInNormal = Join-Path -Path $normalDir -ChildPath "install.log"
		$rDest = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destInJunc, "-LogPath", $logInNormal)
		Assert-True ($rDest.ExitCode -ne 0) "Expected non-zero exit when DestinationPath parent is a junction"
		Assert-Equal 0 ([System.IO.Directory]::GetFileSystemEntries($targetDir).Length) "Junction target dir must remain untouched (DestinationPath parent)"
	}

	Invoke-Test "Install: file symlink at DestinationPath and LogPath rejected (if permitted)" {
		$caseDir = Join-Path -Path $instBase -ChildPath "file-symlinks"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$targetDest = Join-Path -Path $caseDir -ChildPath "real-dest.as"
		$targetLog = Join-Path -Path $caseDir -ChildPath "real-log.log"
		[System.IO.File]::WriteAllText($targetDest, "// real dest")
		[System.IO.File]::WriteAllText($targetLog, "real log")
		$destHash = Get-Sha256 -Path $targetDest
		$logHash = Get-Sha256 -Path $targetLog

		$symDest = Join-Path -Path $caseDir -ChildPath "sym-dest.as"
		$symLog = Join-Path -Path $caseDir -ChildPath "sym-log.log"
		if (-not (Try-CreateFileSymlink -LinkPath $symDest -TargetPath $targetDest)) {
			Skip-Test "File symlink creation not permitted for current user/session"
		}
		[void](Try-CreateFileSymlink -LinkPath $symLog -TargetPath $targetLog)

		$normalLog = Join-Path -Path $caseDir -ChildPath "normal.log"
		$r1 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $symDest, "-LogPath", $normalLog)
		Assert-True ($r1.ExitCode -ne 0) "Expected non-zero exit when DestinationPath is a file symlink"
		Assert-Equal $destHash (Get-Sha256 -Path $targetDest) "Destination symlink target must remain untouched"

		$normalDest = Join-Path -Path $caseDir -ChildPath "normal.as"
		$r2 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $normalDest, "-LogPath", $symLog)
		Assert-True ($r2.ExitCode -ne 0) "Expected non-zero exit when LogPath is a file symlink"
		Assert-Equal $logHash (Get-Sha256 -Path $targetLog) "Log symlink target must remain untouched"
	}

	Invoke-Test "Install: existing ReadOnly LogPath preserves log, emits warning, and install still succeeds" {
		$caseDir = Join-Path -Path $instBase -ChildPath "readonly-log"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$destPath = Join-Path -Path $destDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$logPath = Join-Path -Path $caseDir -ChildPath "readonly.log"
		[System.IO.File]::WriteAllText($logPath, "immutable readonly log content")
		$origLogHash = Get-Sha256 -Path $logPath
		[System.IO.File]::SetAttributes($logPath, [System.IO.FileAttributes]::ReadOnly)

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-Equal 0 $res.ExitCode "Expected exit 0 even when LogPath is ReadOnly. Output: $($res.Combined)"
		Assert-True (Test-Path -LiteralPath $destPath -PathType Leaf) "Destination file must be installed"
		Assert-Equal $sampleSourceHash (Get-Sha256 -Path $destPath) "Installed destination SHA-256 must match source"
		Assert-Equal $origLogHash (Get-Sha256 -Path $logPath) "ReadOnly log content must remain untouched"
		Assert-True ($res.Combined -match "Failed to write install log") "Expected warning message when failing to write ReadOnly log. Output: $($res.Combined)"
		Assert-True ($res.Combined -match "Refusing to overwrite protected log file") "Expected protected log warning detail. Output: $($res.Combined)"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Install: non-existent destination directory rejected and never auto-created" {
		$caseDir = Join-Path -Path $instBase -ChildPath "missing-dest-dir"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$missingDir = Join-Path -Path $caseDir -ChildPath "does-not-exist"
		$destPath = Join-Path -Path $missingDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$logPath = Join-Path -Path $caseDir -ChildPath "install.log"

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when destination directory does not exist"
		Assert-True (-not (Test-Path -LiteralPath $missingDir)) "Non-existent destination directory must never be auto-created"
	}

	Invoke-Test "Install: failure-path ERROR log created when destination validation fails with valid LogPath" {
		$caseDir = Join-Path -Path $instBase -ChildPath "error-log-dest-fail"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$missingDir = Join-Path -Path $caseDir -ChildPath "missing-parent"
		$destPath = Join-Path -Path $missingDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$logPath = Join-Path -Path $caseDir -ChildPath "failure.log"

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when destination parent directory does not exist"
		Assert-True (-not (Test-Path -LiteralPath $missingDir)) "Non-existent destination parent directory must not be created"
		Assert-True (Test-Path -LiteralPath $logPath -PathType Leaf) "Expected failure log to be created at '$logPath'"
		$logLines = @(Get-Content -LiteralPath $logPath)
		Assert-True ($logLines.Count -ge 2) "Expected failure log to contain status and error detail lines"
		Assert-Equal "ERROR" $logLines[0] "First line of failure log must be ERROR"
		Assert-True ($logLines -contains "ERROR") "Failure log must contain ERROR"
		Assert-True (($logLines -join " ") -match "Destination directory not found") "Failure log must record destination validation error detail"
	}

	Invoke-Test "Install: LogPath==SourcePath collision keeps SourcePath bytes and SHA-256 unchanged (no ERROR log overwrite)" {
		$caseDir = Join-Path -Path $instBase -ChildPath "error-log-source-collision"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$source = Join-Path -Path $caseDir -ChildPath "source.as"
		$dest = Join-Path -Path $caseDir -ChildPath "dest.as"
		[System.IO.File]::WriteAllText($source, "// original source script bytes - must not be overwritten`r`nstring GetTitle() { return `"LM Studio`"; }`r`n")
		$beforeBytes = [System.IO.File]::ReadAllBytes($source)
		$beforeHash = Get-Sha256 -Path $source

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $source, "-DestinationPath", $dest, "-LogPath", $source)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit when LogPath collides with SourcePath"
		Assert-True (Test-Path -LiteralPath $source -PathType Leaf) "SourcePath must still exist"
		Assert-True (-not (Test-Path -LiteralPath $dest -PathType Leaf)) "DestinationPath must not be created on collision"

		$afterBytes = [System.IO.File]::ReadAllBytes($source)
		$afterHash = Get-Sha256 -Path $source
		Assert-Equal $beforeHash $afterHash "SourcePath SHA-256 must remain completely unchanged"
		Assert-Equal $beforeBytes.Length $afterBytes.Length "SourcePath byte length must remain completely unchanged"
		for ($i = 0; $i -lt $beforeBytes.Length; $i++) {
			if ($beforeBytes[$i] -ne $afterBytes[$i]) {
				throw "SourcePath byte mismatch at offset $i (expected $($beforeBytes[$i]), got $($afterBytes[$i]))"
			}
		}
		$afterText = [System.IO.File]::ReadAllText($source)
		Assert-True (-not $afterText.Contains("ERROR")) "SourcePath must not be overwritten with an ERROR log"
	}

	Invoke-Test "Install: asymmetric LogPath collision bypasses (extended SourcePath, trailing-dot DestinationPath) keep target bytes unchanged" {
		$caseDir = Join-Path -Path $instBase -ChildPath "asymmetric-log-collision"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null

		$src = Join-Path -Path $caseDir -ChildPath "src.as"
		$dstMissing = Join-Path -Path $caseDir -ChildPath "dst-missing.as"
		[System.IO.File]::WriteAllText($src, "// asymmetric source bytes - must remain untouched`r`nstring GetVersion() { return `"1`"; }`r`n")
		$srcBytesBefore = [System.IO.File]::ReadAllBytes($src)
		$srcHashBefore = Get-Sha256 -Path $src

		$r1 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", ("\\?\" + $src), "-DestinationPath", $dstMissing, "-LogPath", $src)
		Assert-True ($r1.ExitCode -ne 0) "Expected non-zero exit for extended SourcePath colliding with LogPath"
		Assert-True (-not (Test-Path -LiteralPath $dstMissing -PathType Leaf)) "Destination must not be created on extended SourcePath collision"
		$srcBytesAfter = [System.IO.File]::ReadAllBytes($src)
		Assert-Equal $srcHashBefore (Get-Sha256 -Path $src) "SourcePath SHA-256 must remain unchanged on extended-prefix collision"
		Assert-Equal $srcBytesBefore.Length $srcBytesAfter.Length "SourcePath byte length must remain unchanged on extended-prefix collision"
		for ($i = 0; $i -lt $srcBytesBefore.Length; $i++) {
			if ($srcBytesBefore[$i] -ne $srcBytesAfter[$i]) {
				throw "SourcePath byte mismatch at offset $i on extended-prefix collision"
			}
		}
		Assert-True (-not ([System.IO.File]::ReadAllText($src)).Contains("ERROR")) "SourcePath must not be overwritten with ERROR log"

		$dstExisting = Join-Path -Path $caseDir -ChildPath "dst-existing.as"
		[System.IO.File]::WriteAllText($dstExisting, "// asymmetric existing dest bytes - must remain untouched`r`nstring GetVersion() { return `"2`"; }`r`n")
		$dstBytesBefore = [System.IO.File]::ReadAllBytes($dstExisting)
		$dstHashBefore = Get-Sha256 -Path $dstExisting

		$r2 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $src, "-DestinationPath", ($dstExisting + "."), "-LogPath", $dstExisting)
		Assert-True ($r2.ExitCode -ne 0) "Expected non-zero exit for trailing-dot DestinationPath colliding with LogPath"
		$dstBytesAfter = [System.IO.File]::ReadAllBytes($dstExisting)
		Assert-Equal $dstHashBefore (Get-Sha256 -Path $dstExisting) "Existing DestinationPath SHA-256 must remain unchanged on trailing-dot collision"
		Assert-Equal $dstBytesBefore.Length $dstBytesAfter.Length "Existing DestinationPath byte length must remain unchanged on trailing-dot collision"
		for ($i = 0; $i -lt $dstBytesBefore.Length; $i++) {
			if ($dstBytesBefore[$i] -ne $dstBytesAfter[$i]) {
				throw "Existing DestinationPath byte mismatch at offset $i on trailing-dot collision"
			}
		}
		Assert-True (-not ([System.IO.File]::ReadAllText($dstExisting)).Contains("ERROR")) "Existing DestinationPath must not be overwritten with ERROR log"
		Assert-Equal $srcHashBefore (Get-Sha256 -Path $src) "SourcePath must remain unchanged on trailing-dot collision"

		$srcPsPath = (Get-Item -LiteralPath $src).PSPath
		$r3 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $srcPsPath, "-DestinationPath", $dstMissing, "-LogPath", $src)
		Assert-True ($r3.ExitCode -ne 0) "Expected non-zero exit for provider-qualified .PSPath SourcePath colliding with LogPath"
		Assert-True (-not (Test-Path -LiteralPath $dstMissing -PathType Leaf)) "Destination must not be created on .PSPath SourcePath collision"
		Assert-Equal $srcHashBefore (Get-Sha256 -Path $src) "SourcePath SHA-256 must remain unchanged on .PSPath SourcePath collision"
		Assert-True (-not ([System.IO.File]::ReadAllText($src)).Contains("ERROR")) "SourcePath must not be overwritten with ERROR log on .PSPath collision"

		$r4 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $src, "-DestinationPath", ("FileSystem::" + $dstExisting), "-LogPath", $dstExisting)
		Assert-True ($r4.ExitCode -ne 0) "Expected non-zero exit for FileSystem:: DestinationPath colliding with LogPath"
		Assert-Equal $dstHashBefore (Get-Sha256 -Path $dstExisting) "Existing DestinationPath SHA-256 must remain unchanged on FileSystem:: collision"
		Assert-True (-not ([System.IO.File]::ReadAllText($dstExisting)).Contains("ERROR")) "Existing DestinationPath must not be overwritten with ERROR log on FileSystem:: collision"

		$r5 = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", ("FileSystem::\\?\" + $src), "-DestinationPath", $dstMissing, "-LogPath", $src)
		Assert-True ($r5.ExitCode -ne 0) "Expected non-zero exit for FileSystem::\\?\ SourcePath colliding with LogPath"
		Assert-Equal $srcHashBefore (Get-Sha256 -Path $src) "SourcePath SHA-256 must remain unchanged on FileSystem::\\?\ collision"
		Assert-True (-not ([System.IO.File]::ReadAllText($src)).Contains("ERROR")) "SourcePath must not be overwritten with ERROR log on FileSystem::\\?\ collision"
		Assert-NoTempFilesInDir -DirectoryPath $caseDir
	}

	Invoke-Test "Install: FileSystem:://?/ SourcePath alias collides with LogPath and leaves target untouched" {
		$caseDir = Join-Path -Path $instBase -ChildPath "filesystem-forward-extended-collision"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$src = Join-Path -Path $caseDir -ChildPath "src.as"
		$dstMissing = Join-Path -Path $caseDir -ChildPath "dst-missing.as"
		[System.IO.File]::WriteAllText($src, "// forward-slash FileSystem extended source bytes - must remain untouched`r`nstring GetVersion() { return `"1`"; }`r`n")
		$srcBytesBefore = [System.IO.File]::ReadAllBytes($src)
		$srcHashBefore = Get-Sha256 -Path $src

		$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", ("FileSystem:://?/" + $src), "-DestinationPath", $dstMissing, "-LogPath", $src)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for FileSystem:://?/ SourcePath colliding with LogPath"
		$unwrapped = $res.Combined -replace '\r?\n', ''
		Assert-True ($unwrapped -match "Log path and source path must not refer to the same file") "Expected collision rejection for FileSystem:://?/ SourcePath. Output: $($res.Combined)"
		Assert-True (-not (Test-Path -LiteralPath $dstMissing -PathType Leaf)) "Destination must not be created on FileSystem:://?/ collision"
		$srcBytesAfter = [System.IO.File]::ReadAllBytes($src)
		Assert-Equal $srcHashBefore (Get-Sha256 -Path $src) "SourcePath SHA-256 must remain unchanged on FileSystem:://?/ collision"
		Assert-Equal $srcBytesBefore.Length $srcBytesAfter.Length "SourcePath byte length must remain unchanged on FileSystem:://?/ collision"
		for ($i = 0; $i -lt $srcBytesBefore.Length; $i++) {
			if ($srcBytesBefore[$i] -ne $srcBytesAfter[$i]) {
				throw "SourcePath byte mismatch at offset $i on FileSystem:://?/ collision"
			}
		}
		Assert-True (-not ([System.IO.File]::ReadAllText($src)).Contains("ERROR")) "SourcePath must not be overwritten with ERROR log on FileSystem:://?/ collision"
		Assert-NoTempFilesInDir -DirectoryPath $caseDir
	}

	Invoke-Test "Install: non-FileSystem provider prefixes do not falsely collide with same-named LogPath files" {
		$caseDir = Join-Path -Path $instBase -ChildPath "provider-prefix-no-collision"
		[System.IO.Directory]::CreateDirectory($caseDir) | Out-Null
		$cases = @(
			@{ ProviderPath = "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\target.as"; LogName = "Registry" },
			@{ ProviderPath = "Env::TEMP"; LogName = "Env" },
			@{ ProviderPath = "FooBar::C:\foo.as"; LogName = "FooBar" },
			@{ ProviderPath = "UnknownProvider::target.as"; LogName = "UnknownProvider" }
		)
		foreach ($entry in $cases) {
			$logPath = Join-Path -Path $caseDir -ChildPath $entry.LogName
			[System.IO.File]::WriteAllText($logPath, "// preexisting placeholder for " + $entry.LogName)
			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $entry.ProviderPath, "-LogPath", $logPath) -WorkingDirectory $caseDir
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for provider-qualified DestinationPath '$($entry.ProviderPath)'"
			$unwrapped = $res.Combined -replace '\r?\n', ''
			Assert-True ($unwrapped -notmatch "Log path and destination path must not refer to the same file") "Provider-qualified DestinationPath '$($entry.ProviderPath)' must not falsely collide with LogPath '$logPath'. Output: $($res.Combined)"
			Assert-True ($unwrapped -match "must not contain colons outside a drive prefix") "Expected destination syntax rejection for '$($entry.ProviderPath)'. Output: $($res.Combined)"
			$logLines = @(Get-Content -LiteralPath $logPath)
			Assert-Equal "ERROR" $logLines[0] "Expected ERROR log rather than skipped false collision log for '$($entry.ProviderPath)'"
			Assert-True (($logLines -join " ") -match "must not contain colons outside a drive prefix") "Expected destination validation detail in ERROR log for '$($entry.ProviderPath)'"
		}
		Assert-NoTempFilesInDir -DirectoryPath $caseDir
	}

	Invoke-Test "Install: device UNC paths do not falsely collide with relative UNC files" {
		$caseDir = Join-Path -Path $instBase -ChildPath "device-unc-no-collision"
		$relativeUncDir = Join-Path -Path $caseDir -ChildPath "UNC\server\share"
		[System.IO.Directory]::CreateDirectory($relativeUncDir) | Out-Null
		$logPath = Join-Path -Path $relativeUncDir -ChildPath "file.as"
		$dstGood = Join-Path -Path $caseDir -ChildPath "good.as"
		$devicePaths = @(
			"\\.\UNC\server\share\file.as",
			"FileSystem::\\.\UNC\server\share\file.as",
			"\\?\UNC\server\share\file.as"
		)
		foreach ($devicePath in $devicePaths) {
			[System.IO.File]::WriteAllText($logPath, "// preexisting placeholder for device UNC test")
			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $devicePath, "-DestinationPath", $dstGood, "-LogPath", $logPath) -WorkingDirectory $caseDir
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for device UNC SourcePath '$devicePath'"
			$unwrapped = $res.Combined -replace '\r?\n', ''
			Assert-True ($unwrapped -notmatch "Log path and source path must not refer to the same file") "Device UNC SourcePath '$devicePath' must not falsely collide with relative UNC LogPath '$logPath'. Output: $($res.Combined)"
			$logLines = @(Get-Content -LiteralPath $logPath)
			Assert-Equal "ERROR" $logLines[0] "Expected ERROR log rather than skipped false collision log for '$devicePath'"
		}
		Assert-True (-not (Test-Path -LiteralPath $dstGood -PathType Leaf)) "Destination must not be created for invalid device UNC SourcePath"
		Assert-NoTempFilesInDir -DirectoryPath $caseDir
	}

	Invoke-Test "Install: Hidden SourcePath rejected and ReadOnly SourcePath succeeds with non-ReadOnly destination" {
		$caseDir = Join-Path -Path $instBase -ChildPath "source-attrs"
		$hiddenDestDir = Join-Path -Path $caseDir -ChildPath "hidden-dest"
		$roDestDir = Join-Path -Path $caseDir -ChildPath "ro-dest"
		[System.IO.Directory]::CreateDirectory($hiddenDestDir) | Out-Null
		[System.IO.Directory]::CreateDirectory($roDestDir) | Out-Null

		$hiddenSrc = Join-Path -Path $caseDir -ChildPath "hidden-source.as"
		Copy-Item -LiteralPath $sampleSource -Destination $hiddenSrc
		[System.IO.File]::SetAttributes($hiddenSrc, [System.IO.FileAttributes]::Hidden)
		$hiddenDest = Join-Path -Path $hiddenDestDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$hiddenLog = Join-Path -Path $caseDir -ChildPath "hidden.log"

		$rHidden = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $hiddenSrc, "-DestinationPath", $hiddenDest, "-LogPath", $hiddenLog)
		Assert-True ($rHidden.ExitCode -ne 0) "Expected non-zero exit for Hidden SourcePath"
		$unwrappedHidden = $rHidden.Combined -replace '\r?\n', ''
		Assert-True ($unwrappedHidden -match "Refusing to read Hidden or System source file") "Expected Hidden source rejection message. Output: $($rHidden.Combined)"
		Assert-True (-not (Test-Path -LiteralPath $hiddenDest -PathType Leaf)) "Destination must not be created when SourcePath is Hidden"
		Assert-NoTempFilesInDir -DirectoryPath $hiddenDestDir

		$roSrc = Join-Path -Path $caseDir -ChildPath "readonly-source.as"
		Copy-Item -LiteralPath $sampleSource -Destination $roSrc
		[System.IO.File]::SetAttributes($roSrc, [System.IO.FileAttributes]::ReadOnly)
		$roSrcHash = Get-Sha256 -Path $roSrc
		$roDest = Join-Path -Path $roDestDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$roLog = Join-Path -Path $caseDir -ChildPath "readonly.log"

		$rRo = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $roSrc, "-DestinationPath", $roDest, "-LogPath", $roLog)
		Assert-Equal 0 $rRo.ExitCode "Expected exit 0 for ReadOnly SourcePath. Output: $($rRo.Combined)"
		Assert-True (Test-Path -LiteralPath $roDest -PathType Leaf) "Destination must be installed from ReadOnly SourcePath"
		Assert-Equal $roSrcHash (Get-Sha256 -Path $roDest) "Installed destination SHA-256 must match ReadOnly SourcePath"
		$roDestAttrs = [System.IO.File]::GetAttributes($roDest)
		Assert-Equal 0 ($roDestAttrs -band [System.IO.FileAttributes]::ReadOnly) "Installed destination must NOT remain ReadOnly"
		Assert-NoTempFilesInDir -DirectoryPath $roDestDir
	}

	Invoke-Test "Install: sandboxed post-install hash-mismatch triggers clean rollback (upgrade and fresh-install branches)" {
		$caseDir = Join-Path -Path $instBase -ChildPath "rollback-sim"
		$upgradeDestDir = Join-Path -Path $caseDir -ChildPath "upgrade-dest"
		$freshDestDir = Join-Path -Path $caseDir -ChildPath "fresh-dest"
		[System.IO.Directory]::CreateDirectory($upgradeDestDir) | Out-Null
		[System.IO.Directory]::CreateDirectory($freshDestDir) | Out-Null

		$sandboxScript = Join-Path -Path $caseDir -ChildPath "install_lmstudio_translator.sandbox.ps1"
		$scriptText = [System.IO.File]::ReadAllText($script:InstallScript)
		$needle = '$installedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $DestinationPath).Hash'
		$occurrences = ([regex]::Matches($scriptText, [regex]::Escape($needle))).Count
		Assert-Equal 2 $occurrences "Expected exactly 2 post-install hash checks in install_lmstudio_translator.ps1"
		$injectedText = $scriptText.Replace($needle, '$installedHash = ("0" * 64)')
		[System.IO.File]::WriteAllText($sandboxScript, $injectedText, (New-Object System.Text.UTF8Encoding($false)))

		# Upgrade branch (starting from a ReadOnly SourcePath over an existing .as)
		$roSrc = Join-Path -Path $caseDir -ChildPath "readonly-upgrade-source.as"
		Copy-Item -LiteralPath $sampleSource -Destination $roSrc
		[System.IO.File]::SetAttributes($roSrc, [System.IO.FileAttributes]::ReadOnly)

		$upgradeDest = Join-Path -Path $upgradeDestDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$upgradeLog = Join-Path -Path $caseDir -ChildPath "upgrade-rollback.log"
		[System.IO.File]::WriteAllText($upgradeDest, "// previous good plugin before simulated post-install corruption`r`n")
		$origBytes = [System.IO.File]::ReadAllBytes($upgradeDest)
		$origHash = Get-Sha256 -Path $upgradeDest

		$rUpgrade = Invoke-ScriptFile -ScriptPath $sandboxScript -ScriptArgs @("-SourcePath", $roSrc, "-DestinationPath", $upgradeDest, "-LogPath", $upgradeLog)
		Assert-True ($rUpgrade.ExitCode -ne 0) "Expected non-zero exit on simulated upgrade post-install hash mismatch"
		$unwrappedUpgrade = $rUpgrade.Combined -replace '\r?\n', ''
		Assert-True ($unwrappedUpgrade -match "Post-install SHA-256 verification failed") "Expected post-install hash mismatch error on upgrade. Output: $($rUpgrade.Combined)"
		Assert-True ($unwrappedUpgrade -match "previous state was restored") "Expected upgrade rollback confirmation message. Output: $($rUpgrade.Combined)"
		Assert-True (Test-Path -LiteralPath $upgradeDest -PathType Leaf) "Restored destination file must exist after upgrade rollback"
		Assert-Equal $origHash (Get-Sha256 -Path $upgradeDest) "Upgrade rollback must restore original destination SHA-256"
		$restoredBytes = [System.IO.File]::ReadAllBytes($upgradeDest)
		Assert-Equal $origBytes.Length $restoredBytes.Length "Upgrade rollback must restore original destination byte length"
		$upgradeBackups = @(Get-ChildItem -LiteralPath $upgradeDestDir -Force | Where-Object { $_.Name -like "*.bak-codex-*" })
		Assert-Equal 1 $upgradeBackups.Count "Expected backup file to remain after upgrade rollback"
		Assert-Equal $origHash (Get-Sha256 -Path $upgradeBackups[0].FullName) "Backup SHA-256 must match original destination"
		Assert-True (Test-Path -LiteralPath $upgradeLog -PathType Leaf) "Expected ERROR log for failed upgrade"
		$upgradeLogLines = @(Get-Content -LiteralPath $upgradeLog)
		Assert-Equal "ERROR" $upgradeLogLines[0] "First line of upgrade rollback log must be ERROR"
		Assert-NoTempFilesInDir -DirectoryPath $upgradeDestDir

		# Fresh-install branch
		$freshDest = Join-Path -Path $freshDestDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$freshLog = Join-Path -Path $caseDir -ChildPath "fresh-rollback.log"

		$rFresh = Invoke-ScriptFile -ScriptPath $sandboxScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $freshDest, "-LogPath", $freshLog)
		Assert-True ($rFresh.ExitCode -ne 0) "Expected non-zero exit on simulated fresh-install post-install hash mismatch"
		$unwrappedFresh = $rFresh.Combined -replace '\r?\n', ''
		Assert-True ($unwrappedFresh -match "Post-install SHA-256 verification failed") "Expected post-install hash mismatch error on fresh install. Output: $($rFresh.Combined)"
		Assert-True ($unwrappedFresh -match "unverified destination file was removed") "Expected fresh-install rollback removal message. Output: $($rFresh.Combined)"
		Assert-True (-not (Test-Path -LiteralPath $freshDest)) "Fresh-install rollback must remove unverified destination file"
		Assert-True (Test-Path -LiteralPath $freshLog -PathType Leaf) "Expected ERROR log for failed fresh install"
		$freshLogLines = @(Get-Content -LiteralPath $freshLog)
		Assert-Equal "ERROR" $freshLogLines[0] "First line of fresh-install rollback log must be ERROR"
		Assert-NoTempFilesInDir -DirectoryPath $freshDestDir
	}

	Invoke-Test "Install: unresolvable Volume/GLOBALROOT SourcePath and DestinationPath fail closed without overwriting existing log" {
		$caseDir = Join-Path -Path $instBase -ChildPath "unresolvable-device-alias-fail-closed"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$dst = Join-Path -Path $destDir -ChildPath "target.as"
		$existingLog = Join-Path -Path $caseDir -ChildPath "src.as"
		$sentinelText = "// preexisting local file bytes that must never be overwritten by a failure log`r`nstring GetVersion() { return `"existing`"; }`r`n"
		$cases = @(
			@{ Name = "Source Volume GUID"; Source = '\\?\Volume{00000000-0000-0000-0000-000000000000}\src.as'; Destination = $dst },
			@{ Name = "Source GLOBALROOT"; Source = '\\?\GLOBALROOT\Device\HarddiskVolume1\src.as'; Destination = $dst },
			@{ Name = "Destination Volume GUID"; Source = $sampleSource; Destination = '\\?\Volume{00000000-0000-0000-0000-000000000000}\src.as' },
			@{ Name = "Destination GLOBALROOT"; Source = $sampleSource; Destination = '\\.\GLOBALROOT\Device\HarddiskVolume1\src.as' }
		)
		foreach ($c in $cases) {
			[System.IO.File]::WriteAllText($existingLog, $sentinelText, (New-Object System.Text.UTF8Encoding($false)))
			$beforeBytes = [System.IO.File]::ReadAllBytes($existingLog)
			$beforeHash = Get-Sha256 -Path $existingLog

			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $c.Source, "-DestinationPath", $c.Destination, "-LogPath", $existingLog) -WorkingDirectory $caseDir
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for $($c.Name)"
			Assert-True (Test-Path -LiteralPath $existingLog -PathType Leaf) "Existing log must still exist for $($c.Name)"
			$afterBytes = [System.IO.File]::ReadAllBytes($existingLog)
			Assert-Equal $beforeHash (Get-Sha256 -Path $existingLog) "Existing log SHA-256 must remain unchanged for $($c.Name)"
			Assert-Equal $beforeBytes.Length $afterBytes.Length "Existing log byte length must remain unchanged for $($c.Name)"
			for ($i = 0; $i -lt $beforeBytes.Length; $i++) {
				if ($beforeBytes[$i] -ne $afterBytes[$i]) {
					throw "Existing log byte mismatch at offset $i for $($c.Name)"
				}
			}
			$afterText = [System.IO.File]::ReadAllText($existingLog)
			Assert-True (-not $afterText.Contains("ERROR")) "Existing log must not be overwritten with an ERROR log for $($c.Name)"
		}
		Assert-True (-not (Test-Path -LiteralPath $dst -PathType Leaf)) "Valid destination must not be created for unresolvable device aliases"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
		Assert-NoTempFilesInDir -DirectoryPath $caseDir
	}

	Invoke-Test "Install: upgrade rollback over ReadOnly destination restores bytes, SHA-256, and ReadOnly attribute" {
		$caseDir = Join-Path -Path $instBase -ChildPath "rollback-readonly-attr"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null

		$sandboxScript = Join-Path -Path $caseDir -ChildPath "install_lmstudio_translator.sandbox.ps1"
		$scriptText = [System.IO.File]::ReadAllText($script:InstallScript)
		$needle = '$installedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $DestinationPath).Hash'
		$occurrences = ([regex]::Matches($scriptText, [regex]::Escape($needle))).Count
		Assert-Equal 2 $occurrences "Expected exactly 2 post-install hash checks in install_lmstudio_translator.ps1"
		$injectedText = $scriptText.Replace($needle, '$installedHash = ("0" * 64)')
		[System.IO.File]::WriteAllText($sandboxScript, $injectedText, (New-Object System.Text.UTF8Encoding($false)))

		$destPath = Join-Path -Path $destDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$logPath = Join-Path -Path $caseDir -ChildPath "rollback-readonly.log"
		[System.IO.File]::WriteAllText($destPath, "// previous ReadOnly plugin bytes before injected post-install failure`r`n")
		$origBytes = [System.IO.File]::ReadAllBytes($destPath)
		$origHash = Get-Sha256 -Path $destPath
		[System.IO.File]::SetAttributes($destPath, [System.IO.FileAttributes]::ReadOnly)
		$origAttrs = [System.IO.File]::GetAttributes($destPath)
		Assert-True (($origAttrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) "Test setup requires ReadOnly destination"

		$res = Invoke-ScriptFile -ScriptPath $sandboxScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $destPath, "-LogPath", $logPath)
		Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit on simulated post-install failure over ReadOnly destination"
		$unwrapped = $res.Combined -replace '\r?\n', ''
		Assert-True ($unwrapped -match "Post-install SHA-256 verification failed") "Expected post-install hash mismatch error. Output: $($res.Combined)"
		Assert-True ($unwrapped -match "previous state was restored") "Expected rollback confirmation message. Output: $($res.Combined)"
		Assert-True (Test-Path -LiteralPath $destPath -PathType Leaf) "Restored destination file must exist"
		Assert-Equal $origHash (Get-Sha256 -Path $destPath) "Rollback must restore original destination SHA-256"
		$restoredBytes = [System.IO.File]::ReadAllBytes($destPath)
		Assert-Equal $origBytes.Length $restoredBytes.Length "Rollback must restore original destination byte length"
		for ($i = 0; $i -lt $origBytes.Length; $i++) {
			if ($origBytes[$i] -ne $restoredBytes[$i]) {
				throw "Rollback byte mismatch at offset $i"
			}
		}
		$restoredAttrs = [System.IO.File]::GetAttributes($destPath)
		Assert-True (($restoredAttrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) "Rollback must restore original ReadOnly attribute (actual attributes: $restoredAttrs)"
		Assert-Equal $origAttrs $restoredAttrs "Rollback must restore exact original destination attributes"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Install: expanded Windows reserved device names (CONIN$, CONOUT$, COM-superscript-1, NUL .as) rejected" {
		$caseDir = Join-Path -Path $instBase -ChildPath "reserved-device-expanded"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$goodLog = Join-Path -Path $caseDir -ChildPath "install.log"
		$goodDest = Join-Path -Path $destDir -ChildPath "good.as"
		$comSup1 = "COM" + [char]0x00B9

		$badDests = @(
			(Join-Path -Path $destDir -ChildPath 'CONIN$'),
			(Join-Path -Path $destDir -ChildPath 'CONIN$.as'),
			(Join-Path -Path $destDir -ChildPath 'CONOUT$'),
			(Join-Path -Path $destDir -ChildPath 'CONOUT$.as'),
			(Join-Path -Path $destDir -ChildPath ($comSup1 + ".as")),
			(Join-Path -Path $destDir -ChildPath "NUL .as")
		)
		foreach ($bd in $badDests) {
			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $bd, "-LogPath", $goodLog)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for reserved DestinationPath '$bd'"
			$unwrapped = $res.Combined -replace '\r?\n', ''
			Assert-True ($unwrapped -match "Windows reserved device name") "Expected reserved device name rejection for DestinationPath '$bd'. Output: $($res.Combined)"
		}

		$badLogs = @(
			(Join-Path -Path $caseDir -ChildPath 'CONIN$'),
			(Join-Path -Path $caseDir -ChildPath 'CONOUT$'),
			(Join-Path -Path $caseDir -ChildPath ($comSup1 + ".log")),
			(Join-Path -Path $caseDir -ChildPath "NUL .log")
		)
		foreach ($bl in $badLogs) {
			$res = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $goodDest, "-LogPath", $bl)
			Assert-True ($res.ExitCode -ne 0) "Expected non-zero exit for reserved LogPath '$bl'"
			$unwrapped = $res.Combined -replace '\r?\n', ''
			Assert-True ($unwrapped -match "Windows reserved device name") "Expected reserved device name rejection for LogPath '$bl'. Output: $($res.Combined)"
		}
		Assert-True (-not (Test-Path -LiteralPath $goodDest -PathType Leaf)) "Destination must not be created when reserved LogPath is rejected"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Install: deep file ancestor (blocker.txt\nested\install.log and blocker.txt\nested\sub.as) rejected before install" {
		$caseDir = Join-Path -Path $instBase -ChildPath "deep-file-ancestor"
		$destDir = Join-Path -Path $caseDir -ChildPath "dest"
		[System.IO.Directory]::CreateDirectory($destDir) | Out-Null
		$blocker = Join-Path -Path $caseDir -ChildPath "blocker.txt"
		[System.IO.File]::WriteAllText($blocker, "file ancestor blocker")
		$blockerHash = Get-Sha256 -Path $blocker

		$goodDest = Join-Path -Path $destDir -ChildPath "SubtitleTranslate - LM Studio.as"
		$badLog = Join-Path -Path $blocker -ChildPath "nested\install.log"
		$rLog = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $goodDest, "-LogPath", $badLog)
		Assert-True ($rLog.ExitCode -ne 0) "Expected non-zero exit for deep file ancestor LogPath '$badLog'"
		$unwrappedLog = $rLog.Combined -replace '\r?\n', ''
		Assert-True ($unwrappedLog -match "Log path ancestor points to an existing file") "Expected Log path file ancestor rejection. Output: $($rLog.Combined)"
		Assert-True (-not (Test-Path -LiteralPath $goodDest -PathType Leaf)) "Destination must NOT be installed when LogPath has a file ancestor"
		Assert-Equal $blockerHash (Get-Sha256 -Path $blocker) "Blocker file must remain untouched after LogPath rejection"

		$badDest = Join-Path -Path $blocker -ChildPath "nested\sub.as"
		$goodLog = Join-Path -Path $caseDir -ChildPath "good.log"
		$rDest = Invoke-ScriptFile -ScriptPath $script:InstallScript -ScriptArgs @("-SourcePath", $sampleSource, "-DestinationPath", $badDest, "-LogPath", $goodLog)
		Assert-True ($rDest.ExitCode -ne 0) "Expected non-zero exit for deep file ancestor DestinationPath '$badDest'"
		$unwrappedDest = $rDest.Combined -replace '\r?\n', ''
		Assert-True ($unwrappedDest -match "Destination path ancestor points to an existing file") "Expected Destination path file ancestor rejection. Output: $($rDest.Combined)"
		Assert-Equal $blockerHash (Get-Sha256 -Path $blocker) "Blocker file must remain untouched after DestinationPath rejection"
		Assert-NoTempFilesInDir -DirectoryPath $destDir
	}

	Invoke-Test "Global: no stray temp files anywhere in sandbox and repo artifacts untouched" {
		$stack = New-Object System.Collections.Generic.Stack[string]
		$stack.Push($tempRoot)
		while ($stack.Count -gt 0) {
			$cur = $stack.Pop()
			foreach ($f in [System.IO.Directory]::GetFiles($cur)) {
				$name = [System.IO.Path]::GetFileName($f)
				if ($name -like "*.tmp-codex-*" -or $name -like "*.tmp-*.zip") {
					throw "Stray temp file found: $f"
				}
			}
			foreach ($d in [System.IO.Directory]::GetDirectories($cur)) {
				$attrs = [System.IO.File]::GetAttributes($d)
				if (($attrs -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
					$stack.Push($d)
				}
			}
		}

		$repoSnapshotAfter = Get-RepoArtifactSnapshot
		Assert-Equal $repoSnapshotBefore.RepoLogExists $repoSnapshotAfter.RepoLogExists "Repo install_lmstudio_translator.log existence changed"
		Assert-Equal $repoSnapshotBefore.RepoLogHash $repoSnapshotAfter.RepoLogHash "Repo install_lmstudio_translator.log hash changed"
		Assert-Equal $repoSnapshotBefore.DistZipExists $repoSnapshotAfter.DistZipExists "Repo dist zip existence changed"
		Assert-Equal $repoSnapshotBefore.DistZipHash $repoSnapshotAfter.DistZipHash "Repo dist zip hash changed"
	}
}
finally {
	Remove-ReparseOrDirectorySafe -Path $tempRoot
}

Write-Host ""
Write-Host "Summary: Passed=$($script:PassCount), Failed=$($script:FailCount), Skipped=$($script:SkipCount)"
if ($script:FailCount -gt 0) {
	Write-Host "Failures:"
	foreach ($f in $script:Failures) {
		Write-Host "  - $f"
	}
	exit 1
}

exit 0
