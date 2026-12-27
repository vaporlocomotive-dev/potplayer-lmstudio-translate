param(
	[string]$SourcePath = "",
	[string]$DestinationPath = "C:\Program Files\DAUM\PotPlayer\Extension\Subtitle\Translate\SubtitleTranslate - LM Studio.as",
	[string]$LogPath = ""
)

$ErrorActionPreference = "Stop"

function Initialize-NativePathHelper {
	if (-not ("PotPlayerInstallerNativePath" -as [type])) {
		Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class PotPlayerInstallerNativePath {
	[DllImport("kernel32.dll", EntryPoint = "GetLongPathNameW", CharSet = CharSet.Unicode, SetLastError = true)]
	private static extern uint GetLongPathNameW(string lpszShortPath, StringBuilder lpszLongPath, uint cchBuffer);

	public static string TryGetLongPathName(string path) {
		if (string.IsNullOrEmpty(path)) {
			return path;
		}
		uint needed = GetLongPathNameW(path, null, 0);
		if (needed == 0) {
			return null;
		}
		StringBuilder sb = new StringBuilder((int)needed + 1);
		uint written = GetLongPathNameW(path, sb, (uint)sb.Capacity);
		if (written == 0 || written >= sb.Capacity) {
			return null;
		}
		return sb.ToString();
	}
}
"@
	}
}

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

function Get-ComparablePath {
	param(
		[string]$Path
	)

	if ([string]::IsNullOrWhiteSpace($Path)) {
		return ""
	}

	$full = Remove-TrailingDirectorySeparators -Path ([System.IO.Path]::GetFullPath($Path))
	if ($full.StartsWith("\\")) {
		return $full
	}

	Initialize-NativePathHelper

	$tailSegments = New-Object System.Collections.Generic.List[string]
	$cur = $full
	while (-not [string]::IsNullOrWhiteSpace($cur)) {
		$longCur = [PotPlayerInstallerNativePath]::TryGetLongPathName($cur)
		if (-not [string]::IsNullOrEmpty($longCur)) {
			$combined = $longCur
			for ($i = $tailSegments.Count - 1; $i -ge 0; $i--) {
				$combined = [System.IO.Path]::Combine($combined, $tailSegments[$i])
			}
			return Remove-TrailingDirectorySeparators -Path $combined
		}

		$leaf = [System.IO.Path]::GetFileName($cur)
		$parent = [System.IO.Path]::GetDirectoryName($cur)
		if ([string]::IsNullOrWhiteSpace($parent) -or [System.StringComparer]::OrdinalIgnoreCase.Equals($parent, $cur)) {
			break
		}
		$tailSegments.Add($leaf)
		$cur = $parent
	}

	return $full
}

function Test-UnresolvableDeviceAlias {
	param(
		[string]$Path
	)

	if ([string]::IsNullOrWhiteSpace($Path)) {
		return $false
	}

	$candidate = $Path.Trim()
	$candidate = $candidate.Replace('/', '\')
	if ($candidate -match '^(?:Microsoft\.PowerShell\.Core\\)?FileSystem::(.*)$') {
		$candidate = $Matches[1]
	}

	$hadDevicePrefix = $false
	while ($true) {
		if ($candidate.StartsWith('\\?\UNC\', [System.StringComparison]::OrdinalIgnoreCase) -or
			$candidate.StartsWith('\\.\UNC\', [System.StringComparison]::OrdinalIgnoreCase)) {
			return $false
		}
		if ($candidate.StartsWith('\\?\', [System.StringComparison]::OrdinalIgnoreCase) -or
			$candidate.StartsWith('\\.\', [System.StringComparison]::OrdinalIgnoreCase)) {
			$hadDevicePrefix = $true
			$remainder = $candidate.Substring(4)
			if ($remainder.StartsWith('Volume{', [System.StringComparison]::OrdinalIgnoreCase) -or
				$remainder.StartsWith('GLOBALROOT\', [System.StringComparison]::OrdinalIgnoreCase) -or
				$remainder.Equals('GLOBALROOT', [System.StringComparison]::OrdinalIgnoreCase)) {
				return $true
			}
			$candidate = $remainder
			continue
		}
		break
	}

	if ($hadDevicePrefix -and $candidate -notmatch '^[A-Za-z]:\\') {
		return $true
	}

	return $false
}

function Get-BestEffortCollisionPath {
	param(
		[string]$Path
	)

	if ([string]::IsNullOrWhiteSpace($Path)) {
		return ""
	}

	if (Test-UnresolvableDeviceAlias -Path $Path) {
		return ""
	}

	$candidate = $Path.Trim()
	$candidate = $candidate.Replace('/', '\')
	if ($candidate -match '^(?:Microsoft\.PowerShell\.Core\\)?FileSystem::(.*)$') {
		$candidate = $Matches[1]
	}

	while ($true) {
		if ($candidate.StartsWith('\\?\UNC\', [System.StringComparison]::OrdinalIgnoreCase) -or
			$candidate.StartsWith('\\.\UNC\', [System.StringComparison]::OrdinalIgnoreCase)) {
			return ""
		}
		if ($candidate.StartsWith('\\?\', [System.StringComparison]::OrdinalIgnoreCase) -or
			$candidate.StartsWith('\\.\', [System.StringComparison]::OrdinalIgnoreCase)) {
			$candidate = $candidate.Substring(4)
			continue
		}
		break
	}

	if ($candidate -match '^[A-Za-z0-9_.\-\\]+::') {
		return ""
	}

	if ($candidate -match '^[A-Za-z]:') {
		$adsIdx = $candidate.IndexOf(':', 2)
		if ($adsIdx -ge 0) {
			$candidate = $candidate.Substring(0, $adsIdx)
		}
	}
	elseif ($candidate -match '^([A-Za-z0-9_.-]+:\\)(.*)$') {
		$psDrivePrefix = $Matches[1]
		$psDriveRest = $Matches[2]
		$adsIdx = $psDriveRest.IndexOf(':')
		if ($adsIdx -ge 0) {
			$candidate = $psDrivePrefix + $psDriveRest.Substring(0, $adsIdx)
		}
	}
	else {
		$adsIdx = $candidate.IndexOf(':')
		if ($adsIdx -ge 0) {
			$candidate = $candidate.Substring(0, $adsIdx)
		}
	}

	$candidate = Remove-TrailingDirectorySeparators -Path $candidate
	if ([string]::IsNullOrWhiteSpace($candidate)) {
		return ""
	}

	if ($candidate.StartsWith("\\")) {
		return ""
	}

	$parts = $candidate.Split('\')
	for ($i = 0; $i -lt $parts.Length; $i++) {
		$part = $parts[$i]
		if ([string]::IsNullOrEmpty($part) -or $part -eq "." -or $part -eq "..") {
			continue
		}
		if ($i -eq 0 -and $part -match '^([A-Za-z]:)(.*)$') {
			$drivePrefix = $Matches[1]
			$rest = $Matches[2]
			if (-not [string]::IsNullOrEmpty($rest) -and $rest -ne "." -and $rest -ne "..") {
				$cleanedRest = $rest.TrimEnd('.', ' ')
				if (-not [string]::IsNullOrEmpty($cleanedRest)) {
					$parts[$i] = $drivePrefix + $cleanedRest
				}
			}
			continue
		}
		$cleaned = $part.TrimEnd('.', ' ')
		if (-not [string]::IsNullOrEmpty($cleaned)) {
			$parts[$i] = $cleaned
		}
	}
	$candidate = Remove-TrailingDirectorySeparators -Path ($parts -join '\')
	if ([string]::IsNullOrWhiteSpace($candidate) -or $candidate.StartsWith("\\")) {
		return ""
	}

	try {
		[System.Management.Automation.ProviderInfo]$provider = $null
		[System.Management.Automation.PSDriveInfo]$drive = $null
		$resolved = $null
		try {
			$resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($candidate, [ref]$provider, [ref]$drive)
		}
		catch {
			$resolved = $null
			$provider = $null
		}

		if ($null -ne $provider) {
			if ($provider.Name -ne "FileSystem") {
				return ""
			}
			if (-not [string]::IsNullOrWhiteSpace($resolved)) {
				if (Test-UnresolvableDeviceAlias -Path $resolved) {
					return ""
				}
				$normalizedResolved = $resolved.Replace('/', '\')
				while ($true) {
					if ($normalizedResolved.StartsWith('\\?\UNC\', [System.StringComparison]::OrdinalIgnoreCase) -or
						$normalizedResolved.StartsWith('\\.\UNC\', [System.StringComparison]::OrdinalIgnoreCase)) {
						return ""
					}
					if ($normalizedResolved.StartsWith('\\?\', [System.StringComparison]::OrdinalIgnoreCase) -or
						$normalizedResolved.StartsWith('\\.\', [System.StringComparison]::OrdinalIgnoreCase)) {
						$normalizedResolved = $normalizedResolved.Substring(4)
						continue
					}
					break
				}
				if ([string]::IsNullOrWhiteSpace($normalizedResolved) -or $normalizedResolved.StartsWith("\\")) {
					return ""
				}
				if (-not [System.IO.Path]::IsPathRooted($normalizedResolved)) {
					$cwd = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
					if (-not [string]::IsNullOrWhiteSpace($cwd)) {
						$normalizedResolved = [System.IO.Path]::Combine($cwd, $normalizedResolved)
					}
				}
				$full = [System.IO.Path]::GetFullPath($normalizedResolved)
				return Get-ComparablePath -Path (Remove-TrailingDirectorySeparators -Path $full)
			}
		}

		$fallback = $candidate
		if ($fallback -match '^(?:Microsoft\.PowerShell\.Core\\)?FileSystem::(.*)$') {
			$fallback = $Matches[1]
		}
		elseif ($fallback -match '^[A-Za-z0-9_.\-\\]+::') {
			return ""
		}
		$fallback = $fallback.Replace('/', '\')
		while ($true) {
			if ($fallback.StartsWith('\\?\UNC\', [System.StringComparison]::OrdinalIgnoreCase) -or
				$fallback.StartsWith('\\.\UNC\', [System.StringComparison]::OrdinalIgnoreCase)) {
				return ""
			}
			if ($fallback.StartsWith('\\?\', [System.StringComparison]::OrdinalIgnoreCase) -or
				$fallback.StartsWith('\\.\', [System.StringComparison]::OrdinalIgnoreCase)) {
				$fallback = $fallback.Substring(4)
				continue
			}
			break
		}
		$fallback = Remove-TrailingDirectorySeparators -Path $fallback
		if ([string]::IsNullOrWhiteSpace($fallback) -or $fallback.StartsWith("\\")) {
			return ""
		}

		if (-not [System.IO.Path]::IsPathRooted($fallback)) {
			$cwd = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
			if (-not [string]::IsNullOrWhiteSpace($cwd)) {
				$fallback = [System.IO.Path]::Combine($cwd, $fallback)
			}
		}
		$full = [System.IO.Path]::GetFullPath($fallback)
		return Get-ComparablePath -Path (Remove-TrailingDirectorySeparators -Path $full)
	}
	catch {
		return ""
	}
}

function Write-InstallLog {
	param(
		[string]$Path,
		[string[]]$Lines
	)

	try {
		Assert-NoReparsePoint -Path $Path -Name "Log path"

		if (Test-Path -LiteralPath $Path -PathType Container) {
			throw "Log path is a directory, expected a file path: $Path"
		}

		if (Test-Path -LiteralPath $Path -PathType Leaf) {
			$attrs = [System.IO.File]::GetAttributes($Path)
			$blockedMask = [System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System -bor [System.IO.FileAttributes]::ReparsePoint
			if (($attrs -band $blockedMask) -ne 0) {
				throw "Refusing to overwrite protected log file ($attrs): $Path"
			}
		}

		$logDir = [System.IO.Path]::GetDirectoryName($Path)
		if (-not [string]::IsNullOrWhiteSpace($logDir) -and -not (Test-Path -LiteralPath $logDir -PathType Container)) {
			[System.IO.Directory]::CreateDirectory($logDir) | Out-Null
		}

		Set-Content -LiteralPath $Path -Value $Lines -Encoding UTF8
	}
	catch {
		Write-Warning "Failed to write install log '$Path': $($_.Exception.Message)"
	}
}

$canWriteLog = $false

try {
	if ([string]::IsNullOrWhiteSpace($LogPath)) {
		$LogPath = Resolve-FileSystemPath -Path (Join-Path -Path $PSScriptRoot -ChildPath "install_lmstudio_translator.log") -Name "Log path"
	}
	else {
		$trimmedLogPath = $LogPath.Trim()
		if ($trimmedLogPath.EndsWith("\") -or $trimmedLogPath.EndsWith("/")) {
			throw "Log path is a directory, expected a file path: $LogPath"
		}
		$LogPath = Resolve-FileSystemPath -Path $trimmedLogPath -Name "Log path"
	}

	if (Test-Path -LiteralPath $LogPath -PathType Container) {
		throw "Log path is a directory, expected a file path: $LogPath"
	}

	Assert-NoFileAncestor -Path $LogPath -Name "Log path"
	Assert-NoReparsePoint -Path $LogPath -Name "Log path"
	$comparableLogPath = Get-ComparablePath -Path $LogPath

	$rawSourcePath = if ([string]::IsNullOrWhiteSpace($SourcePath)) { Join-Path -Path $PSScriptRoot -ChildPath "SubtitleTranslate - LM Studio.as" } else { $SourcePath }
	$rawDestinationPath = $DestinationPath
	$sourceError = $null
	$destinationError = $null
	$resolvedSourcePath = ""
	$resolvedDestinationPath = ""

	try {
		if ([string]::IsNullOrWhiteSpace($SourcePath)) {
			$resolvedSourcePath = Resolve-FileSystemPath -Path $rawSourcePath -Name "Source path"
		}
		else {
			$trimmedSourcePath = $SourcePath.Trim()
			if ($trimmedSourcePath.EndsWith("\") -or $trimmedSourcePath.EndsWith("/")) {
				throw "Source path is a directory, expected a file path: $SourcePath"
			}
			$resolvedSourcePath = Resolve-FileSystemPath -Path $trimmedSourcePath -Name "Source path"
		}
	}
	catch {
		$sourceError = $_.Exception.Message
	}

	try {
		if ([string]::IsNullOrWhiteSpace($DestinationPath)) {
			throw "Destination path must not be empty."
		}
		$trimmedDestinationPath = $DestinationPath.Trim()
		if ($trimmedDestinationPath.EndsWith("\") -or $trimmedDestinationPath.EndsWith("/")) {
			throw "Destination path is a directory, expected a file path: $DestinationPath"
		}
		$resolvedDestinationPath = Resolve-FileSystemPath -Path $trimmedDestinationPath -Name "Destination path"
	}
	catch {
		$destinationError = $_.Exception.Message
	}

	$sourceCollisionCandidate = if (-not [string]::IsNullOrWhiteSpace($resolvedSourcePath)) { Get-ComparablePath -Path $resolvedSourcePath } else { Get-BestEffortCollisionPath -Path $rawSourcePath }
	$destinationCollisionCandidate = if (-not [string]::IsNullOrWhiteSpace($resolvedDestinationPath)) { Get-ComparablePath -Path $resolvedDestinationPath } else { Get-BestEffortCollisionPath -Path $rawDestinationPath }

	if (-not [string]::IsNullOrWhiteSpace($sourceCollisionCandidate) -and [System.StringComparer]::OrdinalIgnoreCase.Equals($comparableLogPath, $sourceCollisionCandidate)) {
		$canWriteLog = $false
		throw "Log path and source path must not refer to the same file: $LogPath"
	}

	if (-not [string]::IsNullOrWhiteSpace($destinationCollisionCandidate) -and [System.StringComparer]::OrdinalIgnoreCase.Equals($comparableLogPath, $destinationCollisionCandidate)) {
		$canWriteLog = $false
		throw "Log path and destination path must not refer to the same file: $LogPath"
	}

	if (($null -ne $sourceError -and (Test-UnresolvableDeviceAlias -Path $rawSourcePath)) -or
		($null -ne $destinationError -and (Test-UnresolvableDeviceAlias -Path $rawDestinationPath))) {
		$canWriteLog = $false
	}
	else {
		$canWriteLog = $true
	}

	if ($null -ne $sourceError) {
		throw $sourceError
	}

	if ($null -ne $destinationError) {
		throw $destinationError
	}

	$SourcePath = $resolvedSourcePath
	$DestinationPath = $resolvedDestinationPath

	Assert-NoReparsePoint -Path $SourcePath -Name "Source path"
	$comparableSourcePath = Get-ComparablePath -Path $SourcePath

	if ([System.IO.Path]::GetExtension($DestinationPath) -ine ".as") {
		throw "Destination path must have a .as extension: $DestinationPath"
	}

	Assert-NoFileAncestor -Path $DestinationPath -Name "Destination path"
	Assert-NoReparsePoint -Path $DestinationPath -Name "Destination path"
	$comparableDestinationPath = Get-ComparablePath -Path $DestinationPath

	if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
		throw "Source file not found: $SourcePath"
	}

	$sourceAttrs = [System.IO.File]::GetAttributes($SourcePath)
	if ((($sourceAttrs -band [System.IO.FileAttributes]::Hidden) -ne 0) -or (($sourceAttrs -band [System.IO.FileAttributes]::System) -ne 0)) {
		throw "Refusing to read Hidden or System source file: $SourcePath"
	}

	if (Test-Path -LiteralPath $DestinationPath -PathType Container) {
		throw "Destination path is a directory, expected a file path: $DestinationPath"
	}

	$destinationDir = [System.IO.Path]::GetDirectoryName($DestinationPath)
	if ([string]::IsNullOrWhiteSpace($destinationDir) -or -not (Test-Path -LiteralPath $destinationDir -PathType Container)) {
		throw "Destination directory not found: $destinationDir"
	}

	if ([System.StringComparer]::OrdinalIgnoreCase.Equals($comparableSourcePath, $comparableDestinationPath)) {
		throw "Source and destination paths refer to the same file: $DestinationPath"
	}

	if (Test-Path -LiteralPath $DestinationPath -PathType Leaf) {
		$destAttrsInitial = [System.IO.File]::GetAttributes($DestinationPath)
		if ((($destAttrsInitial -band [System.IO.FileAttributes]::Hidden) -ne 0) -or (($destAttrsInitial -band [System.IO.FileAttributes]::System) -ne 0)) {
			throw "Refusing to overwrite Hidden or System destination file: $DestinationPath"
		}
	}

	$sourceHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $SourcePath).Hash
	$tempPath = "$DestinationPath.tmp-codex-$([guid]::NewGuid().ToString('N'))"
	$backupPath = "$DestinationPath.bak-codex-$((Get-Date).ToString('yyyyMMdd-HHmmssfff'))-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
	$backup = $null
	$installedHash = $null

	try {
		[System.IO.File]::Copy($SourcePath, $tempPath, $false)
		$tempAttrs = [System.IO.File]::GetAttributes($tempPath)
		if (($tempAttrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
			[System.IO.File]::SetAttributes($tempPath, ($tempAttrs -band (-bnot [System.IO.FileAttributes]::ReadOnly)))
		}

		$tempHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $tempPath).Hash
		if (-not [System.StringComparer]::OrdinalIgnoreCase.Equals($tempHash, $sourceHash)) {
			throw "Staged file SHA-256 verification failed: expected $sourceHash, got $tempHash."
		}

		if (Test-Path -LiteralPath $DestinationPath -PathType Leaf) {
			Assert-NoReparsePoint -Path $DestinationPath -Name "Destination path"
			$destAttrs = [System.IO.File]::GetAttributes($DestinationPath)
			if ((($destAttrs -band [System.IO.FileAttributes]::Hidden) -ne 0) -or (($destAttrs -band [System.IO.FileAttributes]::System) -ne 0)) {
				throw "Refusing to overwrite Hidden or System destination file: $DestinationPath"
			}
			$clearedReadOnly = $false
			if (($destAttrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
				[System.IO.File]::SetAttributes($DestinationPath, ($destAttrs -band (-bnot [System.IO.FileAttributes]::ReadOnly)))
				$clearedReadOnly = $true
			}

			try {
				[System.IO.File]::Replace($tempPath, $DestinationPath, $backupPath)
				$tempPath = ""
			}
			catch {
				if ($clearedReadOnly) {
					try { [System.IO.File]::SetAttributes($DestinationPath, $destAttrs) } catch {}
				}
				throw
			}

			try {
				$installedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $DestinationPath).Hash
				if (-not [System.StringComparer]::OrdinalIgnoreCase.Equals($installedHash, $sourceHash)) {
					throw "Post-install SHA-256 verification failed: expected $sourceHash, got $installedHash."
				}
			}
			catch {
				$verifyError = $_.Exception.Message
				try {
					Assert-NoReparsePoint -Path $DestinationPath -Name "Destination path"
					if (Test-Path -LiteralPath $DestinationPath -PathType Leaf) {
						$rollbackDestAttrs = [System.IO.File]::GetAttributes($DestinationPath)
						if ((($rollbackDestAttrs -band [System.IO.FileAttributes]::Hidden) -ne 0) -or (($rollbackDestAttrs -band [System.IO.FileAttributes]::System) -ne 0)) {
							throw "Refusing to overwrite Hidden or System destination file during rollback: $DestinationPath"
						}
						if (($rollbackDestAttrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
							[System.IO.File]::SetAttributes($DestinationPath, ($rollbackDestAttrs -band (-bnot [System.IO.FileAttributes]::ReadOnly)))
						}
					}
					[System.IO.File]::Copy($backupPath, $DestinationPath, $true)
					if ($clearedReadOnly) {
						[System.IO.File]::SetAttributes($DestinationPath, $destAttrs)
					}
				}
				catch {
					throw "Install failed: $verifyError Rollback also failed: $($_.Exception.Message)"
				}
				throw "Install failed and the previous state was restored from ${backupPath}: $verifyError"
			}

			$backup = Get-Item -LiteralPath $backupPath -Force
		}
		else {
			[System.IO.File]::Move($tempPath, $DestinationPath)
			$tempPath = ""

			try {
				$installedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $DestinationPath).Hash
				if (-not [System.StringComparer]::OrdinalIgnoreCase.Equals($installedHash, $sourceHash)) {
					throw "Post-install SHA-256 verification failed: expected $sourceHash, got $installedHash."
				}
			}
			catch {
				$verifyError = $_.Exception.Message
				try {
					if (Test-Path -LiteralPath $DestinationPath -PathType Leaf) {
						Remove-Item -LiteralPath $DestinationPath -Force
					}
				}
				catch {
					throw "Install failed: $verifyError Rollback also failed: $($_.Exception.Message)"
				}
				throw "Install failed and the unverified destination file was removed: $verifyError"
			}
		}
	}
	finally {
		if (-not [string]::IsNullOrWhiteSpace($tempPath) -and (Test-Path -LiteralPath $tempPath -PathType Leaf)) {
			Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
		}
	}

	$installed = Get-Item -LiteralPath $DestinationPath -Force
	$lines = @(
		"OK",
		"Installed=$($installed.FullName)",
		"InstalledLength=$($installed.Length)",
		"InstalledLastWriteTime=$($installed.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))",
		"SourceHash=$sourceHash",
		"InstalledHash=$installedHash"
	)

	if ($null -ne $backup) {
		$lines += @(
			"Backup=$($backup.FullName)",
			"BackupPath=$($backup.FullName)",
			"BackupLength=$($backup.Length)",
			"BackupLastWriteTime=$($backup.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))"
		)
	}
	else {
		$lines += "Backup=None"
	}

	Write-InstallLog -Path $LogPath -Lines $lines
	Write-Output ($lines -join [Environment]::NewLine)
	exit 0
}
catch {
	$originalError = $_
	$lines = @(
		"ERROR",
		$originalError.Exception.Message
	)

	if ($canWriteLog) {
		Write-InstallLog -Path $LogPath -Lines $lines
	}

	Write-Error $originalError
	exit 1
}
