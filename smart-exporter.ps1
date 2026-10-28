Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$smartctl = 'C:\Development\toolchains\scoop\shims\smartctl.exe'
$out = 'C:\Development\monitoring\textfile\smart.prom'
$lines = [System.Collections.Generic.List[string]]::new()
$scan = & $smartctl --scan
foreach ($row in $scan) {
    if ($row -notmatch '^(\S+)\s+-d\s+(\S+)') { continue }
    $dev = $Matches[1]; $type = $Matches[2]
    $tmp = [IO.Path]::GetTempFileName()
    $p = Start-Process $smartctl -ArgumentList '-j','-a','-d',$type,$dev -NoNewWindow -PassThru -RedirectStandardOutput $tmp
    if (-not $p.WaitForExit(15000)) { $p.Kill(); $p.WaitForExit(); Remove-Item $tmp -ErrorAction SilentlyContinue; $lines.Add("smart_scan_timeout{device=""$dev""} 1"); continue }
    try { $j = Get-Content -Raw $tmp | ConvertFrom-Json } catch { continue } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
    if (-not $j.PSObject.Properties['model_name']) { continue }
    $l = 'device="{0}",model="{1}",serial="{2}"' -f $dev, $j.model_name, $(if ($j.PSObject.Properties['serial_number']) { $j.serial_number } else { '' })
    if ($j.PSObject.Properties['smart_status']) { $lines.Add("smart_healthy{$l} $([int]$j.smart_status.passed)") }
    if ($j.PSObject.Properties['temperature']) { $lines.Add("smart_temperature_celsius{$l} $($j.temperature.current)") }
    if ($j.PSObject.Properties['power_on_time']) { $lines.Add("smart_power_on_hours{$l} $($j.power_on_time.hours)") }
    if ($j.PSObject.Properties['nvme_smart_health_information_log']) {
        $n = $j.nvme_smart_health_information_log
        $lines.Add("smart_nvme_percentage_used{$l} $($n.percentage_used)")
        $lines.Add("smart_nvme_available_spare_percent{$l} $($n.available_spare)")
        $lines.Add("smart_nvme_media_errors{$l} $($n.media_errors)")
        $lines.Add("smart_nvme_critical_warning{$l} $($n.critical_warning)")
        $lines.Add("smart_nvme_data_units_written{$l} $($n.data_units_written)")
    }
    if ($j.PSObject.Properties['ata_smart_attributes']) {
        foreach ($a in $j.ata_smart_attributes.table) {
            $name = switch ($a.id) { 5 {'reallocated_sectors'} 187 {'reported_uncorrectable'} 197 {'current_pending_sectors'} 198 {'offline_uncorrectable'} 199 {'udma_crc_errors'} default {$null} }
            if ($name) { $lines.Add("smart_ata_${name}{$l} $($a.raw.value)") }
        }
    }
}
$lines.Add("smart_exporter_last_run_timestamp_seconds $([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())")
Set-Content -Path "$out.tmp" -Value $lines -Encoding ascii
Move-Item "$out.tmp" $out -Force
