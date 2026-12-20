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
	[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
	private static extern uint GetLongPathName(string lpszShortPath, StringBuilder lpszLongPath, uint cchBuffer);

	public static string TryGetLongPathName(string path) {
		if (string.IsNullOrEmpty(path)) {
			return path;
		}
		uint needed = GetLongPathName(path, null, 0);
		if (needed == 0) {
			return null;
		}
		StringBuilder sb = new StringBuilder((int)needed + 1);
		uint written = GetLongPathName(path, sb, (uint)sb.Capacity);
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
		if ($i -eq 0 -and $segment -match '^[A-Za-z]:$') {
			continue
		}
		if ($segment -eq "." -or $segment -eq "..") {
			continue
		}
		if ($segment.EndsWith(".") -or $segment.EndsWith(" ")) {
			throw "$Name contains a path segment ending with a dot or space: $OriginalPath"
		}
		if ($segment -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$') {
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

function Get-ComparablePath {
	param(
		[string]$Path
	)

	$full = Remove-TrailingDirectorySeparators -Path ([System.IO.Path]::GetFullPath($Path))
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

	$logParent = [System.IO.Path]::GetDirectoryName($LogPath)
	if (-not [string]::IsNullOrWhiteSpace($logParent) -and (Test-Path -LiteralPath $logParent -PathType Leaf)) {
		throw "Log parent path points to an existing file: $logParent"
	}

	Assert-NoReparsePoint -Path $LogPath -Name "Log path"
	$comparableLogPath = Get-ComparablePath -Path $LogPath

	$canWriteLog = $true

	if ([string]::IsNullOrWhiteSpace($SourcePath)) {
		$SourcePath = Resolve-FileSystemPath -Path (Join-Path -Path $PSScriptRoot -ChildPath "SubtitleTranslate - LM Studio.as") -Name "Source path"
	}
	else {
		$trimmedSourcePath = $SourcePath.Trim()
		if ($trimmedSourcePath.EndsWith("\") -or $trimmedSourcePath.EndsWith("/")) {
			throw "Source path is a directory, expected a file path: $SourcePath"
		}
		$SourcePath = Resolve-FileSystemPath -Path $trimmedSourcePath -Name "Source path"
	}

	Assert-NoReparsePoint -Path $SourcePath -Name "Source path"
	$comparableSourcePath = Get-ComparablePath -Path $SourcePath

	if ([System.StringComparer]::OrdinalIgnoreCase.Equals($comparableLogPath, $comparableSourcePath)) {
		$canWriteLog = $false
		throw "Log path and source path must not refer to the same file: $LogPath"
	}

	if ([string]::IsNullOrWhiteSpace($DestinationPath)) {
		throw "Destination path must not be empty."
	}

	$trimmedDestinationPath = $DestinationPath.Trim()
	if ($trimmedDestinationPath.EndsWith("\") -or $trimmedDestinationPath.EndsWith("/")) {
		throw "Destination path is a directory, expected a file path: $DestinationPath"
	}

	$DestinationPath = Resolve-FileSystemPath -Path $trimmedDestinationPath -Name "Destination path"

	if ([System.IO.Path]::GetExtension($DestinationPath) -ine ".as") {
		throw "Destination path must have a .as extension: $DestinationPath"
	}

	Assert-NoReparsePoint -Path $DestinationPath -Name "Destination path"
	$comparableDestinationPath = Get-ComparablePath -Path $DestinationPath

	if ([System.StringComparer]::OrdinalIgnoreCase.Equals($comparableLogPath, $comparableDestinationPath)) {
		$canWriteLog = $false
		throw "Log path and destination path must not refer to the same file: $LogPath"
	}

	if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
		throw "Source file not found: $SourcePath"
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

	$sourceHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $SourcePath).Hash
	$tempPath = "$DestinationPath.tmp-codex-$([guid]::NewGuid().ToString('N'))"
	$backupPath = "$DestinationPath.bak-codex-$((Get-Date).ToString('yyyyMMdd-HHmmssfff'))-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
	$backup = $null
	$installedHash = $null

	try {
		[System.IO.File]::Copy($SourcePath, $tempPath, $false)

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
			}
			catch {
				if ($clearedReadOnly) {
					try { [System.IO.File]::SetAttributes($DestinationPath, $destAttrs) } catch {}
				}
				throw
			}
			$backup = Get-Item -LiteralPath $backupPath

			$installedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $DestinationPath).Hash
			if (-not [System.StringComparer]::OrdinalIgnoreCase.Equals($installedHash, $sourceHash)) {
				try {
					[System.IO.File]::Copy($backupPath, $DestinationPath, $true)
				}
				catch {
					throw "Post-install SHA-256 mismatch (expected $sourceHash, got $installedHash) and rollback failed: $($_.Exception.Message)"
				}
				throw "Post-install SHA-256 verification failed (expected $sourceHash, got $installedHash); rolled back from $backupPath."
			}
		}
		else {
			[System.IO.File]::Move($tempPath, $DestinationPath)

			$installedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $DestinationPath).Hash
			if (-not [System.StringComparer]::OrdinalIgnoreCase.Equals($installedHash, $sourceHash)) {
				Remove-Item -LiteralPath $DestinationPath -Force -ErrorAction SilentlyContinue
				throw "Post-install SHA-256 verification failed (expected $sourceHash, got $installedHash); removed unverified destination file."
			}
		}
	}
	finally {
		if (Test-Path -LiteralPath $tempPath -PathType Leaf) {
			Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
		}
	}

	$installed = Get-Item -LiteralPath $DestinationPath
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
