param(
	[string]$OutputDir = ""
)

$ErrorActionPreference = "Stop"

function Remove-TrailingDirectorySeparators {
	param(
		[string]$Path
	)

	if ([string]::IsNullOrEmpty($Path)) {
		return $Path
	}

	$trimmed = $Path.TrimEnd('\', '/')
	if ([string]::IsNullOrEmpty($trimmed)) {
		return $Path
	}

	if ($trimmed -match '^[A-Za-z]:$') {
		return "$trimmed\"
	}

	if ($trimmed -match '^\\\\[^\\]+\\[^\\]+$') {
		return $trimmed
	}

	return $trimmed
}

function Assert-SafePathSyntax {
	param(
		[string]$Candidate,
		[string]$OriginalPath,
		[string]$Name
	)

	if ([string]::IsNullOrWhiteSpace($Candidate)) {
		throw "$Name must not be empty."
	}

	if ($Candidate -match '[\x00-\x1F\x7F]') {
		throw "$Name contains invalid control characters: $OriginalPath"
	}

	$invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
	if ($Candidate.IndexOfAny($invalidPathChars) -ge 0) {
		throw "$Name contains invalid path characters: $OriginalPath"
	}

	$slashNormalized = $Candidate.Replace('/', '\')
	if ($slashNormalized.StartsWith('\\?\', [System.StringComparison]::OrdinalIgnoreCase) -or
		$slashNormalized.StartsWith('\\.\', [System.StringComparison]::OrdinalIgnoreCase) -or
		$slashNormalized -ieq '\\?' -or
		$slashNormalized -ieq '\\.') {
		throw "$Name must not use a Windows device or extended path prefix: $OriginalPath"
	}

	if ($Candidate.StartsWith("\\") -or $Candidate.StartsWith("//") -or $slashNormalized.StartsWith("\\")) {
		throw "$Name must not be a UNC or network path: $OriginalPath"
	}

	if ($Candidate.IndexOf('*') -ge 0 -or $Candidate.IndexOf('?') -ge 0) {
		throw "$Name must not contain wildcard characters: $OriginalPath"
	}

	$colonSearchStart = 0
	if ($Candidate -match '^[A-Za-z]:') {
		$colonSearchStart = 2
	}
	if ($Candidate.IndexOf(':', $colonSearchStart) -ge 0) {
		throw "$Name must not contain colons outside a drive prefix (NTFS alternate data streams are not allowed): $OriginalPath"
	}

	$segments = $Candidate.Split([char[]]@('\', '/'))
	for ($i = 0; $i -lt $segments.Length; $i++) {
		$segment = $segments[$i]
		if ([string]::IsNullOrEmpty($segment)) {
			continue
		}
		if ($i -eq 0 -and $segment -match '^[A-Za-z]:(.*)$') {
			$segment = $Matches[1]
			if ([string]::IsNullOrEmpty($segment)) {
				continue
			}
		}
		if ($segment -eq "." -or $segment -eq "..") {
			continue
		}
		if ($segment.EndsWith(".") -or $segment.EndsWith(" ")) {
			throw "$Name contains a path segment ending with a dot or space: $OriginalPath"
		}
		if ($segment -match '^(CON|PRN|AUX|NUL|COM[1-9\u00B9\u00B2\u00B3]|LPT[1-9\u00B9\u00B2\u00B3]|CONIN\$|CONOUT\$)([ ]*\..*)?$') {
			throw "$Name contains a Windows reserved device name: $OriginalPath"
		}
	}
}

function Resolve-FileSystemPath {
	param(
		[string]$Path,
		[string]$Name
	)

	if ([string]::IsNullOrWhiteSpace($Path)) {
		throw "$Name must not be empty."
	}

	$trimmed = $Path.Trim()
	Assert-SafePathSyntax -Candidate $trimmed -OriginalPath $Path -Name $Name

	[System.Management.Automation.ProviderInfo]$provider = $null
	[System.Management.Automation.PSDriveInfo]$drive = $null
	$resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($trimmed, [ref]$provider, [ref]$drive)
	if ($null -eq $provider -or $provider.Name -ne "FileSystem" -or [string]::IsNullOrWhiteSpace($resolved)) {
		throw "$Name must resolve to a FileSystem path: $Path"
	}

	Assert-SafePathSyntax -Candidate $resolved -OriginalPath $Path -Name $Name

	$canonical = [System.IO.Path]::GetFullPath($resolved)
	Assert-SafePathSyntax -Candidate $canonical -OriginalPath $Path -Name $Name

	return $canonical
}

function Assert-NoReparsePoint {
	param(
		[string]$Path,
		[string]$Name
	)

	$cur = Remove-TrailingDirectorySeparators -Path $Path
	while (-not [string]::IsNullOrWhiteSpace($cur)) {
		$attrs = $null
		if (Test-Path -LiteralPath $cur) {
			$attrs = [System.IO.File]::GetAttributes($cur)
		}
		else {
			try {
				$attrs = [System.IO.File]::GetAttributes($cur)
			}
			catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
				$attrs = $null
			}
		}

		if ($null -ne $attrs -and (($attrs -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)) {
			throw "$Name must not traverse or target a reparse point (symlink/junction): $cur"
		}

		$parent = [System.IO.Path]::GetDirectoryName($cur)
		if ([string]::IsNullOrWhiteSpace($parent) -or [System.StringComparer]::OrdinalIgnoreCase.Equals($parent, $cur)) {
			break
		}
		$cur = $parent
	}
}

function Assert-NoFileAncestor {
	param(
		[string]$Path,
		[string]$Name
	)

	$cur = [System.IO.Path]::GetDirectoryName((Remove-TrailingDirectorySeparators -Path $Path))
	while (-not [string]::IsNullOrWhiteSpace($cur)) {
		if (Test-Path -LiteralPath $cur -PathType Leaf) {
			throw "$Name ancestor points to an existing file: $cur"
		}

		$parent = [System.IO.Path]::GetDirectoryName($cur)
		if ([string]::IsNullOrWhiteSpace($parent) -or [System.StringComparer]::OrdinalIgnoreCase.Equals($parent, $cur)) {
			break
		}
		$cur = $parent
	}
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
	$OutputDir = Resolve-FileSystemPath -Path (Join-Path -Path $PSScriptRoot -ChildPath "dist") -Name "Output directory"
}
else {
	$OutputDir = Resolve-FileSystemPath -Path $OutputDir -Name "Output directory"
}

$OutputDir = Remove-TrailingDirectorySeparators -Path $OutputDir

if (Test-Path -LiteralPath $OutputDir -PathType Leaf) {
	throw "Output directory path points to an existing file: $OutputDir"
}

Assert-NoFileAncestor -Path $OutputDir -Name "Output directory"
Assert-NoReparsePoint -Path $OutputDir -Name "Output directory"

if (Test-Path -LiteralPath $OutputDir -PathType Container) {
	$outputDirRoot = [System.IO.Path]::GetPathRoot($OutputDir)
	$isDriveRoot = ($OutputDir -match '^[A-Za-z]:\\$') -and (-not [string]::IsNullOrEmpty($outputDirRoot)) -and [System.StringComparer]::OrdinalIgnoreCase.Equals($OutputDir, $outputDirRoot)
	if (-not $isDriveRoot) {
		$existingOutputDirAttrs = [System.IO.File]::GetAttributes($OutputDir)
		if ((($existingOutputDirAttrs -band [System.IO.FileAttributes]::Hidden) -ne 0) -or (($existingOutputDirAttrs -band [System.IO.FileAttributes]::System) -ne 0)) {
			throw "Refusing to write release archive into Hidden or System output directory: $OutputDir"
		}
	}
}

$packageName = "potplayer-lmstudio-translate"
$zipPath = Join-Path -Path $OutputDir -ChildPath "$packageName.zip"

if (Test-Path -LiteralPath $zipPath -PathType Container) {
	throw "Output zip path points to an existing directory: $zipPath"
}

Assert-NoReparsePoint -Path $zipPath -Name "Release archive path"

if (Test-Path -LiteralPath $zipPath -PathType Leaf) {
	$existingZipAttrs = [System.IO.File]::GetAttributes($zipPath)
	if ((($existingZipAttrs -band [System.IO.FileAttributes]::Hidden) -ne 0) -or (($existingZipAttrs -band [System.IO.FileAttributes]::System) -ne 0)) {
		throw "Refusing to overwrite Hidden or System release archive: $zipPath"
	}
}

$files = @(
	(Join-Path -Path $PSScriptRoot -ChildPath "SubtitleTranslate - LM Studio.as"),
	(Join-Path -Path $PSScriptRoot -ChildPath "install_lmstudio_translator.ps1"),
	(Join-Path -Path $PSScriptRoot -ChildPath "README.md"),
	(Join-Path -Path $PSScriptRoot -ChildPath "README.ko.md"),
	(Join-Path -Path $PSScriptRoot -ChildPath "LICENSE")
)

$expectedNames = New-Object System.Collections.Generic.List[string]
$sourceHashes = @{}
foreach ($file in $files) {
	Assert-NoReparsePoint -Path $file -Name "Source file"
	if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
		throw "Required file not found: $file"
	}
	$sourceAttrs = [System.IO.File]::GetAttributes($file)
	if ((($sourceAttrs -band [System.IO.FileAttributes]::Hidden) -ne 0) -or (($sourceAttrs -band [System.IO.FileAttributes]::System) -ne 0)) {
		throw "Refusing to package Hidden or System source file: $file"
	}
	$entryName = [System.IO.Path]::GetFileName($file)
	$expectedNames.Add($entryName)
	$sourceHashes[$entryName] = (Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash
}
$expectedSorted = [string[]]$expectedNames.ToArray()
[System.Array]::Sort($expectedSorted, [System.StringComparer]::Ordinal)

[System.IO.Directory]::CreateDirectory($OutputDir) | Out-Null

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$tempZipPath = Join-Path -Path $OutputDir -ChildPath "$packageName.tmp-$([guid]::NewGuid().ToString('N')).zip"
$archive = $null
$verifyArchive = $null
$verifySha256 = $null

try {
	$archive = [System.IO.Compression.ZipFile]::Open($tempZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
	foreach ($file in $files) {
		$entryName = [System.IO.Path]::GetFileName($file)
		[System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file, $entryName, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
	}
	$archive.Dispose()
	$archive = $null

	$verifyArchive = [System.IO.Compression.ZipFile]::OpenRead($tempZipPath)
	$verifySha256 = [System.Security.Cryptography.SHA256]::Create()
	$actualNames = [string[]]@($verifyArchive.Entries | ForEach-Object { $_.FullName })
	if ($actualNames.Count -ne $expectedSorted.Length) {
		throw "Archive verification failed: expected $($expectedSorted.Length) entries, found $($actualNames.Count)."
	}
	[System.Array]::Sort($actualNames, [System.StringComparer]::Ordinal)
	for ($i = 0; $i -lt $expectedSorted.Length; $i++) {
		if ($actualNames[$i] -cne $expectedSorted[$i]) {
			throw "Archive verification failed: expected entry '$($expectedSorted[$i])', found '$($actualNames[$i])'."
		}
	}
	foreach ($entry in $verifyArchive.Entries) {
		$expectedHash = $sourceHashes[$entry.FullName]
		if ([string]::IsNullOrEmpty($expectedHash)) {
			throw "Archive verification failed: no source hash for '$($entry.FullName)'."
		}
		$stream = $entry.Open()
		try {
			$entryHash = [System.BitConverter]::ToString($verifySha256.ComputeHash($stream)).Replace("-", "")
		}
		finally {
			$stream.Dispose()
		}
		if (-not [System.StringComparer]::OrdinalIgnoreCase.Equals($entryHash, $expectedHash)) {
			throw "Archive SHA-256 verification failed for '$($entry.FullName)': expected $expectedHash, got $entryHash."
		}
	}
	$verifyArchive.Dispose()
	$verifyArchive = $null
	$verifySha256.Dispose()
	$verifySha256 = $null

	if (Test-Path -LiteralPath $zipPath -PathType Container) {
		throw "Output zip path points to an existing directory: $zipPath"
	}

	if (Test-Path -LiteralPath $zipPath -PathType Leaf) {
		Assert-NoReparsePoint -Path $zipPath -Name "Release archive path"
		$zipAttrs = [System.IO.File]::GetAttributes($zipPath)
		if ((($zipAttrs -band [System.IO.FileAttributes]::Hidden) -ne 0) -or (($zipAttrs -band [System.IO.FileAttributes]::System) -ne 0)) {
			throw "Refusing to overwrite Hidden or System release archive: $zipPath"
		}
		$clearedReadOnly = $false
		if (($zipAttrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
			[System.IO.File]::SetAttributes($zipPath, ($zipAttrs -band (-bnot [System.IO.FileAttributes]::ReadOnly)))
			$clearedReadOnly = $true
		}
		try {
			[System.IO.File]::Replace($tempZipPath, $zipPath, [NullString]::Value)
			$tempZipPath = ""
		}
		catch {
			if ($clearedReadOnly) {
				try { [System.IO.File]::SetAttributes($zipPath, $zipAttrs) } catch {}
			}
			throw
		}
	}
	else {
		[System.IO.File]::Move($tempZipPath, $zipPath)
		$tempZipPath = ""
	}
}
finally {
	if ($null -ne $archive) {
		try {
			$archive.Dispose()
		}
		catch {}
	}
	if ($null -ne $verifyArchive) {
		try {
			$verifyArchive.Dispose()
		}
		catch {}
	}
	if ($null -ne $verifySha256) {
		try {
			$verifySha256.Dispose()
		}
		catch {}
	}
	if (-not [string]::IsNullOrWhiteSpace($tempZipPath) -and (Test-Path -LiteralPath $tempZipPath -PathType Leaf)) {
		Remove-Item -LiteralPath $tempZipPath -Force -ErrorAction SilentlyContinue
	}
}

Get-Item -LiteralPath $zipPath -Force | Select-Object FullName, Length, LastWriteTime
