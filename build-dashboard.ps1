Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$out = Join-Path $PSScriptRoot 'grafana\dashboards\system-overview.json'
$ds = [ordered]@{ type = 'prometheus'; uid = 'prometheus' }
$script:id = 0
$script:y = 0
$script:x = 0
$script:rowH = 0
$panels = [System.Collections.Generic.List[object]]::new()

function Th($steps) { [ordered]@{ mode = 'absolute'; steps = @($steps | % { [ordered]@{ color = $_[0]; value = $_[1] } }) } }
$GY = Th @(@('green', $null), @('yellow', 0.7), @('red', 0.9))
$LOWBAD = Th @(@('red', $null), @('yellow', 0.10), @('green', 0.15))
$TEMP = Th @(@('green', $null), @('yellow', 70), @('red', 80))

function Tg($expr, $legend = '', $instant = $false, $table = $false) {
    $t = [ordered]@{ refId = ''; datasource = $ds; expr = $expr; legendFormat = $legend; instant = $instant; range = -not $instant }
    if ($table) { $t.format = 'table' }
    $t
}
function SetRefs($targets) { $i = 0; foreach ($t in $targets) { $t.refId = [string][char](65 + $i++) }; , @($targets) }

function Place($p, $w, $h) {
    if ($script:x + $w -gt 24) { $script:y += $script:rowH; $script:x = 0; $script:rowH = 0 }
    $script:id++
    $p.id = $script:id
    $p.gridPos = [ordered]@{ h = $h; w = $w; x = $script:x; y = $script:y }
    $script:x += $w
    if ($h -gt $script:rowH) { $script:rowH = $h }
    $panels.Add($p)
}
function Row($title) {
    $script:y += $script:rowH; $script:x = 0; $script:rowH = 0
    $script:id++
    $panels.Add([ordered]@{ id = $script:id; type = 'row'; title = $title; collapsed = $false; gridPos = [ordered]@{ h = 1; w = 24; x = 0; y = $script:y }; panels = @() })
    $script:y += 1
}

function Stat($title, $desc, $expr, $unit, $thr, $w = 3, $min = $null, $max = $null, $mappings = @(), $dec = $null) {
    $d = [ordered]@{ unit = $unit; thresholds = $thr; mappings = @($mappings) }
    if ($null -ne $min) { $d.min = $min }; if ($null -ne $max) { $d.max = $max }; if ($null -ne $dec) { $d.decimals = $dec }
    Place ([ordered]@{ type = 'stat'; title = $title; description = $desc; datasource = $ds
            fieldConfig = [ordered]@{ defaults = $d; overrides = @() }
            options = [ordered]@{ colorMode = 'background'; graphMode = 'area'; justifyMode = 'auto'; textMode = 'value'; reduceOptions = [ordered]@{ calcs = @('lastNotNull'); fields = ''; values = $false } }
            targets = (SetRefs @(Tg $expr '' $false)) }) $w 4
}

function TS($title, $desc, $targets, $unit, $w = 12, $h = 8, $o = @{}) {
    $c = [ordered]@{ drawStyle = 'line'; lineWidth = 1; fillOpacity = 12; gradientMode = 'opacity'; showPoints = 'never'; spanNulls = $true; lineInterpolation = 'smooth'; axisSoftMin = 0 }
    if ($o['stack'])  { $c.stacking = [ordered]@{ mode = 'normal'; group = 'A' }; $c.fillOpacity = 35 }
    if ($o['line'])  { $c.thresholdsStyle = [ordered]@{ mode = 'line' } }
    $d = [ordered]@{ unit = $unit; custom = $c; color = [ordered]@{ mode = 'palette-classic' } }
    if ($null -ne $o['min'])  { $d.min = $o['min'] }; if ($null -ne $o['max'])  { $d.max = $o['max'] }
    if ($o['thr'])  { $d.thresholds = $o['thr'] }
    $ov = @(); if ($o['overrides'])  { $ov = @($o['overrides'])  }
    $leg = [ordered]@{ displayMode = 'table'; placement = 'bottom'; showLegend = $true; calcs = @('lastNotNull', 'mean', 'max') }
    if ($o['legendList'])  { $leg.displayMode = 'list'; $leg.calcs = @() }
    Place ([ordered]@{ type = 'timeseries'; title = $title; description = $desc; datasource = $ds
            fieldConfig = [ordered]@{ defaults = $d; overrides = $ov }
            options = [ordered]@{ legend = $leg; tooltip = [ordered]@{ mode = 'multi'; sort = 'desc' } }
            targets = (SetRefs $targets) }) $w $h
}

function Bar($title, $desc, $expr, $legend, $unit, $thr, $w = 6, $h = 8, $min = 0, $max = $null) {
    $d = [ordered]@{ unit = $unit; thresholds = $thr; min = $min }
    if ($null -ne $max) { $d.max = $max }
    Place ([ordered]@{ type = 'bargauge'; title = $title; description = $desc; datasource = $ds
            fieldConfig = [ordered]@{ defaults = $d; overrides = @() }
            options = [ordered]@{ orientation = 'horizontal'; displayMode = 'gradient'; valueMode = 'color'; showUnfilled = $true; namePlacement = 'auto'; reduceOptions = [ordered]@{ calcs = @('lastNotNull'); values = $false } }
            transformations = @([ordered]@{ id = 'sortBy'; options = [ordered]@{ fields = @{}; sort = @([ordered]@{ field = 'Value'; desc = $true }) } })
            targets = (SetRefs @(Tg $expr $legend $true))
        }) $w $h
}

function OverrideName($name, $props) { [ordered]@{ matcher = [ordered]@{ id = 'byName'; options = $name }; properties = @($props) } }
function Prop($id, $value) { [ordered]@{ id = $id; value = $value } }

# ---------------------------------------------------------------- overview
Row 'Overview'
Stat 'CPU' 'Share of all 16 logical CPUs busy (recording rule host:cpu_utilisation:ratio).' 'host:cpu_utilisation:ratio' 'percentunit' $GY 3 0 1
Stat 'RAM available' 'Free plus standby memory. Under 1.5 GB triggers RamAvailableLow.' 'windows_memory_available_bytes' 'bytes' (Th @(@('red', $null), @('yellow', 3e9), @('green', 6e9)))
Stat 'Commit charge' 'Committed memory over commit limit (RAM + pagefile). Near 100% allocations fail.' 'host:commit_charge:ratio' 'percentunit' $GY 3 0 1
Stat 'VRAM (dGPU)' 'Dedicated memory used on the GPU with more than 4 GB.' 'max(host:gpu_vram_used:ratio and on(luid) (windows_gpu_dedicated_video_memory_size_bytes > 4e9))' 'percentunit' (Th @(@('green', $null), @('yellow', 0.8), @('red', 0.95))) 3 0 1
Stat 'GPU temp (max)' 'Hottest GPU. Alert above 80 C.' 'max(windows_gpu_temperature_celsius)' 'celsius' $TEMP
Stat 'Lowest disk free' 'Lowest free share across volumes above 50 GB.' 'min(host:disk_free:ratio and on(volume) (windows_logical_disk_size_bytes > 50e9))' 'percentunit' $LOWBAD 3 0 1
Stat 'Targets up' 'Scrape targets reporting up out of 3.' 'sum(up)' 'none' (Th @(@('red', $null), @('green', 3))) 3 0 5 @([ordered]@{ type = 'value'; options = [ordered]@{ '3' = [ordered]@{ text = 'ALL UP'; color = 'green' } } })
Stat 'Alerts firing' 'Prometheus alerts currently firing.' 'count(ALERTS{alertstate="firing"}) or vector(0)' 'none' (Th @(@('green', $null), @('red', 1))) 3 0 $null @([ordered]@{ type = 'value'; options = [ordered]@{ '0' = [ordered]@{ text = 'OK'; color = 'green' } } })

# ---------------------------------------------------------------- cpu and memory
Row 'CPU and memory'
TS 'CPU by mode' 'Busy cores by mode out of 16. Idle excluded.' @(
    (Tg 'sum by (mode) (rate(windows_cpu_time_seconds_total{mode!="idle"}[$__rate_interval]))' '{{mode}}')) 'short' 12 8 @{ stack = $true; max = 16 }
TS 'Memory' 'Available vs committed against the commit limit. Dashed red line is the limit.' @(
    (Tg 'windows_memory_available_bytes' 'available'),
    (Tg 'windows_memory_committed_bytes' 'committed'),
    (Tg 'windows_memory_commit_limit_bytes' 'commit limit'),
    (Tg 'windows_memory_standby_cache_normal_priority_bytes + windows_memory_standby_cache_reserve_bytes + windows_memory_standby_cache_core_bytes' 'standby cache')) 'bytes' 12 8 @{
    overrides = @((OverrideName 'commit limit' @((Prop 'color' ([ordered]@{ mode = 'fixed'; fixedColor = 'red' })), (Prop 'custom.lineStyle' ([ordered]@{ fill = 'dash'; dash = @(10, 10) })), (Prop 'custom.fillOpacity' 0))),
        (OverrideName 'available' @((Prop 'color' ([ordered]@{ mode = 'fixed'; fixedColor = 'green' }))))) }
Bar 'Top processes by CPU (now)' 'Cores used over the last 2 minutes.' 'topk($topn, host:process_cpu_cores:rate2m{process!="Idle"})' '{{process}}' 'short' (Th @(@('green', $null), @('yellow', 1), @('red', 3))) 6
TS 'Top processes by CPU (trend)' 'Same ranking over time.' @((Tg 'topk($topn, host:process_cpu_cores:rate2m{process!="Idle"})' '{{process}}')) 'short' 6 8 @{ legendList = $true }
Bar 'Top processes by memory (now)' 'Private working set.' 'topk($topn, host:process_private_bytes)' '{{process}}' 'bytes' (Th @(@('green', $null), @('yellow', 3e9), @('red', 8e9))) 6
TS 'Top processes by memory (trend)' 'Same ranking over time.' @((Tg 'topk($topn, host:process_private_bytes)' '{{process}}')) 'bytes' 6 8 @{ legendList = $true }
TS 'Memory pressure: hard page faults' 'Reads from the pagefile or disk to resolve faults. Sustained hundreds per second means RAM pressure.' @((Tg 'rate(windows_memory_swap_page_reads_total[$__rate_interval])' 'page reads/s')) 'ops' 8 8 @{ line = $true; thr = (Th @(@('green', $null), @('red', 500))) }
TS 'CPU queue and context switches' 'Runnable threads waiting (left) and context switches per second.' @(
    (Tg 'windows_system_processor_queue_length' 'processor queue'),
    (Tg 'rate(windows_system_context_switches_total[$__rate_interval]) / 10000' 'context switches (x10k/s)')) 'short' 8 8
TS 'Malwarebytes CPU' 'MBAMService cores. Tracks the effect of scan exclusions.' @((Tg 'host:process_cpu_cores:rate2m{process="MBAMService"}' 'MBAMService')) 'short' 8 8

# ---------------------------------------------------------------- gpu
Row 'GPU'
TS 'GPU temperature' 'Alert above 80 C.' @((Tg 'windows_gpu_temperature_celsius * on(luid) group_left(name) windows_gpu_info' '{{name}}')) 'celsius' 8 8 @{ line = $true; thr = $TEMP; min = 20 }
TS 'GPU dedicated memory used' 'Dedicated VRAM per adapter.' @((Tg 'windows_gpu_adapter_memory_dedicated_bytes * on(luid) group_left(name) windows_gpu_info' '{{name}}')) 'bytes' 8 8
TS 'GPU engine utilisation' '3D, compute and video engines above 1%.' @((Tg 'sum by (name, engtype) (rate(windows_gpu_engine_time_seconds_total{engtype=~"3D|Compute.*|VideoEncode|VideoDecode"}[$__rate_interval]) * on(luid) group_left(name) windows_gpu_info) > 0.01' '{{name}} {{engtype}}')) 'percentunit' 8 8
TS 'GPU power and fan' 'Power as a share of limit, and fan speed.' @(
    (Tg 'windows_gpu_power_usage_ratio * on(luid) group_left(name) windows_gpu_info' 'power {{name}}'),
    (Tg 'windows_gpu_fan_speed_rpm / 10000' 'fan (x10k rpm)')) 'percentunit' 12 8
$gpuTargets = @(
    (Tg 'windows_gpu_info' '' $true $true),
    (Tg 'windows_gpu_temperature_celsius' '' $true $true),
    (Tg 'windows_gpu_adapter_memory_dedicated_bytes' '' $true $true),
    (Tg 'windows_gpu_dedicated_video_memory_size_bytes' '' $true $true),
    (Tg 'windows_gpu_power_usage_ratio' '' $true $true))
Place ([ordered]@{ type = 'table'; title = 'GPU inventory'; description = 'Adapters joined on LUID.'; datasource = $ds
        fieldConfig = [ordered]@{ defaults = [ordered]@{ custom = [ordered]@{ align = 'auto'; cellOptions = [ordered]@{ type = 'auto' } } }; overrides = @(
            (OverrideName 'Temp' @((Prop 'unit' 'celsius'), (Prop 'custom.cellOptions' ([ordered]@{ type = 'color-background' })), (Prop 'thresholds' $TEMP))),
            (OverrideName 'VRAM used' @((Prop 'unit' 'bytes'))), (OverrideName 'VRAM total' @((Prop 'unit' 'bytes'))),
            (OverrideName 'Power' @((Prop 'unit' 'percentunit')))) }
        options = [ordered]@{ showHeader = $true; cellHeight = 'sm' }
        transformations = @(
            [ordered]@{ id = 'joinByField'; options = [ordered]@{ byField = 'luid'; mode = 'outer' } },
            [ordered]@{ id = 'organize'; options = [ordered]@{
                    excludeByName = [ordered]@{ Time = $true; 'Time 1' = $true; 'Time 2' = $true; 'Time 3' = $true; 'Time 4' = $true; 'Time 5' = $true; 'Value #A' = $true; __name__ = $true; job = $true; instance = $true; phys = $true; device_id = $true; bus_number = $true; device_number = $true; function_number = $true; wddm_version = $true; architecture = $true }
                    renameByName = [ordered]@{ name = 'GPU'; driver_version = 'Driver'; 'Value #B' = 'Temp'; 'Value #C' = 'VRAM used'; 'Value #D' = 'VRAM total'; 'Value #E' = 'Power' } } })
        targets = (SetRefs $gpuTargets) }) 12 8

# ---------------------------------------------------------------- storage
Row 'Storage'
Bar 'Disk free per volume' 'Volumes above 5 GB. Yellow below 15%, red below 10% (the DiskSpaceLow alert level).' 'host:disk_free:ratio{volume=~"$volume"} and on(volume) (windows_logical_disk_size_bytes > 5e9)' '{{volume}}' 'percentunit' $LOWBAD 8 8 0 1
TS 'Disk throughput' 'Physical disks, read and write.' @(
    (Tg 'sum by (disk) (rate(windows_physical_disk_read_bytes_total[$__rate_interval]))' 'read disk {{disk}}'),
    (Tg '-sum by (disk) (rate(windows_physical_disk_write_bytes_total[$__rate_interval]))' 'write disk {{disk}}')) 'Bps' 8 8 @{ min = $null }
TS 'Disk latency per I/O' 'Average seconds per operation, in ms.' @(
    (Tg '1000 * rate(windows_physical_disk_read_latency_seconds_total[$__rate_interval]) / clamp_min(rate(windows_physical_disk_reads_total[$__rate_interval]), 1)' 'read disk {{disk}}'),
    (Tg '1000 * rate(windows_physical_disk_write_latency_seconds_total[$__rate_interval]) / clamp_min(rate(windows_physical_disk_writes_total[$__rate_interval]), 1)' 'write disk {{disk}}')) 'ms' 8 8
$smart = @(
    (Tg 'smart_healthy' '' $true $true),
    (Tg 'smart_temperature_celsius' '' $true $true),
    (Tg 'smart_power_on_hours' '' $true $true),
    (Tg 'smart_nvme_percentage_used' '' $true $true),
    (Tg 'smart_ata_reallocated_sectors' '' $true $true),
    (Tg 'smart_ata_current_pending_sectors' '' $true $true))
Place ([ordered]@{ type = 'table'; title = 'Drive health (SMART)'; description = 'One row per drive. USB NVMe is skipped when smartctl times out.'; datasource = $ds
        fieldConfig = [ordered]@{ defaults = [ordered]@{ custom = [ordered]@{ align = 'auto'; cellOptions = [ordered]@{ type = 'auto' } } }; overrides = @(
            (OverrideName 'Health' @((Prop 'mappings' @([ordered]@{ type = 'value'; options = [ordered]@{ '1' = [ordered]@{ text = 'PASSED'; color = 'green' }; '0' = [ordered]@{ text = 'FAILING'; color = 'red' } } })), (Prop 'custom.cellOptions' ([ordered]@{ type = 'color-background' })))),
            (OverrideName 'Temp' @((Prop 'unit' 'celsius'), (Prop 'custom.cellOptions' ([ordered]@{ type = 'color-text' })), (Prop 'thresholds' (Th @(@('green', $null), @('yellow', 50), @('red', 60)))))),
            (OverrideName 'Power-on' @((Prop 'unit' 'h'))),
            (OverrideName 'Wear' @((Prop 'unit' 'percent'), (Prop 'custom.cellOptions' ([ordered]@{ type = 'gauge'; mode = 'gradient' })), (Prop 'min' 0), (Prop 'max' 100), (Prop 'thresholds' (Th @(@('green', $null), @('yellow', 70), @('red', 90)))))),
            (OverrideName 'Realloc' @((Prop 'custom.cellOptions' ([ordered]@{ type = 'color-background' })), (Prop 'thresholds' (Th @(@('green', $null), @('red', 1)))))),
            (OverrideName 'Pending' @((Prop 'custom.cellOptions' ([ordered]@{ type = 'color-background' })), (Prop 'thresholds' (Th @(@('green', $null), @('red', 1))))))) }
        options = [ordered]@{ showHeader = $true; cellHeight = 'sm' }
        transformations = @(
            [ordered]@{ id = 'joinByField'; options = [ordered]@{ byField = 'device'; mode = 'outer' } },
            [ordered]@{ id = 'organize'; options = [ordered]@{
                    excludeByName = [ordered]@{ Time = $true; 'Time 1' = $true; 'Time 2' = $true; 'Time 3' = $true; 'Time 4' = $true; 'Time 5' = $true; 'Time 6' = $true; __name__ = $true; job = $true; instance = $true; serial = $true; 'model 2' = $true; 'model 3' = $true; 'model 4' = $true; 'model 5' = $true; 'model 6' = $true; 'serial 2' = $true; 'serial 3' = $true; 'serial 4' = $true; 'serial 5' = $true; 'serial 6' = $true }
                    renameByName = [ordered]@{ device = 'Device'; model = 'Model'; 'model 1' = 'Model'; 'Value #A' = 'Health'; 'Value #B' = 'Temp'; 'Value #C' = 'Power-on'; 'Value #D' = 'Wear'; 'Value #E' = 'Realloc'; 'Value #F' = 'Pending' } } })
        targets = (SetRefs $smart) }) 24 7

# ---------------------------------------------------------------- network and containers
Row 'Network'
TS 'Network' 'Receive up, transmit down. Loopback excluded.' @(
    (Tg 'sum by (nic) (rate(windows_net_bytes_received_total{nic!~".*Loopback.*"}[$__rate_interval]))' 'rx {{nic}}'),
    (Tg '-sum by (nic) (rate(windows_net_bytes_sent_total{nic!~".*Loopback.*"}[$__rate_interval]))' 'tx {{nic}}')) 'Bps' 16 8 @{ min = $null }
TS 'TCP connections' 'Established connections.' @((Tg 'sum(windows_tcp_connections_established)' 'established')) 'short' 8 8 @{ legendList = $true }

# ---------------------------------------------------------------- monitoring health
Row 'Monitoring health'
$tg = @((Tg 'up' '' $true $true), (Tg 'scrape_duration_seconds' '' $true $true), (Tg 'scrape_samples_scraped' '' $true $true))
Place ([ordered]@{ type = 'table'; title = 'Scrape targets'; description = 'Status, scrape time and sample count per job.'; datasource = $ds
        fieldConfig = [ordered]@{ defaults = [ordered]@{ custom = [ordered]@{ align = 'auto'; cellOptions = [ordered]@{ type = 'auto' } } }; overrides = @(
            (OverrideName 'Status' @((Prop 'mappings' @([ordered]@{ type = 'value'; options = [ordered]@{ '1' = [ordered]@{ text = 'UP'; color = 'green' }; '0' = [ordered]@{ text = 'DOWN'; color = 'red' } } })), (Prop 'custom.cellOptions' ([ordered]@{ type = 'color-background' })))),
            (OverrideName 'Scrape time' @((Prop 'unit' 's'), (Prop 'decimals' 3))),
            (OverrideName 'Samples' @((Prop 'unit' 'short')))) }
        options = [ordered]@{ showHeader = $true; cellHeight = 'sm' }
        transformations = @(
            [ordered]@{ id = 'joinByField'; options = [ordered]@{ byField = 'job'; mode = 'outer' } },
            [ordered]@{ id = 'organize'; options = [ordered]@{
                    excludeByName = [ordered]@{ Time = $true; 'Time 1' = $true; 'Time 2' = $true; 'Time 3' = $true; __name__ = $true; instance = $true; 'instance 1' = $true; 'instance 2' = $true; 'instance 3' = $true; 'instance 4' = $true }
                    renameByName = [ordered]@{ job = 'Job'; 'Value #A' = 'Status'; 'Value #B' = 'Scrape time'; 'Value #C' = 'Samples' } } },
            [ordered]@{ id = 'sortBy'; options = [ordered]@{ fields = @{}; sort = @([ordered]@{ field = 'Samples'; desc = $true }) } })
        targets = (SetRefs $tg) }) 8 8
TS 'Active series' 'Head series in Prometheus, and total by job.' @(
    (Tg 'prometheus_tsdb_head_series' 'head series'),
    (Tg 'sum by (job) (scrape_samples_post_metric_relabeling)' 'samples/scrape {{job}}')) 'short' 8 8
TS 'Prometheus storage' 'On-disk TSDB size and ingest rate.' @(
    (Tg 'prometheus_tsdb_storage_blocks_bytes + prometheus_tsdb_wal_storage_size_bytes' 'tsdb size'),
    (Tg 'rate(prometheus_tsdb_head_samples_appended_total[$__rate_interval]) * 1000' 'samples/s (x1000)')) 'bytes' 8 8

# ---------------------------------------------------------------- alerts
Row 'Alerts'
Place ([ordered]@{ type = 'alertlist'; title = 'Firing and pending alerts'; datasource = $ds
        options = [ordered]@{ viewMode = 'list'; groupMode = 'default'; maxItems = 20; sortOrder = 1; dashboardAlerts = $false; showInstances = $true; stateFilter = [ordered]@{ firing = $true; pending = $true; noData = $false; normal = $false; error = $true } } }) 24 7

$dash = [ordered]@{
    uid = 'system-overview'; title = 'System Overview'; tags = @('home', 'windows'); schemaVersion = 39; version = 3
    editable = $true; graphTooltip = 1; refresh = '15s'; timezone = 'browser'
    time = [ordered]@{ from = 'now-3h'; to = 'now' }
    timepicker = [ordered]@{ refresh_intervals = @('15s', '30s', '1m', '5m') }
    links = @(
        [ordered]@{ title = 'Prometheus alerts'; type = 'link'; url = 'http://127.0.0.1:9090/alerts'; targetBlank = $true; icon = 'external link' },
        [ordered]@{ title = 'Prometheus targets'; type = 'link'; url = 'http://127.0.0.1:9090/targets'; targetBlank = $true; icon = 'external link' })
    annotations = [ordered]@{ list = @(
            [ordered]@{ builtIn = 1; datasource = [ordered]@{ type = 'grafana'; uid = '-- Grafana --' }; enable = $true; hide = $true; iconColor = 'rgba(0, 211, 255, 1)'; name = 'Annotations and Alerts'; type = 'dashboard' },
            [ordered]@{ name = 'Alerts firing'; datasource = $ds; enable = $true; iconColor = 'red'; expr = 'ALERTS{alertstate="firing"}'; step = '30s'; titleFormat = '{{alertname}}'; textFormat = '{{severity}}'; useValueForTime = $false }) }
    templating = [ordered]@{ list = @(
            [ordered]@{ name = 'topn'; label = 'Top N'; type = 'custom'; query = '5,8,10,15'; current = [ordered]@{ text = '8'; value = '8' }; options = @(
                    [ordered]@{ text = '5'; value = '5'; selected = $false }, [ordered]@{ text = '8'; value = '8'; selected = $true }, [ordered]@{ text = '10'; value = '10'; selected = $false }, [ordered]@{ text = '15'; value = '15'; selected = $false }); hide = 0 },
            [ordered]@{ name = 'volume'; label = 'Volume'; type = 'query'; datasource = $ds; query = [ordered]@{ query = 'label_values(windows_logical_disk_size_bytes, volume)'; refId = 'v' }
                definition = 'label_values(windows_logical_disk_size_bytes, volume)'; regex = '/^[A-Z]:$/'; includeAll = $true; multi = $true; allValue = '.*'; refresh = 2; sort = 1
                current = [ordered]@{ text = 'All'; value = '$__all' }; hide = 0 }) }
    panels = @($panels)
}
[IO.File]::WriteAllText($out, ($dash | ConvertTo-Json -Depth 40))
"panels=$($panels.Count) written $out"
