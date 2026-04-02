# UDP CLI: multi-endpoint config and send
# Usage: testUDP.ps1 <subcommand> [args...]
#   newApp <name> [ip[:port]] ... [--] [msg1] [msg2] ...
#   setIP <name> <ip[:port]> [ip2[:port]] ...
#   addIP <name> <ip[:port]> [ip2[:port]] ...
#   removeIP <name> <ip> [ip2] ...
#   list [name]
#   send <name> [msg] [--once <ip[:port]>]
# Uses $args only so that "--" is passed through as a literal.

$DefaultPort = 48712
$ConfigFileName = "apps.json"

function Get-ConfigPath {
	$dir = $env:UDP_CONFIG_DIR
	if (-not $dir) {
		$dir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.PSCommandPath }
	}
	Join-Path $dir $ConfigFileName
}

# Parse process command line for args after -File <script.ps1> (fallback when $args is empty in some hosts).
function Get-CommandLineScriptArgs {
	$cl = [Environment]::GetCommandLineArgs()
	$i = 0
	while ($i -lt $cl.Count) {
		if (($cl[$i] -eq '-File' -or $cl[$i] -eq '-Command') -and ($i + 1) -lt $cl.Count) {
			$i += 2
			if ($i -lt $cl.Count) { return @($cl[$i..($cl.Count - 1)]) }
			return @()
		}
		$i++
	}
	return @()
}

function Get-Config {
	$path = Get-ConfigPath
	if (-not (Test-Path $path)) {
		return @{}
	}
	$json = Get-Content -Raw -Encoding UTF8 $path
	if (-not $json) { return @{} }
	try {
		$obj = $json | ConvertFrom-Json
		# ConvertTo-Json/ConvertFrom-Json use PSCustomObject; we need hashtables for easy edit
		$result = @{}
		$obj.PSObject.Properties | ForEach-Object {
			$app = @{ endpoints = @(); messages = @() }
			if ($_.Value.endpoints) { $app.endpoints = @($_.Value.endpoints) }
			if ($_.Value.messages) { $app.messages = @($_.Value.messages) }
			$result[$_.Name] = $app
		}
		return $result
	} catch {
		return @{}
	}
}

function Set-Config($config) {
	$path = Get-ConfigPath
	$obj = @{}
	$config.GetEnumerator() | ForEach-Object {
		$obj[$_.Key] = @{ endpoints = $_.Value.endpoints; messages = $_.Value.messages }
	}
	$json = $obj | ConvertTo-Json -Depth 3
	Set-Content -Path $path -Value $json -Encoding UTF8 -NoNewline
}

# Normalize "ip" or "ip:port" to "ip:port" (default port if omitted)
function Normalize-Endpoint($arg) {
	if ($arg -match '^([^:]+):(\d+)$') {
		return $arg
	}
	return "${arg}:$DefaultPort"
}

# Parse "ip:port" into (host, port)
function Parse-Endpoint($endpoint) {
	if ($endpoint -match '^([^:]+):(\d+)$') {
		return @{ host = $Matches[1]; port = [int]$Matches[2] }
	}
	return @{ host = $endpoint; port = $DefaultPort }
}

# Return true if endpoint string matches ip (port ignored)
function EndpointMatchesIP($endpoint, $ip) {
	$parsed = Parse-Endpoint $endpoint
	$parsedIp = if ($ip -match '^([^:]+)') { $Matches[1] } else { $ip }
	return $parsed.host -eq $parsedIp
}

function Send-UDP($remoteHost, $port, $message) {
	$bytes = [System.Text.Encoding]::UTF8.GetBytes($message)
	$u = New-Object System.Net.Sockets.UdpClient
	try {
		[void]$u.Send($bytes, $bytes.Length, $remoteHost, $port)
	} finally {
		$u.Close()
	}
}

# --- Subcommands ---

function Invoke-NewApp([string[]] $cmdArgs) {
	if (-not $cmdArgs -or $cmdArgs.Count -eq 0) { Write-Error "newApp requires <name>"; exit 1 }
	$name = $cmdArgs[0]
	$endpoints = @()
	$messages = @()
	$i = 1
	$afterDash = $false
	while ($i -lt $cmdArgs.Count) {
		if ($cmdArgs[$i] -eq '--') {
			$afterDash = $true
			$i++
			continue
		}
		if ($afterDash) {
			$messages += $cmdArgs[$i]
		} else {
			# Treat as endpoint (ip or ip:port)
			$endpoints += Normalize-Endpoint $cmdArgs[$i]
		}
		$i++
	}
	$config = Get-Config
	$config[$name] = @{ endpoints = $endpoints; messages = $messages }
	Set-Config $config
	Write-Host "Created app '$name' with $($endpoints.Count) endpoint(s)"
}

function Invoke-SetIP([string[]] $cmdArgs) {
	if (-not $cmdArgs -or $cmdArgs.Count -lt 2) { Write-Error "setIP requires <name> and at least one <ip[:port]>"; exit 1 }
	$name = $cmdArgs[0]
	$endpoints = @()
	for ($i = 1; $i -lt $cmdArgs.Count; $i++) {
		$endpoints += Normalize-Endpoint $cmdArgs[$i]
	}
	$config = Get-Config
	if (-not $config[$name]) {
		$config[$name] = @{ endpoints = @(); messages = @() }
	}
	$config[$name].endpoints = $endpoints
	Set-Config $config
	Write-Host "Set $($endpoints.Count) endpoint(s) for '$name'"
}

function Invoke-AddIP([string[]] $cmdArgs) {
	if (-not $cmdArgs -or $cmdArgs.Count -lt 2) { Write-Error "addIP requires <name> and at least one <ip[:port]>"; exit 1 }
	$name = $cmdArgs[0]
	$config = Get-Config
	if (-not $config[$name]) {
		$config[$name] = @{ endpoints = @(); messages = @() }
	}
	for ($i = 1; $i -lt $cmdArgs.Count; $i++) {
		$config[$name].endpoints += Normalize-Endpoint $cmdArgs[$i]
	}
	Set-Config $config
	Write-Host "Added endpoint(s) for '$name'; total $($config[$name].endpoints.Count)"
}

function Invoke-RemoveIP([string[]] $cmdArgs) {
	if (-not $cmdArgs -or $cmdArgs.Count -lt 2) { Write-Error "removeIP requires <name> and at least one <ip>"; exit 1 }
	$name = $cmdArgs[0]
	$toRemove = @()
	for ($i = 1; $i -lt $cmdArgs.Count; $i++) { $toRemove += $cmdArgs[$i] }
	$config = Get-Config
	if (-not $config[$name]) {
		Write-Host "App '$name' not found"; return
	}
	$newEndpoints = @($config[$name].endpoints | Where-Object {
		$ep = $_
		$keep = $true
		foreach ($ip in $toRemove) {
			if (EndpointMatchesIP $ep $ip) { $keep = $false; break }
		}
		$keep
	})
	$config[$name].endpoints = $newEndpoints
	Set-Config $config
	Write-Host "Removed endpoint(s) for '$name'; remaining $($newEndpoints.Count)"
}

function Invoke-List([string[]] $cmdArgs) {
	$config = Get-Config
	if ($cmdArgs -and $cmdArgs.Count -ge 1) {
		$name = $cmdArgs[0]
		if (-not $config[$name]) {
			Write-Error "App '$name' not found"; exit 1
		}
		Write-Host "App: $name"
		Write-Host "  endpoints: $($config[$name].endpoints -join ', ')"
		if ($config[$name].messages.Count -gt 0) {
			Write-Host "  messages: $($config[$name].messages -join ', ')"
		}
	} else {
		if ($config.Count -eq 0) {
			Write-Host "(no apps)"
			return
		}
		$config.GetEnumerator() | ForEach-Object {
			Write-Host "$($_.Key): $($_.Value.endpoints -join ', ')"
		}
	}
}

function Invoke-Send([string[]] $cmdArgs) {
	if (-not $cmdArgs -or $cmdArgs.Count -eq 0) { Write-Error "send requires <name>"; exit 1 }
	$name = $cmdArgs[0]
	$msg = $null
	$once = $null
	$i = 1
	while ($i -lt $cmdArgs.Count) {
		if ($cmdArgs[$i] -eq '--once') {
			$i++
			if ($i -lt $cmdArgs.Count) {
				$once = Normalize-Endpoint $cmdArgs[$i]
				$i++
			}
			continue
		}
		if ($null -eq $msg) {
			$msg = $cmdArgs[$i]
		}
		$i++
	}

	$config = Get-Config
	if (-not $config[$name]) {
		Write-Error "App '$name' not found"; exit 1
	}
	$endpointsToUse = if ($once) { @($once) } else { @($config[$name].endpoints) }
	if ($endpointsToUse.Count -eq 0) {
		Write-Error "No endpoints for '$name'"; exit 1
	}
	if ($null -eq $msg -and $config[$name].messages.Count -gt 0) {
		$msg = $config[$name].messages[0]
	}
	if (-not $msg) {
		Write-Error "send requires a message or default messages for app '$name'"; exit 1
	}

	$bytes = [System.Text.Encoding]::UTF8.GetBytes($msg)
	foreach ($ep in $endpointsToUse) {
		$p = Parse-Endpoint $ep
		Send-UDP $p.host $p.port $msg
		Write-Host "Sent '$msg' to $($p.host):$($p.port)"
	}
}

# --- Main ---
# Prefer $args (e.g. pwsh -File script.ps1 a b c); fallback to process command line when $args is empty.
$allArgs = @($args)
if ($allArgs.Count -eq 0) {
	$allArgs = Get-CommandLineScriptArgs
}
$firstArg = if ($allArgs.Count -gt 0) { $allArgs[0] } else { $null }
$sub = if ($firstArg) { $firstArg.ToString().ToLower() } else { $null }
$remaining = if ($allArgs.Count -gt 1) { @($allArgs[1..($allArgs.Count - 1)]) } else { @() }
if ($env:TESTUDP_DEBUG) {
	$logDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.PSCommandPath }
	$logPath = Join-Path $logDir 'testUDP-args.log'
	"allArgs=$($allArgs.Count) remaining=$($remaining.Count) first=$firstArg" | Set-Content -Path $logPath
}
if (-not $sub) {
	Write-Host "Usage: testUDP.ps1 <subcommand> [args...]"
	Write-Host "  newApp <name> [ip[:port]] ... [--] [msg1] [msg2] ..."
	Write-Host "  setIP <name> <ip[:port]> [ip2[:port]] ..."
	Write-Host "  addIP <name> <ip[:port]> [ip2[:port]] ..."
	Write-Host "  removeIP <name> <ip> [ip2] ..."
	Write-Host "  list [name]"
	Write-Host "  send <name> [msg] [--once <ip[:port]>]"
	exit 0
}

switch ($sub) {
	'newapp'   { Invoke-NewApp $remaining }
	'setip'    { Invoke-SetIP $remaining }
	'addip'    { Invoke-AddIP $remaining }
	'removeip' { Invoke-RemoveIP $remaining }
	'list'     { Invoke-List $remaining }
	'send'     { Invoke-Send $remaining }
	default    { Write-Error "Unknown subcommand: $firstArg"; exit 1 }
}
